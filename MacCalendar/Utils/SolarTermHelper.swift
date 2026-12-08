//
//  SolarTermHelper.swift
//  MacCalendar
//
//  Created by ruihelin on 2025/10/3.
//

import Foundation
import os

struct SolarTermHelper {
    enum SolarTerm: CaseIterable {
        case xiaoHan, daHan
        case liChun, yuShui
        case jingZhe, chunFen
        case qingMing, guYu
        case liXia, xiaoMan
        case mangZhong, xiaZhi
        case xiaoShu, daShu
        case liQiu, chuShu
        case baiLu, qiuFen
        case hanLu, shuangJiang
        case liDong, xiaoXue
        case daXue, dongZhi

        var chineseName: String {
            switch self {
            case .xiaoHan: return "小寒"
            case .daHan: return "大寒"
            case .liChun: return "立春"
            case .yuShui: return "雨水"
            case .jingZhe: return "惊蛰"
            case .chunFen: return "春分"
            case .qingMing: return "清明"
            case .guYu: return "谷雨"
            case .liXia: return "立夏"
            case .xiaoMan: return "小满"
            case .mangZhong: return "芒种"
            case .xiaZhi: return "夏至"
            case .xiaoShu: return "小暑"
            case .daShu: return "大暑"
            case .liQiu: return "立秋"
            case .chuShu: return "处暑"
            case .baiLu: return "白露"
            case .qiuFen: return "秋分"
            case .hanLu: return "寒露"
            case .shuangJiang: return "霜降"
            case .liDong: return "立冬"
            case .xiaoXue: return "小雪"
            case .daXue: return "大雪"
            case .dongZhi: return "冬至"
            }
        }

        /// 太阳视黄经目标角度（度）
        var targetLongitude: Double {
            switch self {
            case .chunFen: return 0
            case .qingMing: return 15
            case .guYu: return 30
            case .liXia: return 45
            case .xiaoMan: return 60
            case .mangZhong: return 75
            case .xiaZhi: return 90
            case .xiaoShu: return 105
            case .daShu: return 120
            case .liQiu: return 135
            case .chuShu: return 150
            case .baiLu: return 165
            case .qiuFen: return 180
            case .hanLu: return 195
            case .shuangJiang: return 210
            case .liDong: return 225
            case .xiaoXue: return 240
            case .daXue: return 255
            case .dongZhi: return 270
            case .xiaoHan: return 285
            case .daHan: return 300
            case .liChun: return 315
            case .yuShui: return 330
            case .jingZhe: return 345
            }
        }

        /// 牛顿迭代初始近似月日
        var approxMonthDay: (month: Int, day: Double) {
            switch self {
            case .xiaoHan: return (1, 6)
            case .daHan: return (1, 20)
            case .liChun: return (2, 4)
            case .yuShui: return (2, 19)
            case .jingZhe: return (3, 6)
            case .chunFen: return (3, 21)
            case .qingMing: return (4, 5)
            case .guYu: return (4, 20)
            case .liXia: return (5, 6)
            case .xiaoMan: return (5, 21)
            case .mangZhong: return (6, 6)
            case .xiaZhi: return (6, 21)
            case .xiaoShu: return (7, 7)
            case .daShu: return (7, 23)
            case .liQiu: return (8, 8)
            case .chuShu: return (8, 23)
            case .baiLu: return (9, 8)
            case .qiuFen: return (9, 23)
            case .hanLu: return (10, 8)
            case .shuangJiang: return (10, 23)
            case .liDong: return (11, 7)
            case .xiaoXue: return (11, 22)
            case .daXue: return (12, 7)
            case .dongZhi: return (12, 22)
            }
        }
    }

    private static let yearCache = OSAllocatedUnfairLock(initialState: [Int: [Int: String]]())

    /// 获取指定日期的节气名称（按东八区北京时间计算，覆盖 1900–2100+）。
    public static func getSolarTerm(for date: Date) -> String? {
        let components = Calendar.Based.dateComponents([.year, .month, .day], from: date)
        guard let year = components.year, let month = components.month, let day = components.day else {
            return nil
        }
        guard (1900...2150).contains(year) else {
            return nil
        }

        let yearTable = solarTermsTable(for: year)
        return yearTable[month * 100 + day]
    }

