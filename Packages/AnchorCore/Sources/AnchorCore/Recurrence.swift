import Foundation

/// Which weekdays a habit is expected on. Weekdays use `Calendar` numbering: 1 = Sunday … 7 = Saturday.
public struct Recurrence: Hashable, Codable, Sendable {
    public let weekdays: Set<Int>

    public init(weekdays: some Sequence<Int>) {
        self.weekdays = Set(weekdays.filter { (1...7).contains($0) })
    }

    public static let daily = Recurrence(weekdays: 1...7)
    public static let weekdaysOnly = Recurrence(weekdays: 2...6)
    public static let weekends = Recurrence(weekdays: [1, 7])

    public var isDaily: Bool { weekdays.count == 7 }
    public var isEmpty: Bool { weekdays.isEmpty }

    public func isScheduled(on day: DayKey, calendar: Calendar) -> Bool {
        weekdays.contains(day.weekday(in: calendar))
    }

    /// Short human-readable description, e.g. "Every day", "Weekdays", "Mon, Wed, Fri".
    public func summary(calendar: Calendar) -> String {
        if isDaily { return "Every day" }
        if self == .weekdaysOnly { return "Weekdays" }
        if self == .weekends { return "Weekends" }
        if isEmpty { return "Never" }
        let symbols = calendar.shortWeekdaySymbols
        return WeekCalendar.orderedWeekdays(calendar: calendar)
            .filter(weekdays.contains)
            .map { symbols[$0 - 1] }
            .joined(separator: ", ")
    }
}
