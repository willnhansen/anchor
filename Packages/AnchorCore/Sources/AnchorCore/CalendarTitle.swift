import Foundation

/// How a task shows up as a calendar event title, and how an event title edited in the Calendar app
/// reads back. A finished task's event is prefixed with "✓ ".
public enum CalendarTitle {
    public static let doneMark = "✓"

    public static func make(_ title: String, isDone: Bool) -> String {
        isDone ? "\(doneMark) \(title)" : title
    }

    /// The task title and done state an event title stands for. Tolerates a missing space after the
    /// mark and stray whitespace, since people type these by hand in Calendar.
    public static func parse(_ eventTitle: String) -> (title: String, isDone: Bool) {
        let trimmed = eventTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(doneMark) else { return (trimmed, false) }
        let rest = trimmed.dropFirst(doneMark.count).trimmingCharacters(in: .whitespacesAndNewlines)
        return (rest, true)
    }
}
