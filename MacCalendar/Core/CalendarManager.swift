//
//  CalendarManager.swift
//  MacCalendar
//
//  Created by ruihelin on 2025/9/28.
//

import Combine
import SwiftUI
import EventKit

@MainActor
class CalendarManager: ObservableObject {
    @Published var calendarDays: [CalendarDay] = []
    @Published var calendarInfos: [CalendarInfo] = []
    @Published var selectedMonth: Date = Date()
    @Published var selectedDay: Date = Date()
    @Published var selectedDayLunar: String = ""
    @Published var selectedDayEvents: [CalendarEvent] = []
    @Published var authorizationStatus: EKAuthorizationStatus = .notDetermined
    @Published var weekdays: [String] = []
    
    private var calendar: Calendar { Calendar.Based }
    private let eventStore = EKEventStore()
    private var cancellables = Set<AnyCancellable>()
    private var loadTask: Task<Void, Never>?
    
    private static let maxCacheEntries = 24
    private var calendarDataCache: [String: (day: Date, days: [CalendarDay])] = [:]
    private var eventsCache: [String: (day: Date, events: [CalendarEvent])] = [:]
    
    private struct CalendarSettingsSnapshot: Equatable {
        let firstDayInWeek: FirstDayInWeek
        let showWeekNumber: Bool
        let showDaysIndicator: Bool
    }
    private var lastSettingsSnapshot: CalendarSettingsSnapshot?
    
    init() {
        updateSettingsDrivenState(initial: true)
        
        loadTask = Task {
            await loadCalendarInfo()
            await loadCalendarDays(date: selectedMonth)
            getSelectedDayEvents(date: Date())
        }
        
        // 订阅日历数据库变化的通知
        subscribeToCalendarChanges()
        
        NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateSettingsDrivenState(initial: false)
            }
            .store(in: &cancellables)
        
        NotificationCenter.default
            .publisher(for: .NSSystemTimeZoneDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshEvents()
            }
            .store(in: &cancellables)
        
