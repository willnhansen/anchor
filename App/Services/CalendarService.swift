import EventKit
import Foundation

/// Writes tasks to the user's calendar. Uses write-only access (iOS 17+): the app can add events
/// but never reads the user's calendar. Habits must never come through here.
@MainActor
final class CalendarService {
    static let shared = CalendarService()

    enum CalendarError: LocalizedError {
        case accessDenied

        var errorDescription: String? {
            "Calendar access is off. You can turn it on in Settings › Privacy & Security › Calendars."
        }
    }

    private let store = EKEventStore()

    private func ensureAccess() async throws {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .writeOnly, .fullAccess:
            return
        case .notDetermined:
            guard try await store.requestWriteOnlyAccessToEvents() else { throw CalendarError.accessDenied }
        default:
            throw CalendarError.accessDenied
        }
    }

    /// Adds a 30-minute event ending at the task's due time. Returns the event identifier.
    func addEvent(title: String, due: Date) async throws -> String? {
        try await ensureAccess()
        let event = EKEvent(eventStore: store)
        event.title = title
        event.endDate = due
        event.startDate = due.addingTimeInterval(-30 * 60)
        event.calendar = store.defaultCalendarForNewEvents
        event.addAlarm(EKAlarm(relativeOffset: -60 * 60))
        try store.save(event, span: .thisEvent)
        return event.eventIdentifier
    }
}
