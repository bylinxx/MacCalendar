//
//  AppDelegate.swift
//  MacCalendar
//
//  Created by ruihelin on 2025/9/28.
//

import SwiftUI
import AppKit
import Combine
import WidgetKit

class AppDelegate: NSObject,NSApplicationDelegate, NSWindowDelegate {
    static var shared:AppDelegate?
    
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var settingsWindow: NSWindow?
    var eventEditWindow:NSWindow?
    var hostingController: NSHostingController<AnyView>?
    lazy var calendarManager: CalendarManager = CalendarManager()
    
    private var resizeWorkItem:DispatchWorkItem?
    private var calendarIcon = CalendarIcon()
    private var cancellables = Set<AnyCancellable>()
    private var isPopoverAnimating = false
    
    private var appearanceObserver: NSObjectProtocol?
    private var closeEventEditObserver: NSObjectProtocol?
    private var keyDownMonitor: Any?
    private var syncWorkItem: DispatchWorkItem?
    private var appearanceDebounceWorkItem: DispatchWorkItem?
    private var lastRenderedStatus: StatusDisplayItem?
    private static var statusImageCache: [String: NSImage] = [:]
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        
        SettingsManager.syncAllToSharedFile()
        
        _ = calendarManager
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            WidgetCenter.shared.reloadAllTimelines()
        }
        
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem.button {
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.action = #selector(statusItemClicked)
            button.target = self
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            button.isHidden = false
            renderStatus(calendarIcon.currentStatus, on: button)
        }
        
        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command && event.charactersIgnoringModifiers == "," {
                self?.showSettingsWindow()
                return nil
            }
            return event
        }
        
        calendarIcon.$currentStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self = self, let button = self.statusItem.button else { return }
                self.renderStatus(status, on: button)
            }
            .store(in: &cancellables)
        
        // 立即更新显示
        calendarIcon.updateDisplayOutput()
        
        popover = NSPopover()
        popover.behavior = .transient
        
        let contentView = ContentView(calendarManager: self.calendarManager)
            .onPreferenceChange(SizeKey.self) { [weak self] size in
                guard let self, size != .zero else { return }
                
                self.resizeWorkItem?.cancel()
                
                let workItem = DispatchWorkItem { [weak self] in
                    guard let self, self.popover.isShown else { return }
                    self.popover.contentSize = size
                }
                
                self.resizeWorkItem = workItem
                // 延迟80ms执行
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: workItem)
            }
        hostingController = NSHostingController(rootView: AnyView(contentView))
        popover.contentViewController = hostingController
        
        updateAppearance()
        
        // 监听设置变化，更新外观并在共享配置真正变更时刷新小组件
        // 防抖：UserDefaults 在高频写入场景会连续发出通知，0.5 秒内只处理一次，避免级联重绘
        appearanceObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            self.appearanceDebounceWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.updateAppearance()
                self.syncWorkItem?.cancel()
                let syncItem = DispatchWorkItem {
                    if SettingsManager.syncAllToSharedFile() {
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                }
                self.syncWorkItem = syncItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: syncItem)
            }
            self.appearanceDebounceWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: workItem)
        }
        
        NotificationCenter.default.addObserver(self, selector: #selector(closePopover), name: NSApplication.didResignActiveNotification, object: nil)
        
        closeEventEditObserver = NotificationCenter.default.addObserver(
            forName: .closeEventEditWindow,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.eventEditWindow?.close()
        }
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        if let monitor = keyDownMonitor {
            NSEvent.removeMonitor(monitor)
            keyDownMonitor = nil
        }
        if let observer = appearanceObserver {
            NotificationCenter.default.removeObserver(observer)
            appearanceObserver = nil
        }
        if let observer = closeEventEditObserver {
            NotificationCenter.default.removeObserver(observer)
            closeEventEditObserver = nil
        }
    }
    
    private func updateAppearance() {
        let mode = SettingsManager.appearanceMode
        popover.appearance = mode.nsAppearance
        settingsWindow?.appearance = mode.nsAppearance
        eventEditWindow?.appearance = mode.nsAppearance
    }

    private func renderStatus(_ status: StatusDisplayItem, on button: NSStatusBarButton) {
        if status == lastRenderedStatus {
            return
        }
        lastRenderedStatus = status
        
        button.subviews.forEach { subview in
            if subview is DoubleLineStatusView {
                subview.removeFromSuperview()
            }
        }
        
        if status.isDoubleLine {
            button.image = nil
            button.title = ""
            button.attributedTitle = NSAttributedString(string: "")
            // 预渲染成模板图片：系统会对状态项反复拍快照（replicant），
            // 叠 NSTextField 每次都触发完整文字排版，用缓存图片后快照只拷贝位图
            if let img = makeDoubleLineImage(top: status.doubleLineTopText, bottom: status.doubleLineBottomText) {
                button.image = img
                button.imagePosition = .imageOnly
                self.statusItem.length = img.size.width
            } else {
                self.statusItem.length = NSStatusItem.variableLength
            }
            return
        }
        
        let hasText = !status.text.isEmpty
        
        if let iconName = status.iconSymbolName, hasText {
            button.attributedTitle = NSAttributedString(string: "")
            button.title = status.text
            button.image = createStatusImage(symbolName: iconName, pointSize: 15.5)
            button.imagePosition = .imageLeading
            self.statusItem.length = NSStatusItem.variableLength
        } else if let iconName = status.iconSymbolName {
            button.attributedTitle = NSAttributedString(string: "")
            button.title = ""
            button.image = createStatusImage(symbolName: iconName, pointSize: 18)
            button.imagePosition = .imageOnly
            self.statusItem.length = NSStatusItem.squareLength
        } else if hasText {
            button.image = nil
            button.attributedTitle = NSAttributedString(string: "")
            button.title = status.text
            button.imagePosition = .noImage
            self.statusItem.length = NSStatusItem.variableLength
        } else {
            button.attributedTitle = NSAttributedString(string: "")
            button.title = ""
            button.image = createStatusImage(symbolName: "calendar", pointSize: 18)
            button.imagePosition = .imageOnly
            self.statusItem.length = NSStatusItem.squareLength
        }
        
        button.sizeToFit()
    }
    
    private func makeDoubleLineImage(top: String, bottom: String) -> NSImage? {
        let cacheKey = "dl|\(top)|\(bottom)"
        if let cached = Self.statusImageCache[cacheKey] {
            return cached
        }
        // 含秒的格式每秒产生新键，给缓存设上限，超过后整体清空，避免无限增长
        if Self.statusImageCache.count >= 128 {
            Self.statusImageCache.removeAll(keepingCapacity: true)
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black
        ]
        let topStr = NSAttributedString(string: top, attributes: attrs)
        let bottomStr = NSAttributedString(string: bottom, attributes: attrs)
        let topSize = topStr.size()
        let bottomSize = bottomStr.size()
        let overlap: CGFloat = 2
        let width = ceil(max(topSize.width, bottomSize.width))
        let height = ceil(max(1, topSize.height + bottomSize.height - overlap))
        guard width > 0, height > 0 else { return nil }

        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { _ in
            topStr.draw(at: NSPoint(x: (width - topSize.width) / 2, y: 0))
            bottomStr.draw(at: NSPoint(x: (width - bottomSize.width) / 2, y: topSize.height - overlap))
            return true
        }
        image.isTemplate = true
        Self.statusImageCache[cacheKey] = image
        return image
    }

    private func createStatusImage(symbolName: String, pointSize: CGFloat) -> NSImage? {
        let cacheKey = "\(symbolName)-\(pointSize)"
        if let cached = Self.statusImageCache[cacheKey] {
            return cached
        }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        let image: NSImage?
        if let symbolImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Calendar")?.withSymbolConfiguration(config) {
            symbolImage.isTemplate = true
            image = symbolImage
        } else if let fallback = NSImage(systemSymbolName: "calendar", accessibilityDescription: "Calendar")?.withSymbolConfiguration(config) {
            fallback.isTemplate = true
            image = fallback
        } else {
            image = nil
        }
        if let image = image {
            Self.statusImageCache[cacheKey] = image
        }
        return image
    }

    @objc func statusItemClicked(sender: NSStatusBarButton) {
        handleStatusItemClick()
    }
    
    @objc func handleStatusItemClick() {
        guard let event = NSApp.currentEvent else { return }
        
        if event.type == .rightMouseUp {
            let menu = NSMenu()
            let settingsItem = NSMenuItem(title: "偏好设置...", action: #selector(showSettingsWindow), keyEquivalent: ",")
            settingsItem.image = NSImage(systemSymbolName: "gear", accessibilityDescription: nil)
            settingsItem.target = self
            menu.addItem(settingsItem)
            menu.addItem(NSMenuItem.separator())
            let openCalendarItem = NSMenuItem(title: "系统日历", action: #selector(openSystemCalendar(_:)), keyEquivalent: "o")
            openCalendarItem.image = NSImage(systemSymbolName: "calendar.badge.plus", accessibilityDescription: nil)
            openCalendarItem.target = self
            menu.addItem(openCalendarItem)
            menu.addItem(NSMenuItem.separator())
            menu.addItem(NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
            
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            togglePopover()
        }
    }
    
    @objc func openSystemCalendar(_ sender: NSMenuItem) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.open(url)
        }
    }
    
    @objc func togglePopover() {
        guard let button = statusItem.button else { return }
        
        if isPopoverAnimating {
            return
        }
        
        if popover.isShown {
            popover.performClose(nil)
        } else {
            isPopoverAnimating = true
            
            calendarManager.resetToToday()
            
            NSApp.activate(ignoringOtherApps: true)
            
            DispatchQueue.main.async {
                self.popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    self.isPopoverAnimating = false
                }
            }
        }
    }
    
    @objc func closePopover() {
        popover.performClose(nil)
    }
    
    @objc func showSettingsWindow() {
        if settingsWindow == nil {
            let settingsView = SettingsView(calendarManager: self.calendarManager)
                .environmentObject(self.calendarManager)
            
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 620, height: 450),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.delegate = self
            window.title = "偏好设置"
            window.center()
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: settingsView)
            settingsWindow = window
        }
        
        updateAppearance()
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.orderFrontRegardless()
    }
    
    func openEventEditWindow(event: CalendarEvent) {
        let contentView = EventEditView(event: event).environmentObject(calendarManager)
        
        if let existingWindow = eventEditWindow, existingWindow.isVisible {
            existingWindow.contentView = NSHostingView(rootView: contentView)
            updateAppearance()
            existingWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 395),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        
        window.delegate = self
        window.title = "编辑日程"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: contentView)
        window.center()
        
        self.eventEditWindow = window
        updateAppearance()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            if window == settingsWindow {
                settingsWindow = nil
            }
            if window == eventEditWindow {
                eventEditWindow = nil
            }
        }
    }
}

