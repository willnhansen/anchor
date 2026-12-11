import Foundation

/// Week-boundary logic. The first day of the week comes from `calendar.firstWeekday`
/// (Sunday in the US locale, Monday in most of Europe).
public enum WeekCalendar {
    /// The first day of the week that contains `day`.
    public static func weekStart(containing day: DayKey, calendar: Calendar) -> DayKey {
        let offset = (day.weekday(in: calendar) - calendar.firstWeekday + 7) % 7
        return day.adding(days: -offset, calendar: calendar)
    }

    /// The seven consecutive days of the week containing `day`, in display order.
    public static func week(containing day: DayKey, calendar: Calendar) -> [DayKey] {
        let start = weekStart(containing: day, calendar: calendar)
        return (0..<7).map { start.adding(days: $0, calendar: calendar) }
    }

    /// The week `offset` weeks away from the week containing `day` (negative = past).
    public static func week(offset: Int, from day: DayKey, calendar: Calendar) -> [DayKey] {
        week(containing: day.adding(days: offset * 7, calendar: calendar), calendar: calendar)
    }

    /// Weekday numbers (1 = Sunday … 7 = Saturday) in display order for this calendar.
    public static func orderedWeekdays(calendar: Calendar) -> [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    /// The month `offset` months from the month containing `day`, as calendar rows of seven:
    /// `nil` pads the first and last weeks so each weekday stays in its column.
    public static func monthGrid(offset: Int, from day: DayKey, calendar: Calendar) -> [DayKey?] {
        var year = day.year
        var month = day.month + offset
        year += Int((Double(month - 1) / 12).rounded(.down))
        month = ((month - 1) % 12 + 12) % 12 + 1
        let first = DayKey(year: year, month: month, day: 1)
        let lead = (first.weekday(in: calendar) - calendar.firstWeekday + 7) % 7
        var cells: [DayKey?] = Array(repeating: nil, count: lead)
        var current = first
        while current.month == month {
            cells.append(current)
            current = current.adding(days: 1, calendar: calendar)
        }
        cells += Array(repeating: nil, count: (7 - cells.count % 7) % 7)
        return cells
    }
}
