import Foundation
import SwiftData
import UserNotifications
import AnchorCore

/// Local habit reminders. Each habit with a reminder time gets one notification per day it's still due
/// over the next week (scheduled days not yet done, or for "N a week" habits, days in a week that hasn't
/// hit its goal). Rebuilt from scratch whenever habits or check-ins change and when the app comes forward,
/// so checking a habit off cancels today's reminder. Reminders never leave the device.
@MainActor
final class ReminderScheduler {
    static let shared = ReminderScheduler()

    private let center = UNUserNotificationCenter.current()
    private let prefix = "habit-"
    /// iOS keeps at most 64 pending requests per app; leave headroom.
    private let maxPending = 60
    private var pending: Task<Void, Never>?

    /// Asks for permission the first time; afterwards it's a no-op.
    func requestAuthorizationIfNeeded() async {
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// Rebuilds every habit reminder. Cheap enough to call after each save.
    func reschedule(in context: ModelContext, calendar: Calendar = .current, now: Date = .now,
                    askPermission: Bool = false) {
        let habits = (try? context.fetch(FetchDescriptor<Habit>(predicate: #Predicate { !$0.isArchived }))) ?? []
        let requests = Self.requests(for: habits, calendar: calendar, now: now, limit: maxPending)
        pending?.cancel()
        pending = Task { [center, prefix] in
            if askPermission { await self.requestAuthorizationIfNeeded() }
            let ours = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: ours)
            guard !requests.isEmpty, !Task.isCancelled else { return }
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional || status == .ephemeral else { return }
            for request in requests {
                try? await center.add(request)
            }
        }
    }

    /// The notification requests for `habits`, soonest first, capped at `limit`.
    static func requests(for habits: [Habit], calendar: Calendar, now: Date, limit: Int) -> [UNNotificationRequest] {
        let today = DayKey(now, calendar: calendar)
        var items: [(Date, UNNotificationRequest)] = []
        for habit in habits {
            guard let minutes = habit.reminderMinutes else { continue }
            let snapshot = habit.snapshot
            for day in ProgressCalculator.reminderDays(for: snapshot, from: today, calendar: calendar) {
                var parts = calendar.dateComponents([.year, .month, .day], from: day.date(in: calendar))
                parts.hour = minutes / 60
                parts.minute = minutes % 60
                guard let fire = calendar.date(from: parts), fire > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = habit.name
                content.body = body(for: habit, snapshot: snapshot, day: day, calendar: calendar)
                content.sound = .default
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                let id = "habit-\(habit.id.uuidString)-\(day.string)"
                items.append((fire, UNNotificationRequest(identifier: id, content: content, trigger: trigger)))
            }
        }
        return items.sorted { $0.0 < $1.0 }.prefix(limit).map(\.1)
    }

    private static func body(for habit: Habit, snapshot: HabitSnapshot, day: DayKey, calendar: Calendar) -> String {
        var lines: [String] = []
        if let target = snapshot.weeklyTarget {
            let week = WeekCalendar.weekStart(containing: day, calendar: calendar)
            let done = ProgressCalculator.doneInWeek(snapshot, weekStart: week, calendar: calendar)
            lines.append("\(done) of \(target) this week.")
        }
        if let value = habit.value {
            let why = value.why?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            lines.append(why.isEmpty ? "For \(value.label)." : "\(value.label): \(why)")
        }
        return lines.joined(separator: " ")
    }
}