        NotificationCenter.default
            .publisher(for: .NSCalendarDayChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshEvents()
            }
            .store(in: &cancellables)
    }
    
    private func updateSettingsDrivenState(initial: Bool) {
        let snapshot = CalendarSettingsSnapshot(
            firstDayInWeek: SettingsManager.firstDayInWeek,
            showWeekNumber: SettingsManager.showWeekNumber,
            showDaysIndicator: SettingsManager.showDaysIndicator
        )
        
        guard initial || snapshot != lastSettingsSnapshot else { return }
        
        let previous = lastSettingsSnapshot
        lastSettingsSnapshot = snapshot
        
        let newWeekdays = CalendarGridHelper.weekdays(firstDayInWeek: snapshot.firstDayInWeek)
        if weekdays != newWeekdays {
            weekdays = newWeekdays
        }
        
        guard !initial, let previous = previous else { return }
        
        let structureChanged = previous.firstDayInWeek != snapshot.firstDayInWeek
            || previous.showWeekNumber != snapshot.showWeekNumber
        
        if structureChanged {
            scheduleLoad(for: selectedMonth, updateSelectedDay: true)
        } else if previous.showDaysIndicator != snapshot.showDaysIndicator {
            getSelectedDayEvents(date: selectedDay)
        }
    }
    
    private func scheduleLoad(for targetMonth: Date, updateSelectedDay: Bool = false, targetSelectedDay: Date? = nil) {
        loadTask?.cancel()
        loadTask = Task {
            await loadCalendarDays(date: targetMonth)
            guard !Task.isCancelled else { return }
            if let targetSelectedDay {
                getSelectedDayEvents(date: targetSelectedDay)
            } else if updateSelectedDay {
                getSelectedDayEvents(date: selectedDay)
            }
        }
    }
    
    func resetToToday() {
        let today = Date()
        selectedMonth = today
        scheduleLoad(for: today, targetSelectedDay: today)
    }
    
    func goToCurrentMonth() async {
        selectedMonth = Date()
        await loadCalendarDays(date: selectedMonth)
    }
    
    func goToCustomizeMonth(year: Int, month: Int) {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = 1
        
        if let targetDate = calendar.date(from: components) {
            selectedMonth = targetDate
            scheduleLoad(for: targetDate)
        }
    }
    
    func goToNextMonth() {
        if let nextMonth = calendar.date(byAdding: .month, value: 1, to: selectedMonth) {
            selectedMonth = nextMonth
            scheduleLoad(for: nextMonth)
        }
    }
    
    func goToPreviousMonth() {
        if let prevMonth = calendar.date(byAdding: .month, value: -1, to: selectedMonth) {
            selectedMonth = prevMonth
            scheduleLoad(for: prevMonth)
        }
    }
    
    func getSelectedDayEvents(date: Date) {
        selectedDay = date
        let cal = calendar
        let matchedDay = calendarDays.first { day in
            guard !day.is_weekNumber, let dayDate = day.date else { return false }
            return cal.isDate(dayDate, inSameDayAs: date)
        }
        
        selectedDayLunar = matchedDay?.full_lunar ?? ""
        let events = matchedDay?.events ?? []
        
        if SettingsManager.showDaysIndicator {
            let dayIndicatorEvent = createDaysIndicatorEvent(date: date)
            selectedDayEvents = [dayIndicatorEvent] + events
        } else {
            selectedDayEvents = events
        }
    }
    
    private func createDaysIndicatorEvent(date: Date) -> CalendarEvent {
        let greenColor = Color(red: 0.2, green: 0.7, blue: 0.3)
        return CalendarEvent(
            id: "\(CalendarEvent.daysIndicatorIDPrefix)\(Int64(calendar.startOfDay(for: date).timeIntervalSince1970))",
            calendar_title: nil,
            allowsModify: false,
            title: DateHelper.daysFromToday(to: date),
            location: nil,
            isAllDay: true,
            startDate: date,
            endDate: date,
            color: CodableColor(color: greenColor),
            notes: nil,
            url: nil,
            organizer: nil,
            attendees: nil
        )
    }
    
    func setCalendarSelected(id: String, isSelected: Bool) {
        guard let index = calendarInfos.firstIndex(where: { $0.id == id }) else { return }
        guard calendarInfos[index].isSelected != isSelected else { return }
        calendarInfos[index].isSelected = isSelected
        persistFilterCalendarIds()
        refreshEvents()
    }
    
    func refreshEvents() {
        // 清除缓存，确保获取最新数据
        calendarDataCache.removeAll()
        eventsCache.removeAll()
        scheduleLoad(for: selectedMonth, updateSelectedDay: true)
    }
    
    func loadCalendarDays(date: Date) async {
        syncAuthorizationStatus()
        
        let cal = calendar
        guard let monthStart = cal.dateInterval(of: .month, for: date)?.start else {
            return
        }
        
        let todayStart = cal.startOfDay(for: Date())
        let firstDayInWeek = SettingsManager.firstDayInWeek == .monday ? 2 : 1
        let showWeekNumber = SettingsManager.showWeekNumber
        let cacheKey = "\(Int64(monthStart.timeIntervalSince1970))|\(firstDayInWeek)|\(showWeekNumber)"
        
        if let cached = calendarDataCache[cacheKey], cached.day == todayStart {
            self.calendarDays = cached.days
            return
        }
        
        guard authorizationStatus == .fullAccess else {
            let days = generateCalendarGrid(for: date, events: [:])
            storeCalendarCache(key: cacheKey, day: todayStart, days: days)
            self.calendarDays = days
            return
        }
        
        guard let gridDates = CalendarGridHelper.generateDateGrid(for: date, firstDayInWeek: firstDayInWeek),
              let firstDate = gridDates.first,
              let lastDate = gridDates.last else {
            return
        }
        
        // lastDate 是网格最后一天的 00:00:00，必须延展到次日 00:00:00 才不会漏掉末日的非全天日程
        let queryEndDate = cal.date(byAdding: .day, value: 1, to: lastDate) ?? lastDate.addingTimeInterval(86400)
        let events = getEventsByDate(from: firstDate, to: queryEndDate, todayStart: todayStart)
        guard !Task.isCancelled else { return }
        
        let groupedEvents = groupEventsByDay(events: events)
        let days = generateCalendarGrid(for: date, events: groupedEvents)
        
        storeCalendarCache(key: cacheKey, day: todayStart, days: days)
        self.calendarDays = days
    }
    
    func loadCalendarInfo() async {
        syncAuthorizationStatus()
        guard authorizationStatus == .fullAccess else {
            self.calendarInfos = []
            return
        }
        
        let allEKCalendars = eventStore.calendars(for: .event)
        let savedIDs = getFilterCalendarIds()
        
        // 仅在从未保存过筛选配置（savedIDs == nil）时默认全选；
        // 若用户显式取消勾选全部日历（savedIDs == []），保留全不选状态。
        let effectiveIDs = savedIDs ?? Set(allEKCalendars.map { $0.calendarIdentifier })
        
        let updatedInfos = allEKCalendars.map { calendar in
            CalendarInfo(
                id: calendar.calendarIdentifier,
                title: calendar.title,
                color: Color(calendar.cgColor),
                isSelected: effectiveIDs.contains(calendar.calendarIdentifier)
            )
        }.sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
        
        self.calendarInfos = updatedInfos
    }
    
    func updateEvent(event: CalendarEvent) async throws {
        syncAuthorizationStatus()
        guard authorizationStatus == .fullAccess else {
            throw CalendarError.noPermission
        }
        
        guard let ekEvent = resolveEKEvent(for: event) else {
            throw CalendarError.eventNotFound
        }
        
        guard ekEvent.calendar.allowsContentModifications else {
            throw CalendarError.calendarNotModifiable
        }
        
        ekEvent.title = event.title
        ekEvent.startDate = event.startDate
        ekEvent.endDate = event.endDate
        ekEvent.isAllDay = event.isAllDay
        ekEvent.location = event.location
        ekEvent.notes = event.notes
        ekEvent.url = event.url
        
        do {
            try eventStore.save(ekEvent, span: .thisEvent, commit: true)
            refreshEvents()
        } catch {
            throw CalendarError.catchError(error)
        }
    }
    
    func deleteEvent(_ event: CalendarEvent) async throws {
        syncAuthorizationStatus()
        guard authorizationStatus == .fullAccess else {
            throw CalendarError.noPermission
        }
        
        guard let ekEvent = resolveEKEvent(for: event) else {
            throw CalendarError.eventNotFound
        }
        
        guard ekEvent.calendar.allowsContentModifications else {
            throw CalendarError.calendarNotModifiable
        }
        
        do {
            try eventStore.remove(ekEvent, span: .thisEvent, commit: true)
            refreshEvents()
        } catch {
            throw CalendarError.catchError(error)
        }
    }
    
    // MARK: 私有辅助类
    
    /// 精准定位 EventKit 事件实例（针对重复日程，按原实例开始时间匹配具体 occurrence，避免误改/误删主实例）
    private func resolveEKEvent(for event: CalendarEvent) -> EKEvent? {
        let searchStart = event.occurrenceStartDate.addingTimeInterval(-60)
        let searchEnd = event.occurrenceStartDate.addingTimeInterval(60)
        let predicate = eventStore.predicateForEvents(withStart: searchStart, end: searchEnd, calendars: nil)
        let matches = eventStore.events(matching: predicate)
        if let exact = matches.first(where: {
            $0.eventIdentifier == event.eventIdentifier
                && abs($0.startDate.timeIntervalSince(event.occurrenceStartDate)) < 1.0
        }) {
            return exact
        }
        return eventStore.event(withIdentifier: event.eventIdentifier)
    }
    
    private func subscribeToCalendarChanges() {
        NotificationCenter.default
            .publisher(for: .EKEventStoreChanged, object: eventStore)
            .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                Task {
                    await self.loadCalendarInfo()
                    self.refreshEvents()
                }
            }
            .store(in: &cancellables)
    }
    
    func syncAuthorizationStatus() {
        authorizationStatus = EKEventStore.authorizationStatus(for: .event)
    }
    
    func requestAccessIfNeeded() async {
        syncAuthorizationStatus()
        
        guard authorizationStatus == .notDetermined else { return }
        
        do {
            let granted = try await eventStore.requestFullAccessToEvents()
            authorizationStatus = granted ? .fullAccess : .denied
        } catch {
            authorizationStatus = .denied
        }
    }
    
    func getDisplayName(participant: EKParticipant) -> String {
        let rawName = participant.name ?? ""
        if rawName.contains("@") {
            let components = rawName.components(separatedBy: "@")
            if let firstPart = components.first, !firstPart.isEmpty {
                return firstPart
            }
        }
        return rawName
    }
    
    private func getEventsByDate(from startDate: Date, to endDate: Date, todayStart: Date) -> [CalendarEvent] {
        let cacheKey = "\(Int64(startDate.timeIntervalSince1970))-\(Int64(endDate.timeIntervalSince1970))"
        if let cached = eventsCache[cacheKey], cached.day == todayStart {
            return cached.events
        }
        
        let calendarsToFetch: [EKCalendar]?
        if let ids = getFilterCalendarIds() {
            if ids.isEmpty {
                return []
            }
            let allCalendars = eventStore.calendars(for: .event)
            let filtered = allCalendars.filter { ids.contains($0.calendarIdentifier) }
            if filtered.isEmpty {
                return []
            }
            calendarsToFetch = filtered
        } else {
            // 从未配置筛选时默认查询所有日历
            calendarsToFetch = nil
        }
        
        let predicate = eventStore.predicateForEvents(withStart: startDate, end: endDate, calendars: calendarsToFetch)
        let ekEvents = eventStore.events(matching: predicate)
        
        let events = ekEvents.map { ekEvent in
            let eventId = ekEvent.eventIdentifier ?? UUID().uuidString
            let occurrenceId = "\(eventId)@\(Int64(ekEvent.startDate.timeIntervalSince1970))"
            return CalendarEvent(
                id: occurrenceId,
                eventIdentifier: eventId,
                occurrenceStartDate: ekEvent.startDate,
                calendar_title: ekEvent.calendar.title,
                allowsModify: ekEvent.calendar.allowsContentModifications,
                title: ekEvent.title ?? "",
                location: ekEvent.location,
                isAllDay: ekEvent.isAllDay,
                startDate: ekEvent.startDate,
                endDate: ekEvent.endDate,
                color: CodableColor(color: Color(nsColor: ekEvent.calendar.color)),
                notes: ekEvent.notes,
                url: ekEvent.url,
                organizer: ekEvent.organizer.map { CalendarEventPerson(name: $0.name, url: $0.url) },
                attendees: ekEvent.attendees?
                    .map { participant in
                        let prettyName = getDisplayName(participant: participant)
                        return CalendarEventPerson(name: prettyName, url: participant.url)
                    }
                    .sorted { person1, person2 in
                        let name1 = person1.name ?? ""
                        let name2 = person2.name ?? ""
                        return name1.localizedCaseInsensitiveCompare(name2) == .orderedAscending
                    }
                ?? []
            )
        }
        
        storeEventsCache(key: cacheKey, day: todayStart, events: events)
        return events
    }
    
    private func persistFilterCalendarIds() {
        let selectedIDs = calendarInfos.filter { $0.isSelected }.map { $0.id }
        if let data = try? JSONEncoder().encode(selectedIDs) {
            SettingsManager.filterCalendar = data
        }
    }
    
    /// 返回 nil 表示用户从未保存过筛选配置（默认全选）；返回空集合表示用户显式取消勾选全部日历。
    private func getFilterCalendarIds() -> Set<String>? {
        let rawData = SettingsManager.filterCalendar
        guard !rawData.isEmpty else { return nil }
        if let decodedIDs = try? JSONDecoder().decode([String].self, from: rawData) {
            return Set(decodedIDs)
        }
        return nil
    }
    
    private func storeCalendarCache(key: String, day: Date, days: [CalendarDay]) {
        if calendarDataCache.count >= Self.maxCacheEntries {
            calendarDataCache = calendarDataCache.filter { $0.value.day == day }
            if calendarDataCache.count >= Self.maxCacheEntries {
                calendarDataCache.removeAll()
            }
        }
        calendarDataCache[key] = (day, days)
    }
    
    private func storeEventsCache(key: String, day: Date, events: [CalendarEvent]) {
        if eventsCache.count >= Self.maxCacheEntries {
            eventsCache = eventsCache.filter { $0.value.day == day }
            if eventsCache.count >= Self.maxCacheEntries {
                eventsCache.removeAll()
            }
        }
        eventsCache[key] = (day, events)
    }
    
    private func groupEventsByDay(events: [CalendarEvent]) -> [Date: [CalendarEvent]] {
        let cal = calendar
        var groupedEvents = [Date: [CalendarEvent]]()
        
        for event in events {
            let startDay = cal.startOfDay(for: event.startDate)
            // 零时长事件（start == end）也必须归入开始当天，否则会从网格上消失
            var currentDay = startDay
            while currentDay < event.endDate || currentDay == startDay {
                groupedEvents[currentDay, default: []].append(event)
                guard let nextDay = cal.date(byAdding: .day, value: 1, to: currentDay) else {
                    break
                }
                currentDay = nextDay
            }
        }
        return groupedEvents
    }
    
    private func generateCalendarGrid(for date: Date, events: [Date: [CalendarEvent]]) -> [CalendarDay] {
        let cal = calendar
        let firstDayInWeek = SettingsManager.firstDayInWeek == .monday ? 2 : 1
        let basicDays = CalendarGridHelper.generateBasicCalendarData(for: date, firstDayInWeek: firstDayInWeek, today: Date())
        
        var newDays: [CalendarDay] = []
        newDays.reserveCapacity(basicDays.count)
        
        for day in basicDays {
            let dayStart = cal.startOfDay(for: day.date)
            let dayEvents = events[dayStart] ?? []
            
            newDays.append(CalendarDay(
                is_today: day.isToday,
                is_currentMonth: day.isCurrentMonth,
                date: day.date,
                short_lunar: day.shortLunar,
                full_lunar: day.fullLunar,
                holidays: day.holidays,
                solar_term: day.solarTerm,
                offday: day.offday,
                events: dayEvents
            ))
        }
        
        guard SettingsManager.showWeekNumber else {
            return newDays
        }
        
        var withWeekNumbers: [CalendarDay] = []
        withWeekNumbers.reserveCapacity(newDays.count + 6)
        
        for (rowIndex, startIdx) in stride(from: 0, to: newDays.count, by: 7).enumerated() {
            let group = Array(newDays[startIdx..<min(startIdx + 7, newDays.count)])
            let weekNum = CalendarGridHelper.calculateWeekOfYear(for: group.first?.date, firstDayInWeek: firstDayInWeek)
            let weekItem = CalendarDay(
                id: "week-\(rowIndex)-\(weekNum)",
                is_weekNumber: true,
                weekNumber: weekNum
            )
            withWeekNumbers.append(weekItem)
            withWeekNumbers.append(contentsOf: group)
        }
        
        return withWeekNumbers
    }
}
