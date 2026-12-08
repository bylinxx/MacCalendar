//
//  EventDetailCard.swift
//  MacCalendar
//
//  Created by ruihelin on 2025/9/28.
//

import SwiftUI

struct EventDetailView: View {
    @EnvironmentObject var calendarManager: CalendarManager
    @Environment(\.dismiss) private var dismiss
    
    let event: CalendarEvent
    
    @State private var showingDeleteConfirmation = false
    @State private var showingDeleteError = false
    @State private var deleteErrorMessage = ""

    private var trimmedLocation: String? {
        guard let location = event.location?.trimmingCharacters(in: .whitespacesAndNewlines), !location.isEmpty else {
            return nil
        }
        return location.replacingOccurrences(of: "\n", with: " ")
    }

    private var trimmedNotes: String? {
        guard let notes = event.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty else {
            return nil
        }
        return event.notes
    }

    private func displayAddress(for url: URL?) -> String {
        guard let url = url else { return "" }
        if url.scheme?.lowercased() == "mailto" {
            return String(url.absoluteString.dropFirst("mailto:".count))
        }
        return url.absoluteString
    }

    var body: some View {
        // popover 内 alert 回调执行时机不确定，body 求值时捕获引用，避免闭包内再走环境查找
        let manager = calendarManager
        let isSameDay = Calendar.Based.isDate(event.startDate, inSameDayAs: event.endDate)
        return VStack(alignment: .leading, spacing: 8) {
            Text(event.title)
                .font(.headline)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Image(systemName: "clock")
                    .frame(width: 20)
                    .scaledToFit()
                Text(DateHelper.formatDate(date: event.startDate, format: "yyyy/MM/dd"))
                if event.isAllDay {
                    if !isSameDay {
                        Text("-")
                        Text(DateHelper.formatDate(date: event.endDate, format: "yyyy/MM/dd"))
                    }
                    Text("全天")
                } else {
                    HStack(spacing: 0) {
                        Text(DateHelper.formatDate(date: event.startDate, format: "HH:mm"))
                        Text("-")
                        if !isSameDay {
                            Text(DateHelper.formatDate(date: event.endDate, format: "MM/dd HH:mm"))
                        } else {
                            Text(DateHelper.formatDate(date: event.endDate, format: "HH:mm"))
                        }
                        if let timespan = DateHelper.formattedDuration(from: event.startDate, to: event.endDate) {
                            Text("（\(timespan)）")
                        }
                    }
                }
                
                Spacer()
                
                Button(action: {
                    AppDelegate.shared?.openEventEditWindow(event: event)
                }) {
                    Image(systemName: "square.and.pencil")
                        .foregroundStyle(.blue)
                }
                
                if event.allowsModify != false {
                    Button(action: {
                        showingDeleteConfirmation = true
                    }) {
                        Image(systemName: "trash")
                            .foregroundStyle(.red)
                    }
                }
            }
            .font(.subheadline)
            .foregroundColor(.secondary)
            
            if let location = trimmedLocation {
                HStack {
                    Image(systemName: "location")
                        .frame(width: 20)
                        .scaledToFit()
                    Text(location)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            
            if let organizer = event.organizer {
                let name = organizer.name ?? ""
                let address = displayAddress(for: organizer.url)
                
                HStack {
                    Image(systemName: "person")
                        .frame(width: 20)
                        .scaledToFit()
                    Text(address.isEmpty ? name : "\(name) (\(address))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            
            if let attendees = event.attendees, !attendees.isEmpty {
                let attendeesText = attendees.map { participant -> String in
                    let name = participant.name ?? ""
                    let address = displayAddress(for: participant.url)
                    return address.isEmpty ? name : "\(name)(\(address))"
                }.joined(separator: ", ")

                HStack(alignment: .top) {
                    Image(systemName: "person.2")
                        .frame(width: 20)
                        .scaledToFit()
                    Text(attendeesText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            
            if let notes = trimmedNotes {
                Divider()
                
                ScrollView {
                    Text(notes)
                        .font(.body)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
                }
                .frame(maxHeight: 500)
            }
            
            if let event_url = event.url {
                let url = UrlHelper.normalizeURL(from: event_url)
                HStack {
                    Image(systemName: "link")
                    Link(url.absoluteString, destination: url)
                }
            }
        }
        .padding()
        .frame(width: 350)
        .alert("确认删除", isPresented: $showingDeleteConfirmation) {
            Button("删除", role: .destructive) {
                Task {
                    do {
                        try await manager.deleteEvent(event)
                        dismiss()
                    } catch {
                        deleteErrorMessage = error.localizedDescription
                        showingDeleteError = true
                    }
                }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("确定要删除事件“\(event.title)”吗？此操作无法撤销。")
        }
        .alert("删除失败", isPresented: $showingDeleteError) {
            Button("好的", role: .cancel) {}
        } message: {
            Text(deleteErrorMessage)
        }
    }
}
