//
//  CalendarGridHelper.swift
//  MacCalendar
//
//  Created by ruihelin on 2026/7/23.
//

import Foundation

struct CalendarGridHelper {
    
    static var calendar: Calendar { Calendar.Based }
    
    static func weekdays(firstDayInWeek: FirstDayInWeek) -> [String] {
        if firstDayInWeek == .monday {
            return ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        } else {
            return ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        }
    }
    
    static func generateDateGrid(for date: Date, firstDayInWeek: Int = 2) -> [Date]? {
        let cal = calendar
        guard let monthInterval = cal.dateInterval(of: .month, for: date) else { return nil }
        guard let range = cal.range(of: .day, in: .month, for: date) else { return nil }
        
        var gridDates: [Date] = []
        gridDates.reserveCapacity(42)
        let firstDayOfMonth = monthInterval.start
        
        let weekdayOfFirst = cal.component(.weekday, from: firstDayOfMonth)
        let offset = (weekdayOfFirst - firstDayInWeek + 7) % 7
        if offset > 0 {
            for i in (1...offset).reversed() {
                if let prevDay = cal.date(byAdding: .day, value: -i, to: firstDayOfMonth) {
                    gridDates.append(prevDay)
                }
            }
        }
        
        for i in 0..<range.count {
            if let day = cal.date(byAdding: .day, value: i, to: firstDayOfMonth) {
                gridDates.append(day)
            }
        }
        
        let totalDays = gridDates.count
        let remaining = totalDays % 7
        if remaining > 0, let lastDay = gridDates.last {
            for i in 1...(7 - remaining) {
                if let nextDay = cal.date(byAdding: .day, value: i, to: lastDay) {
                    gridDates.append(nextDay)
                }
            }
        }
        
        return gridDates
    }
    
    static func calculateWeekOfYear(for date: Date?, firstDayInWeek: Int = 2) -> Int {
        guard let date = date else { return 0 }
        return weekCalendar(firstDayInWeek: firstDayInWeek).component(.weekOfYear, from: date)
    }
    
    static func weekCalendar(firstDayInWeek: Int) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .autoupdatingCurrent
        cal.locale = Locale.autoupdatingCurrent
        cal.firstWeekday = firstDayInWeek
        cal.minimumDaysInFirstWeek = 1
        return cal
    }
    
    struct BasicCalendarDay {
        let date: Date
        let dayOfMonth: Int
        let isToday: Bool
        let isCurrentMonth: Bool
        let shortLunar: String
        let fullLunar: String
        let holidays: [String]
        let solarTerm: String?
        let offday: Bool?
        let weekDay: Int
    }
    
    static func generateBasicCalendarData(for date: Date, firstDayInWeek: Int = 2, today: Date = Date()) -> [BasicCalendarDay] {
        let cal = calendar
        guard let gridDates = generateDateGrid(for: date, firstDayInWeek: firstDayInWeek) else { return [] }
        
        var basicDays: [BasicCalendarDay] = []
        basicDays.reserveCapacity(gridDates.count)
        
        for day in gridDates {
            let dayOfMonth = cal.component(.day, from: day)
            let isToday = cal.isDate(day, equalTo: today, toGranularity: .day)
            let isCurrentMonth = cal.isDate(day, equalTo: date, toGranularity: .month)
            let weekDay = cal.component(.weekday, from: day)
            
            let lunarInfo = LunarDateHelper.getLunarInfo(for: day)
            let solarTerm = SolarTermHelper.getSolarTerm(for: day)
            let holidays = HolidayHelper.getHolidays(
                date: day,
                lunarMonth: lunarInfo.month,
                lunarDay: lunarInfo.day,
                daysInLunarMonth: lunarInfo.daysInMonth,
                isLeapMonth: lunarInfo.isLeapMonth
            )
            let offday = OffdayHelper.checkOffdayStatus(for: day)
            
            basicDays.append(BasicCalendarDay(
                date: day,
                dayOfMonth: dayOfMonth,
                isToday: isToday,
                isCurrentMonth: isCurrentMonth,
                shortLunar: lunarInfo.shortLunar,
                fullLunar: lunarInfo.fullLunar,
                holidays: holidays,
                solarTerm: solarTerm,
                offday: offday,
                weekDay: weekDay
            ))
        }
        
        return basicDays
    }
}
