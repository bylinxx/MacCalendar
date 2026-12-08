//
//  UrlHelper.swift
//  MacCalendar
//
//  Created by ruihelin on 2025/9/28.
//

import Foundation

struct UrlHelper {
    /// 规范化一个 URL 对象。仅当缺失 scheme 时补全 https://，保留 mailto/zoommtg 等已有合法协议。
    static func normalizeURL(from url: URL) -> URL {
        if let scheme = url.scheme, !scheme.isEmpty {
            return url
        }

        let raw = url.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return url }

        return URL(string: "https://\(raw)") ?? url
    }
}
