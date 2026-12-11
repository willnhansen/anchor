import EventKit
import Foundation

/// Keeps tasks in the user's calendar. Uses full access (iOS 17+) so Anchor can find the events it
/// created again: checking a task off marks its event done, and deleting a task removes its event.
/// It only ever touches events whose identifiers it stored on a `TaskItem`; it doesn't read or
/// change anything else. Habits must never come through here.
@MainActor
final class CalendarService {
    static let shared = CalendarService()

    enum CalendarError: LocalizedError {
        case accessDenied

        var errorDescription: String? {
            "Calendar access is off. You can turn it on in Settings › Privacy & Security › Calendars."
        }
    }

    /// Which calendar new task events go to (an `EKCalendar.calendarIdentifier`); nil = the default.
    static let calendarKey = "taskCalendarID"

    /// Shown in front of a finished task's event title.
    static let doneMark = "✓ "

    private let store = EKEventStore()

    var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// Every calendar Anchor may add events to, from every account on the phone (iCloud, Google,
    /// Outlook, …), grouped by account. Empty until access is granted.
    func writableCalendars() -> [(account: String, calendars: [EKCalendar])] {
        guard hasAccess else { return [] }
        let writable = store.calendars(for: .event).filter(\.allowsContentModifications)
        return Dictionary(grouping: writable) { $0.source?.title ?? "Other" }
            .map { (account: $0.key, calendars: $0.value.sorted { $0.title < $1.title }) }
            .sorted { $0.account < $1.account }
    }

    /// The chosen calendar if it still exists and is writable, else the phone's default.
    private var targetCalendar: EKCalendar? {
        if let id = UserDefaults.standard.string(forKey: Self.calendarKey),
           let calendar = store.calendar(withIdentifier: id), calendar.allowsContentModifications {
            return calendar
        }
        return store.defaultCalendarForNewEvents
    }

    /// Asks for access up front (used by the calendar picker). Returns whether it's granted.
    func requestAccess() async -> Bool {
        (try? await ensureAccess()) != nil
    }

    /// Asks only when the user turns on "Add to Calendar". (Also upgrades an older write-only grant.)
    private func ensureAccess() async throws {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            return
        case .notDetermined, .writeOnly:
            guard try await store.requestFullAccessToEvents() else { throw CalendarError.accessDenied }
        default:
            throw CalendarError.accessDenied
        }
    }

    /// Adds a 30-minute event ending at the task's due time. Returns the event identifier.
    func addEvent(for task: TaskItem) async throws -> String? {
        try await ensureAccess()
        let event = EKEvent(eventStore: store)
        event.calendar = targetCalendar
        apply(task, to: event)
        try store.save(event, span: .thisEvent)
        return event.eventIdentifier
    }

    /// Brings the task's event in line with it (title, time, done). Never prompts. If the user
    /// deleted the event in Calendar, forgets it.
    func update(_ task: TaskItem) {
        guard hasAccess, let id = task.calendarEventID else { return }
        guard let event = store.event(withIdentifier: id) else {
            task.calendarEventID = nil
            return
        }
        apply(task, to: event)
        try? store.save(event, span: .thisEvent)
    }

    /// Removes the task's event, if Anchor added one and it still exists. Never prompts.
    func removeEvent(for task: TaskItem) {
        guard hasAccess, let id = task.calendarEventID, let event = store.event(withIdentifier: id) else { return }
        try? store.remove(event, span: .thisEvent)
        task.calendarEventID = nil
    }

    /// A finished task keeps its event (it's a record of when it was due) but is marked done and
    /// loses its reminder; an open one gets the reminder back.
    private func apply(_ task: TaskItem, to event: EKEvent) {
        event.title = (task.isDone ? Self.doneMark : "") + task.title
        event.endDate = task.dueDate
        event.startDate = task.dueDate.addingTimeInterval(-30 * 60)
        event.alarms = task.isDone ? nil : [EKAlarm(relativeOffset: -60 * 60)]
    }
}
