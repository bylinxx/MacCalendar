//
//  CalendarIcon.swift
//  MacCalendar
//
//  Created by ruihelin on 2025/10/6.
//

import SwiftUI
import Combine
import AppKit

struct StatusDisplayItem: Equatable {
    var iconSymbolName: String? = nil
    var text: String = ""
    var isDoubleLine: Bool = false
    var doubleLineTopText: String = ""
    var doubleLineBottomText: String = ""
}

class CalendarIcon: ObservableObject {
    @Published var currentStatus: StatusDisplayItem = StatusDisplayItem()
    
    private var timer: Timer?
    private let dateFormatter = DateFormatter()
    private let customFormatDateFormatter = DateFormatter()
    private var cancellables = Set<AnyCancellable>()
    private var lastSettingsRefresh = Date.distantPast
    
    init() {
        NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // 防抖：设置通知可能连续到达，0.5 秒内只重建一次状态项
                guard let self = self else { return }
                let now = Date()
                guard now.timeIntervalSince(self.lastSettingsRefresh) > 0.5 else { return }
                self.lastSettingsRefresh = now
                self.refreshTimer()
            }
            .store(in: &cancellables)
        
        // 监听系统时间改变（手动修改时间）
        NotificationCenter.default
            .publisher(for: NSNotification.Name.NSSystemClockDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshTimer()
            }
            .store(in: &cancellables)
        
        // 监听系统时区与跨天变化
        NotificationCenter.default
            .publisher(for: .NSSystemTimeZoneDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshTimer()
            }
            .store(in: &cancellables)
        
        NotificationCenter.default
            .publisher(for: .NSCalendarDayChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshTimer()
            }
            .store(in: &cancellables)
        
