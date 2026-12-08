//
//  OffdayHelper.swift
//  MacCalendar
//
//  Created by ruihelin on 2025/12/12.
//

import Foundation
import os

public class OffdayHelper {
    private static let cache = OSAllocatedUnfairLock(initialState: [Int: [String: Bool]]())

    public static func checkOffdayStatus(for date: Date) -> Bool? {
        let components = Calendar.Based.dateComponents([.year, .month, .day], from: date)
        guard let year = components.year, let month = components.month, let day = components.day else {
            return nil
        }

        let yearIndex: [String: Bool]
        if let cached = cache.withLock({ $0[year] }) {
            yearIndex = cached
        } else {
            let loaded = loadYearData(year: year)
            cache.withLock { $0[year] = loaded }
            yearIndex = loaded
        }

        guard !yearIndex.isEmpty else { return nil }
        let dateString = String(format: "%04d-%02d-%02d", year, month, day)
        return yearIndex[dateString]
    }

    private static func loadYearData(year: Int) -> [String: Bool] {
        let fileName = "\(year)"

        // 优先尝试从 data 目录读取，再从资源根目录读取
        var targetURL = Bundle.main.url(forResource: fileName, withExtension: "json", subdirectory: "data")
        if targetURL == nil {
            targetURL = Bundle.main.url(forResource: fileName, withExtension: "json")
        }

        guard let fileURL = targetURL,
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(OffdayDataResponse.self, from: data) else {
            return [:]
        }

        var index: [String: Bool] = [:]
        index.reserveCapacity(decoded.days.count)
        for item in decoded.days {
            index[item.date] = item.isOffDay
        }
        return index
    }
}
