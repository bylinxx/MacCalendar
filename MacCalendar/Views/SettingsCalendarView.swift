//
//  SettingsCalendarView.swift
//  MacCalendar
//
//  Created by ruihelin on 2025/10/6.
//

import SwiftUI
import AppKit
import EventKit

struct SettingsCalendarView: View {
    @EnvironmentObject var calendarManager: CalendarManager
    @State private var isAccessDenied = false
    @State private var isAccessNotDetermined = false
    
    var body: some View {
        let manager = calendarManager
        return Form {
            if isAccessDenied {
                Section {
                    VStack(alignment: .center, spacing: 16) {
                        Image(systemName: "lock")
                            .font(.system(size: 32))
                            .foregroundColor(.secondary)
                        Text("缺少完整日历访问权限")
                            .font(.headline)
                        Text("请在系统设置中允许此应用完全访问您的日历")
                            .font(.body)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        Button(action: {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                                NSWorkspace.shared.open(url)
                            }
                        }) {
                            Text("前往系统设置")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
            } else if isAccessNotDetermined {
                Section {
                    VStack(alignment: .center, spacing: 16) {
                        Image(systemName: "calendar")
                            .font(.system(size: 32))
                            .foregroundColor(.secondary)
                        Text("需要日历访问权限")
                            .font(.headline)
                        Text("请允许此应用访问您的日历以显示日程事件")
                            .font(.body)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        Button(action: {
                            Task {
                                await manager.requestAccessIfNeeded()
                                await manager.loadCalendarInfo()
                                manager.refreshEvents()
                                updateAccessStatus()
                                // accessory App 不会在系统弹窗关闭后自动拿回焦点
                                NSApp.activate(ignoringOtherApps: true)
                                if let app = NSApp.delegate as? AppDelegate {
                                    app.settingsWindow?.makeKeyAndOrderFront(nil)
                                    app.settingsWindow?.orderFrontRegardless()
                                }
                            }
                        }) {
                            Text("请求权限")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
            } else if calendarManager.calendarInfos.isEmpty {
                Section {
                    VStack(alignment: .center, spacing: 16) {
                        Image(systemName: "calendar.badge.exclamationmark")
                            .font(.system(size: 32))
                            .foregroundColor(.secondary)
                        Text("未找到可用日历")
                            .font(.headline)
                        Text("请先在系统日历中添加日历账户")
                            .font(.body)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
            } else {
                Section {
                    ForEach(calendarManager.calendarInfos) { calendar in
                        HStack(spacing: 12) {
                            Circle()
                                .fill(calendar.color)
                                .frame(width: 12, height: 12)
                            Text(calendar.title)
                                .font(.body)
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { calendar.isSelected },
                                set: { isOn in
                                    calendarManager.setCalendarSelected(id: calendar.id, isSelected: isOn)
                                }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            refreshAccessAndCalendars()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshAccessAndCalendars()
        }
    }
    
    private func refreshAccessAndCalendars() {
        let previousStatus = calendarManager.authorizationStatus
        calendarManager.syncAuthorizationStatus()
        updateAccessStatus()
        if calendarManager.authorizationStatus == .fullAccess,
           previousStatus != .fullAccess || calendarManager.calendarInfos.isEmpty {
            Task {
                await calendarManager.loadCalendarInfo()
                calendarManager.refreshEvents()
            }
        }
    }
    
    private func updateAccessStatus() {
        let status = calendarManager.authorizationStatus
        isAccessNotDetermined = status == .notDetermined
        isAccessDenied = status != .fullAccess && status != .notDetermined
    }
}