        // 监听系统唤醒
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshTimer()
            }
            .store(in: &cancellables)
        
        SettingsManager.migrateSettingsIfNeeded()
        
        // 立即更新显示
        updateDisplayOutput()
        // 然后启动定时器
        scheduleNextTick()
    }
    
    deinit {
        stopTimer()
    }
    
    private func refreshTimer() {
        stopTimer()
        updateDisplayOutput()
        scheduleNextTick()
    }
    
    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
    
    private func scheduleNextTick() {
        let (interval, component) = getUpdateInterval()
        
        // 静态图标模式无需定时刷新
        guard interval > 0, component != .nanosecond else { return }
        
        let now = Date()
        let calendar = Calendar.Based
        var timeUntilNextTick: TimeInterval = 0
        
        switch component {
        case .second:
            let nanoseconds = calendar.component(.nanosecond, from: now)
            timeUntilNextTick = (1_000_000_000.0 - Double(nanoseconds)) / 1_000_000_000.0
            
        case .minute:
            let components = calendar.dateComponents([.second, .nanosecond], from: now)
            let seconds = Double(components.second ?? 0)
            let nanoseconds = Double(components.nanosecond ?? 0) / 1_000_000_000.0
            timeUntilNextTick = 60.0 - (seconds + nanoseconds)
            
        case .day:
            let startOfToday = calendar.startOfDay(for: now)
            if let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) {
                timeUntilNextTick = startOfTomorrow.timeIntervalSince(now)
            } else {
                timeUntilNextTick = 86400
            }
            
        default:
            timeUntilNextTick = 1.0
        }
        
        // 强制增加一点延迟，防止 Timer 狂转
        if timeUntilNextTick < 0.05 {
            timeUntilNextTick += 0.1
        }
        
        self.timer = Timer(timeInterval: timeUntilNextTick, repeats: false) { [weak self] _ in
            DispatchQueue.main.async {
                self?.updateDisplayOutput()
                self?.scheduleNextTick()
            }
        }
        
        // 加入 RunLoop，防止菜单滚动时计时器暂停
        if let timer = self.timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }
    
    private func getUpdateInterval() -> (interval: TimeInterval, component: Calendar.Component) {
        switch SettingsManager.displayMode {
        case .icon:
            return (0, .nanosecond) // 静态图标无需定时刷新

        case .dateIcon:
            return (86400, .day) // 天级更新

        case .time:
            return (1.0, .second) // 秒级更新
            
        case .date:
            return (86400, .day) // 天级更新
            
        case .custom:
            let activeFormat: String
            if SettingsManager.enableDoubleLine {
                activeFormat = SettingsManager.doubleLineTopFormat + " " + SettingsManager.doubleLineBottomFormat
            } else {
                let trimmed = SettingsManager.customFormatString.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty && SettingsManager.customIconOption != .dynamicIcon {
                    return (0, .nanosecond) // 静态默认图标无需定时刷新
                }
                activeFormat = trimmed
            }
            
            return Self.updateInterval(forCustomFormat: activeFormat)
        }
    }
    
    /// 根据自定义格式中实际生效的日期占位符（排除单引号字面量与自定义农历/周数/序数日占位符）判断最小刷新粒度
    static func updateInterval(forCustomFormat format: String) -> (interval: TimeInterval, component: Calendar.Component) {
        let stripped = stripQuotedLiteralsAndCustomTokens(from: format)
        if stripped.contains("s") || stripped.contains("S") {
            return (1.0, .second)
        } else if stripped.contains("m") || stripped.contains("h") || stripped.contains("H") || stripped.contains("a") || stripped.contains("K") || stripped.contains("k") {
            return (60.0, .minute)
        } else {
            return (86400, .day)
        }
    }
    
    /// 剥离单引号内的字面量文本以及自定义占位符，仅保留标准 ICU DateFormatter 模式字符
    private static func stripQuotedLiteralsAndCustomTokens(from format: String) -> String {
        var outside = ""
        var inQuote = false
        var idx = format.startIndex
        
        while idx < format.endIndex {
            let ch = format[idx]
            if ch == "'" {
                let next = format.index(after: idx)
                if next < format.endIndex && format[next] == "'" {
                    idx = format.index(after: next)
                    continue
                }
                inQuote.toggle()
                idx = next
                continue
            }
            if !inQuote {
                outside.append(ch)
            }
            idx = format.index(after: idx)
        }
        
        return outside
            .replacingOccurrences(of: "ddd", with: "")
            .replacingOccurrences(of: "gy", with: "")
            .replacingOccurrences(of: "gm", with: "")
            .replacingOccurrences(of: "lm", with: "")
            .replacingOccurrences(of: "ld", with: "")
            .replacingOccurrences(of: "ww", with: "")
            .replacingOccurrences(of: "w", with: "")
    }
    
    /// 将数字日期转换为英文序数形式（1st, 2nd, 3rd, 4th, ..., 11th, 12th, 13th, ..., 21st, 31st）
    static func ordinalDayString(for day: Int) -> String {
        let mod100 = day % 100
        if (11...13).contains(mod100) {
            return "\(day)th"
        }
        switch day % 10 {
        case 1: return "\(day)st"
        case 2: return "\(day)nd"
        case 3: return "\(day)rd"
        default: return "\(day)th"
        }
    }
    
    /// 在不破坏单引号字面量 `'...'` 的前提下，将自定义占位符替换为纯符号占位符，便于交给 DateFormatter 处理
    private static func replaceCustomTokensOutsideQuotes(
        in format: String,
        replacements: [(token: String, placeholder: String)]
    ) -> (processed: String, matchedTokens: Set<String>) {
        var result = ""
        var matched = Set<String>()
        var inQuote = false
        var idx = format.startIndex
        
        while idx < format.endIndex {
            let ch = format[idx]
            if ch == "'" {
                result.append(ch)
                let next = format.index(after: idx)
                if next < format.endIndex && format[next] == "'" {
                    result.append(format[next])
                    idx = format.index(after: next)
                    continue
                }
                inQuote.toggle()
                idx = next
                continue
            }
            
            if !inQuote {
                var didMatch = false
                for item in replacements {
                    if format[idx...].hasPrefix(item.token) {
                        result.append(item.placeholder)
                        matched.insert(item.token)
                        idx = format.index(idx, offsetBy: item.token.count)
                        didMatch = true
                        break
                    }
                }
                if didMatch { continue }
            }
            
            result.append(ch)
            idx = format.index(after: idx)
        }
        
        return (result, matched)
    }
    
    func processCustomFormat(format: String, date: Date) -> String {
        let placeholderDDD = "[[_@_]]"
        let placeholderGY = "[[_~_]]"
        let placeholderGM = "[[_^_]]"
        let placeholderLM = "[[_#_]]"
        let placeholderLD = "[[_*_]]"
        let placeholderWW = "[[_&_]]"
        let placeholderW = "[[_+_]]"
        
        // 长 token 必须排在短 token 之前（例如 ddd、ww 排在 w 之前）
        let replacements: [(token: String, placeholder: String)] = [
            ("ddd", placeholderDDD),
            ("gy", placeholderGY),
            ("gm", placeholderGM),
            ("lm", placeholderLM),
            ("ld", placeholderLD),
            ("ww", placeholderWW),
            ("w", placeholderW)
        ]
        
        let (processedFormat, matched) = Self.replaceCustomTokensOutsideQuotes(in: format, replacements: replacements)
        
        customFormatDateFormatter.calendar = Calendar.autoupdatingCurrent
        customFormatDateFormatter.timeZone = .autoupdatingCurrent
        customFormatDateFormatter.locale = SettingsManager.customFormatLocale.locale ?? Locale.autoupdatingCurrent
        customFormatDateFormatter.dateFormat = processedFormat
        
        var result = customFormatDateFormatter.string(from: date)
        
        if matched.contains("ddd") {
            let day = Calendar.Based.component(.day, from: date)
            result = result.replacingOccurrences(of: placeholderDDD, with: Self.ordinalDayString(for: day))
        }
        
        if matched.contains("ww") || matched.contains("w") {
            let calendar = DateHelper.gregorianCalendar(mondayFirst: SettingsManager.firstDayInWeek == .monday)
            let weekValue = calendar.component(.weekOfYear, from: date)
            if matched.contains("ww") {
                result = result.replacingOccurrences(of: placeholderWW, with: String(format: "%02d", weekValue))
            }
            if matched.contains("w") {
                result = result.replacingOccurrences(of: placeholderW, with: "\(weekValue)")
            }
        }
        
        if matched.contains("gy") {
            result = result.replacingOccurrences(of: placeholderGY, with: LunarDateHelper.getGanzhiYear(for: date))
        }
        if matched.contains("gm") {
            result = result.replacingOccurrences(of: placeholderGM, with: LunarDateHelper.getGanzhiMonth(for: date))
        }
        if matched.contains("lm") {
            result = result.replacingOccurrences(of: placeholderLM, with: LunarDateHelper.getLunarMonth(for: date))
        }
        if matched.contains("ld") {
            result = result.replacingOccurrences(of: placeholderLD, with: LunarDateHelper.getLunarDay(for: date))
        }
        
        return result
    }
    
    func updateDisplayOutput() {
        dateFormatter.calendar = Calendar.autoupdatingCurrent
        dateFormatter.timeZone = .autoupdatingCurrent
        dateFormatter.locale = Locale.autoupdatingCurrent
        
        let currentDate = Date()
        var status = StatusDisplayItem()
        
        switch SettingsManager.displayMode {
        case .icon:
            status.iconSymbolName = "calendar"
            
        case .dateIcon:
            let day = Calendar.Based.component(.day, from: currentDate)
            status.iconSymbolName = "\(day).calendar"
            
        case .date:
            dateFormatter.dateFormat = "MM-dd"
            status.text = dateFormatter.string(from: currentDate)
            
        case .time:
            dateFormatter.dateFormat = "HH:mm:ss"
            status.text = dateFormatter.string(from: currentDate)
            
        case .custom:
            if SettingsManager.enableDoubleLine {
                let topText = processCustomFormat(format: SettingsManager.doubleLineTopFormat, date: currentDate)
                let bottomText = processCustomFormat(format: SettingsManager.doubleLineBottomFormat, date: currentDate)
                
                status.isDoubleLine = true
                status.doubleLineTopText = topText
                status.doubleLineBottomText = bottomText
            } else {
                let iconOption = SettingsManager.customIconOption
                let iconSymbol: String?
                switch iconOption {
                case .defaultIcon:
                    iconSymbol = "calendar"
                case .dynamicIcon:
                    let day = Calendar.Based.component(.day, from: currentDate)
                    iconSymbol = "\(day).calendar"
                case .none:
                    iconSymbol = nil
                }
                
                let rawFormat = SettingsManager.customFormatString
                let formattedText: String
                if rawFormat.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    formattedText = ""
                } else {
                    formattedText = processCustomFormat(format: rawFormat, date: currentDate)
                }
                
                if iconSymbol != nil && !formattedText.isEmpty {
                    status.iconSymbolName = iconSymbol
                    status.text = formattedText
                } else if let icon = iconSymbol {
                    status.iconSymbolName = icon
                    status.text = ""
                } else if !formattedText.isEmpty {
                    status.iconSymbolName = nil
                    status.text = formattedText
                } else {
                    status.iconSymbolName = "calendar"
                    status.text = ""
                }
            }
        }
        
        if status != currentStatus {
            currentStatus = status
        }
    }
}