// 双行显示的自定义状态栏视图
class DoubleLineStatusView: NSView {
    
    init(topText: String, bottomText: String) {
        super.init(frame: .zero)
        
        wantsLayer = true
        
        let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        
        let topLabel = NSTextField(labelWithString: topText)
        topLabel.font = font
        topLabel.textColor = NSColor.labelColor
        topLabel.alignment = .center
        topLabel.sizeToFit()
        
        let bottomLabel = NSTextField(labelWithString: bottomText)
        bottomLabel.font = font
        bottomLabel.textColor = NSColor.labelColor
        bottomLabel.alignment = .center
        bottomLabel.sizeToFit()
        
        let overlap: CGFloat = 2
        let width = max(topLabel.frame.width, bottomLabel.frame.width)
        let height = max(1, topLabel.frame.height + bottomLabel.frame.height - overlap)
        
        self.frame = NSRect(x: 0, y: 0, width: width, height: height)
        
        topLabel.frame = NSRect(
            x: (width - topLabel.frame.width) / 2,
            y: bottomLabel.frame.height - overlap,
            width: topLabel.frame.width,
            height: topLabel.frame.height
        )
        
        bottomLabel.frame = NSRect(
            x: (width - bottomLabel.frame.width) / 2,
            y: 0,
            width: bottomLabel.frame.width,
            height: bottomLabel.frame.height
        )
        
        addSubview(topLabel)
        addSubview(bottomLabel)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // 让鼠标事件传递给父视图（按钮）
    override func hitTest(_ point: NSPoint) -> NSView? {
        return nil
    }
}
