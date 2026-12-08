//
//  DateHelper.swift
//  MacCalendar
//
//  Created by ruihelin on 2025/9/28.
//

import Foundation
import os


struct DateHelper {
    private static let formatterLock = OSAllocatedUnfairLock(initialState: [String: DateFormatter]())
    
    static func gregorianCalendar(mondayFirst: Bool) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = mondayFirst ? 2 : 1
        calendar.minimumDaysInFirstWeek = 1
        return calendar
    }
    
    static func formatDate(date: Date, format: String, localeIdentifier: String = Locale.current.identifier) -> String {
        let isMondayFirst = SettingsManager.firstDayInWeek == .monday
        let calendar = gregorianCalendar(mondayFirst: isMondayFirst)
        
        // 如果是单纯请求周数，直接返回计算值，不走 Formatter
        if format == "w" || format == "ww" {
            let week = calendar.component(.weekOfYear, from: date)
            return format == "ww" ? String(format: "%02d", week) : "\(week)"
        }
        
        // 处理混合格式（例如 "第 w 周"）
        var finalFormat = format
        if format.contains("w") {
            let week = calendar.component(.weekOfYear, from: date)
            finalFormat = format.replacingOccurrences(of: "ww", with: String(format: "%02d", week))
                               .replacingOccurrences(of: "w", with: "\(week)")
        }
        
        let resolvedFormat = finalFormat
        let timeZoneID = TimeZone.autoupdatingCurrent.identifier
        let cacheKey = "\(localeIdentifier)|\(timeZoneID)|\(isMondayFirst ? 2 : 1)|\(resolvedFormat)"
        
        return formatterLock.withLock { cache in
            let formatter: DateFormatter
            if let cached = cache[cacheKey] {
                formatter = cached
            } else {
                let newFormatter = DateFormatter()
                newFormatter.locale = Locale(identifier: localeIdentifier)
                newFormatter.calendar = calendar
                newFormatter.timeZone = .autoupdatingCurrent
                newFormatter.dateFormat = resolvedFormat
                if cache.count > 32 {
                    cache.removeAll()
                }
                cache[cacheKey] = newFormatter
                formatter = newFormatter
            }
            return formatter.string(from: date)
        }
    }
    
    static func daysFromToday(to date: Date) -> String {
        let calendar = Calendar.Based
        let today = calendar.startOfDay(for: Date())
        let targetDay = calendar.startOfDay(for: date)
        let components = calendar.dateComponents([.day], from: today, to: targetDay)
        let days = components.day ?? 0
        
        if days == 0 {
            return "今天"
        } else if days == 1 {
            return "明天"
        } else if days == -1 {
            return "昨天"
        } else if days > 0 {
            return "距离今天 \(days) 天后"
        } else {
            return "距离今天 \(abs(days)) 天前"
        }
    }
    
    static func formattedDuration(from startDate: Date, to endDate: Date) -> String? {
        let earlierDate = min(startDate, endDate)
        let laterDate = max(startDate, endDate)
        
        let calendar = Calendar.Based
        let components = calendar.dateComponents([.hour, .minute], from: earlierDate, to: laterDate)
        
        let hours = components.hour ?? 0
        let minutes = components.minute ?? 0
        
        if hours > 0 && minutes > 0 {
            return "\(hours)小时\(minutes)分"
        } else if hours > 0 {
            return "\(hours)小时"
        } else if minutes > 0 {
            return "\(minutes)分"
        } else {
            return nil
        }
    }
}
