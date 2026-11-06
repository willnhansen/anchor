import Foundation

/// The minimum a progress calculation needs to know about a habit. Built from SwiftData models in the
/// app, or from backend rows in the coach view, so both compute progress the same way.
public struct HabitSnapshot: Sendable, Identifiable {
    public let id: UUID
    public let valueID: UUID?
    public let recurrence: Recurrence
    /// Days before this are not counted as scheduled (a habit added on Wednesday isn't "missed" Monday).
    public let startDay: DayKey
    public let completedDays: Set<DayKey>

    public init(id: UUID, valueID: UUID?, recurrence: Recurrence, startDay: DayKey, completedDays: Set<DayKey>) {
        self.id = id
        self.valueID = valueID
        self.recurrence = recurrence
        self.startDay = startDay
        self.completedDays = completedDays
    }
}

public struct Completion: Equatable, Sendable {
    public var completed: Int
    public var scheduled: Int

    public init(completed: Int = 0, scheduled: Int = 0) {
        self.completed = completed
        self.scheduled = scheduled
    }

    /// 0…1; a habit with nothing scheduled counts as 0.
    public var fraction: Double {
        scheduled == 0 ? 0 : Double(completed) / Double(scheduled)
    }

    public static func + (lhs: Completion, rhs: Completion) -> Completion {
        Completion(completed: lhs.completed + rhs.completed, scheduled: lhs.scheduled + rhs.scheduled)
    }

    public static func += (lhs: inout Completion, rhs: Completion) {
        lhs = lhs + rhs
    }
}

public enum ProgressCalculator {
    /// Days in `days` on which `habit` is expected.
    public static func scheduledDays(for habit: HabitSnapshot, in days: [DayKey], calendar: Calendar) -> [DayKey] {
        days.filter { $0 >= habit.startDay && habit.recurrence.isScheduled(on: $0, calendar: calendar) }
    }

    /// Completed / scheduled for one habit over `days`. Check-ins on unscheduled days don't count.
    public static func completion(for habit: HabitSnapshot, in days: [DayKey], calendar: Calendar) -> Completion {
        let scheduled = scheduledDays(for: habit, in: days, calendar: calendar)
        let done = scheduled.filter(habit.completedDays.contains).count
        return Completion(completed: done, scheduled: scheduled.count)
    }

    /// Completion summed per value. Habits without a value are grouped under `nil`.
    public static func completionByValue(
        _ habits: [HabitSnapshot],
        in days: [DayKey],
        calendar: Calendar
    ) -> [UUID?: Completion] {
        habits.reduce(into: [:]) { result, habit in
            result[habit.valueID, default: Completion()] += completion(for: habit, in: days, calendar: calendar)
        }
    }

    /// Completion across all habits.
    public static func overall(_ habits: [HabitSnapshot], in days: [DayKey], calendar: Calendar) -> Completion {
        habits.reduce(Completion()) { $0 + completion(for: $1, in: days, calendar: calendar) }
    }

    /// Consecutive scheduled days completed, counting back from `today`. Today doesn't break the
    /// streak if it isn't done yet.
    public static func currentStreak(for habit: HabitSnapshot, today: DayKey, calendar: Calendar) -> Int {
        guard !habit.recurrence.isEmpty else { return 0 }
        var streak = 0
        // An unfinished today is still "in progress", so start counting from yesterday.
        var day = habit.completedDays.contains(today) ? today : today.adding(days: -1, calendar: calendar)
        while day >= habit.startDay {
            if habit.recurrence.isScheduled(on: day, calendar: calendar) {
                guard habit.completedDays.contains(day) else { break }
                streak += 1
            }
            day = day.adding(days: -1, calendar: calendar)
        }
        return streak
    }
}
