//
//  LunarDateHelper.swift
//  MacCalendar
//
//  Created by ruihelin on 2025/10/12.
//

import Foundation

struct LunarDateHelper {
    
    static let earthlyBranches = ["子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥"]
    static let heavenlyStems = ["甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"]
    static let zodiacSymbols = ["鼠", "牛", "虎", "兔", "龙", "蛇", "马", "羊", "猴", "鸡", "狗", "猪"]
    static let lunarMonthSymbols = ["正月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "冬月", "腊月"]
    static let lunarDaySymbols = ["初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十", "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十", "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"]
    
    static var chineseCalendar: Calendar {
        var calendar = Calendar(identifier: .chinese)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }
    
    struct LunarInfo {
        let year: Int
        let month: Int
        let day: Int
        let isLeapMonth: Bool
        let daysInMonth: Int
        let ganzhiYear: String
        let zodiac: String
        let lunarMonthText: String
        let lunarDayText: String
        let shortLunar: String
        let fullLunar: String
    }
    
    private static func positiveMod(_ value: Int, _ modulus: Int) -> Int {
        let r = value % modulus
        return r >= 0 ? r : r + modulus
    }
    
    /// 单次提取指定公历日期的全部农历信息，避免对同一天重复解析 `Calendar(identifier: .chinese)`
    static func getLunarInfo(for date: Date) -> LunarInfo {
        let calendar = chineseCalendar
        let components = calendar.dateComponents([.year, .month, .day, .isLeapMonth], from: date)
        let year = components.year ?? 1
        let month = components.month ?? 1
        let day = components.day ?? 1
        let isLeapMonth = components.isLeapMonth == true
        let daysInMonth = calendar.range(of: .day, in: .month, for: date)?.count ?? 29
        
        let stemIndex = positiveMod(year - 1, 10)
        let branchIndex = positiveMod(year - 1, 12)
        let ganzhiYear = heavenlyStems[stemIndex] + earthlyBranches[branchIndex] + "年"
        let zodiac = zodiacSymbols[branchIndex]
        
        let monthText: String
        if (1...12).contains(month) {
            let base = lunarMonthSymbols[month - 1]
            monthText = isLeapMonth ? "闰" + base : base
        } else {
            monthText = ""
        }
        
        let dayText = (1...30).contains(day) ? lunarDaySymbols[day - 1] : ""
        let shortLunar = (day == 1) ? monthText : dayText
        let fullLunar = "\(ganzhiYear) (\(zodiac)) \(monthText)\(dayText)"
        
        return LunarInfo(
            year: year,
            month: month,
            day: day,
            isLeapMonth: isLeapMonth,
            daysInMonth: daysInMonth,
            ganzhiYear: ganzhiYear,
            zodiac: zodiac,
            lunarMonthText: monthText,
            lunarDayText: dayText,
            shortLunar: shortLunar,
            fullLunar: fullLunar
        )
    }
    
    /**
     根据公历日期，准确获取其对应的天干地支纪年
     - Parameter date: 公历日期
     - Returns: 天干地支字符串，例如 "甲辰年"
     */
    static func getGanzhiYear(for date: Date) -> String {
        let year = chineseCalendar.component(.year, from: date)
        let stemIndex = positiveMod(year - 1, 10)
        let branchIndex = positiveMod(year - 1, 12)
        return heavenlyStems[stemIndex] + earthlyBranches[branchIndex] + "年"
    }
    
    /**
     根据公历日期，获取其对应的天干地支纪月
     - Parameter date: 公历日期
     - Returns: 天干地支字符串，例如 "辛丑月"
     */
    static func getGanzhiMonth(for date: Date) -> String {
        let calendar = chineseCalendar
        let components = calendar.dateComponents([.year, .month], from: date)
        guard let year = components.year, let month = components.month, (1...12).contains(month) else {
            return ""
        }
        
        // 月干支（五虎遁）：月干 = (年干序号 × 2 + 月数) % 10，序号按甲 = 1 起算；
        // yearStemIndex 为 0 起算，故 +1 代入公式，结果 +9 转回 0 起算索引
        let yearStemIndex = positiveMod(year - 1, 10)
        let monthStemIndex = positiveMod((yearStemIndex + 1) * 2 + month + 9, 10)
        // 月支固定：正月建寅，(月数 + 1) % 12
        let monthBranchIndex = positiveMod(month + 1, 12)
        
        return heavenlyStems[monthStemIndex] + earthlyBranches[monthBranchIndex] + "月"
    }
    
    /**
     根据公历日期,获取农历月
     - Parameter date: 公历日期
     - Returns: 农历月字符串,例如"正月"或"闰四月"
     */
    static func getLunarMonth(for date: Date) -> String {
        let components = chineseCalendar.dateComponents([.month, .isLeapMonth], from: date)
        
        guard let lunarMonth = components.month, (1...12).contains(lunarMonth) else {
            return ""
        }
        
        let monthString = lunarMonthSymbols[lunarMonth - 1]
        let isLeapMonth = components.isLeapMonth == true
        return isLeapMonth ? "闰" + monthString : monthString
    }
    
    /**
     根据公历日期，获取农历日
     - Parameter date: 公历日期
     - Returns: 农历日字符串，例如 "初一"
     */
    static func getLunarDay(for date: Date) -> String {
        let lunarDay = chineseCalendar.component(.day, from: date)
        guard (1...30).contains(lunarDay) else { return "" }
        return lunarDaySymbols[lunarDay - 1]
    }
    
    /**
     根据公历日期，准确获取其对应的生肖
     - Parameter date: 公历日期
     - Returns: 生肖字符串，例如 "龙"
     */
    static func getZodiac(for date: Date) -> String {
        let year = chineseCalendar.component(.year, from: date)
        let branchIndex = positiveMod(year - 1, 12)
        return zodiacSymbols[branchIndex]
    }
}
