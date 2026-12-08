//
//  CalendarEvent.swift
//  MacCalendar
//
//  Created by ruihelin on 2025/9/28.
//

import SwiftUI

struct CodableColor: Codable, Hashable {
    var red: Double
    var green: Double
    var blue: Double
    var opacity: Double

    init(color: Color) {
        // 提取 RGBA
        guard let cgColor = color.cgColor, let components = cgColor.components, components.count >= 3 else {
            self.red = 0; self.green = 0; self.blue = 0; self.opacity = 1
            return
        }
        self.red = Double(components[0])
        self.green = Double(components[1])
        self.blue = Double(components[2])
        self.opacity = Double(cgColor.alpha)
    }

    var color: Color {
        Color(red: red, green: green, blue: blue, opacity: opacity)
    }
}

struct CalendarEvent: Identifiable, Hashable {
    static let daysIndicatorIDPrefix = "days-indicator-"
    let id: String
    /// EventKit 原始事件标识符（重复日程的所有实例共享同一个 eventIdentifier）
    let eventIdentifier: String
    /// 原始实例开始时间（用于精准定位重复日程的单个实例）
    let occurrenceStartDate: Date
    /// 日历标题
    let calendar_title: String?
    /// 是否允许修改
    let allowsModify: Bool?
    /// 标题
    var title: String
    /// 位置
    var location: String?
    /// 是否全天
    var isAllDay: Bool
    /// 开始时间
    var startDate: Date
    /// 结束时间
    var endDate: Date
    /// 颜色
    let color: CodableColor
    /// 备注
    var notes: String?
    /// 链接地址
    var url: URL?
    /// 组织者
    var organizer: CalendarEventPerson?
    /// 受邀者
    var attendees: [CalendarEventPerson]?
    var isDaysIndicator: Bool { id.hasPrefix(Self.daysIndicatorIDPrefix) }

    init(
        id: String,
        eventIdentifier: String? = nil,
        occurrenceStartDate: Date? = nil,
        calendar_title: String?,
        allowsModify: Bool?,
        title: String,
        location: String?,
        isAllDay: Bool,
        startDate: Date,
        endDate: Date,
        color: CodableColor,
        notes: String?,
        url: URL?,
        organizer: CalendarEventPerson?,
        attendees: [CalendarEventPerson]?
    ) {
        self.id = id
        self.eventIdentifier = eventIdentifier ?? id
        self.occurrenceStartDate = occurrenceStartDate ?? startDate
        self.calendar_title = calendar_title
        self.allowsModify = allowsModify
        self.title = title
        self.location = location
        self.isAllDay = isAllDay
        self.startDate = startDate
        self.endDate = endDate
        self.color = color
        self.notes = notes
        self.url = url
        self.organizer = organizer
        self.attendees = attendees
    }
}

struct CalendarEventPerson:Hashable,Equatable
{
    let name:String?
    let url:URL?
}