    private static func solarTermsTable(for year: Int) -> [Int: String] {
        if let cached = yearCache.withLock({ $0[year] }) {
            return cached
        }

        var table: [Int: String] = [:]
        table.reserveCapacity(24)
        let dtDays = deltaTSeconds(year: Double(year) + 0.5) / 86400.0

        for term in SolarTerm.allCases {
            let approx = term.approxMonthDay
            var jde = julianDay(year: year, month: approx.month, day: approx.day)
            let target = term.targetLongitude

            // 太阳黄经日均变化约 0.9856°/天，牛顿迭代 6 次收敛至 < 0.1 秒
            for _ in 0..<6 {
                let current = apparentSolarLongitude(jde: jde)
                var diff = target - current
                if diff > 180 { diff -= 360 }
                if diff < -180 { diff += 360 }
                let deltaDays = diff / 0.98564736
                jde += deltaDays
                if abs(deltaDays) < 1e-6 { break }
            }

            // TT -> UTC -> 北京时间 (UTC+8)
            let jdCST = jde - dtDays + 8.0 / 24.0
            let (m, d) = gregorianMonthDay(fromJulianDay: jdCST)
            table[m * 100 + d] = term.chineseName
        }

        let finalTable = table
        yearCache.withLock { cache in
            if cache.count > 64 {
                cache.removeAll()
            }
            cache[year] = finalTable
        }
        return finalTable
    }

    /// Meeus 太阳视黄经（度，范围 0..<360）
    private static func apparentSolarLongitude(jde: Double) -> Double {
        let t = (jde - 2451545.0) / 36525.0
        let t2 = t * t

        let l0 = 280.46646 + 36000.76983 * t + 0.0003032 * t2
        let mDeg = 357.52911 + 35999.05029 * t - 0.0001537 * t2
        let mRad = mDeg * .pi / 180.0

        let center = (1.914602 - 0.004817 * t - 0.000014 * t2) * sin(mRad)
            + (0.019993 - 0.000101 * t) * sin(2.0 * mRad)
            + 0.000289 * sin(3.0 * mRad)

        let trueLongitude = l0 + center
        let omegaRad = (125.04 - 1934.136 * t) * .pi / 180.0
        let apparent = trueLongitude - 0.00569 - 0.00478 * sin(omegaRad)

        let normalized = apparent.truncatingRemainder(dividingBy: 360.0)
        return normalized >= 0 ? normalized : normalized + 360.0
    }

    /// Espenak & Meeus ΔT 多项式近似（单位：秒）
    private static func deltaTSeconds(year y: Double) -> Double {
        if y < 1920 {
            let t = y - 1900
            return -2.79 + 1.494119 * t - 0.0598939 * t * t + 0.0061966 * t * t * t - 0.000197 * t * t * t * t
        } else if y < 1941 {
            let t = y - 1920
            return 21.20 + 0.84493 * t - 0.076100 * t * t + 0.0020936 * t * t * t
        } else if y < 1961 {
            let t = y - 1950
            return 29.07 + 0.407 * t - (t * t) / 233.0 + (t * t * t) / 2547.0
        } else if y < 1986 {
            let t = y - 1975
            return 45.45 + 1.067 * t - (t * t) / 260.0 - (t * t * t) / 718.0
        } else if y < 2005 {
            let t = y - 2000
            return 63.86 + 0.3345 * t - 0.060374 * t * t + 0.0017275 * t * t * t
                + 0.000651814 * t * t * t * t + 0.00002373599 * t * t * t * t * t
        } else if y < 2050 {
            let t = y - 2000
            return 62.92 + 0.32217 * t + 0.005589 * t * t
        } else {
            let u = (y - 1820.0) / 100.0
            return -20.0 + 32.0 * u * u - 0.5628 * (2150.0 - y)
        }
    }

    private static func julianDay(year: Int, month: Int, day: Double) -> Double {
        var y = year
        var m = month
        if m <= 2 {
            y -= 1
            m += 12
        }
        let a = y / 100
        let b = 2 - a + (a / 4)
        return floor(365.25 * Double(y + 4716)) + floor(30.6001 * Double(m + 1)) + day + Double(b) - 1524.5
    }

    private static func gregorianMonthDay(fromJulianDay jd: Double) -> (month: Int, day: Int) {
        let z = floor(jd + 0.5)
        let alpha = floor((z - 1867216.25) / 36524.25)
        let a = z + 1.0 + alpha - floor(alpha / 4.0)
        let b = a + 1524.0
        let c = floor((b - 122.1) / 365.25)
        let d = floor(365.25 * c)
        let e = floor((b - d) / 30.6001)
        let day = Int(b - d - floor(30.6001 * e))
        let month = Int(e < 14.0 ? e - 1.0 : e - 13.0)
        return (month, day)
    }
}
