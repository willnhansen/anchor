import EventKit
import Foundation
import AnchorCore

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

    /// Adds a 30-minute event ending at the task's due time, in `calendarID` (or the saved choice,
    /// or the phone's default). Returns the event identifier.
    func addEvent(for task: TaskItem, in calendarID: String? = nil) async throws -> String? {
        try await ensureAccess()
        let event = EKEvent(eventStore: store)
        event.calendar = calendar(calendarID) ?? targetCalendar
        apply(task, to: event)
        event.alarms = task.isDone ? nil : [EKAlarm(relativeOffset: -60 * 60)]
        try store.save(event, span: .thisEvent)
        return event.eventIdentifier
    }

    /// The calendar a task's event is in, if it has one.
    func calendarID(of task: TaskItem) -> String? {
        guard hasAccess, let id = task.calendarEventID else { return nil }
        return store.event(withIdentifier: id)?.calendar?.calendarIdentifier
    }

    /// Pushes an in-app change to the task's event: title, due time, done state, and optionally which
    /// calendar it's in. Reminders are only touched when the done state changed, so ones the user set
    /// up in Calendar survive a rename. Never prompts. If the event is gone, forgets it.
    func update(_ task: TaskItem, doneChanged: Bool = false, moveTo calendarID: String? = nil) {
        guard hasAccess, let id = task.calendarEventID else { return }
        guard let event = store.event(withIdentifier: id) else {
            task.calendarEventID = nil
            return
        }
        apply(task, to: event)
        if doneChanged { event.alarms = task.isDone ? nil : [EKAlarm(relativeOffset: -60 * 60)] }
        if let target = calendar(calendarID), target != event.calendar { event.calendar = target }
        try? store.save(event, span: .thisEvent)
    }

    /// Removes the task's event, if Anchor added one and it still exists. Never prompts.
    func removeEvent(for task: TaskItem) {
        guard hasAccess, let id = task.calendarEventID, let event = store.event(withIdentifier: id) else { return }
        try? store.remove(event, span: .thisEvent)
        task.calendarEventID = nil
    }

    /// Pulls edits made in the Calendar app back into tasks: a new title or time, a "✓" added or
    /// removed, or the event deleted (the task stays, just no longer on the calendar). Returns true
    /// if any task changed.
    @discardableResult
    func pullChanges(into tasks: [TaskItem]) -> Bool {
        guard hasAccess else { return false }
        var changed = false
        for task in tasks {
            guard let id = task.calendarEventID else { continue }
            guard let event = store.event(withIdentifier: id) else {
                task.calendarEventID = nil
                changed = true
                continue
            }
            let edit = CalendarTitle.parse(event.title ?? "")
            if !edit.title.isEmpty, edit.title != task.title {
                task.title = edit.title
                changed = true
            }
            if let end = event.endDate, abs(end.timeIntervalSince(task.dueDate)) >= 1 {
                task.dueDate = end
                changed = true
            }
            if edit.isDone != task.isDone {
                task.isDone = edit.isDone
                event.alarms = task.isDone ? nil : [EKAlarm(relativeOffset: -60 * 60)]
                try? store.save(event, span: .thisEvent)
                changed = true
            }
        }
        return changed
    }

    private func calendar(_ id: String?) -> EKCalendar? {
        guard let id, !id.isEmpty, let calendar = store.calendar(withIdentifier: id),
              calendar.allowsContentModifications else { return nil }
        return calendar
    }

    /// Title (with "✓" when done) and time. A new event lasts 30 minutes; an existing one keeps the
    /// length the user gave it in Calendar, ending at the due time.
    private func apply(_ task: TaskItem, to event: EKEvent) {
        let length = event.startDate.flatMap { start in event.endDate.map { $0.timeIntervalSince(start) } } ?? 30 * 60
        event.title = CalendarTitle.make(task.title, isDone: task.isDone)
        event.endDate = task.dueDate
        event.startDate = task.dueDate.addingTimeInterval(-max(length, 0))
    }
}
