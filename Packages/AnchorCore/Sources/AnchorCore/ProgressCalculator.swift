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
    /// "N times a week, any days" (1–6). When set, `recurrence` is ignored: any day can count, and a
    /// week is complete once N days are done. Nil = fixed weekdays.
    public let weeklyTarget: Int?

    public init(id: UUID, valueID: UUID?, recurrence: Recurrence, startDay: DayKey, completedDays: Set<DayKey>,
                weeklyTarget: Int? = nil) {
        self.id = id
        self.valueID = valueID
        self.recurrence = recurrence
        self.startDay = startDay
        self.completedDays = completedDays
        self.weeklyTarget = weeklyTarget.map { min(max($0, 1), 6) }
    }

    public var isFlexible: Bool { weeklyTarget != nil }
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
    /// Days in `days` on which a fixed-weekday `habit` is expected. A flexible habit has no fixed days,
    /// so this is empty for it; use `completion` for its progress.
    public static func scheduledDays(for habit: HabitSnapshot, in days: [DayKey], calendar: Calendar) -> [DayKey] {
        guard !habit.isFlexible else { return [] }
        return days.filter { $0 >= habit.startDay && habit.recurrence.isScheduled(on: $0, calendar: calendar) }
    }

    /// Completed / expected for one habit over `days`.
    /// - Fixed weekdays: scheduled days done / scheduled days. Check-ins on other days don't count.
    /// - N times a week: for each week touched by `days`, min(done, goal) / goal, where the goal is N
    ///   pro-rated to the share of that week in `days` (rounded up), so a week in progress isn't judged
    ///   on days still to come. A full week's goal is N. A week that ended before the habit started doesn't count.
    ///
    /// For "so far this week", pass only the days up to today.
    public static func completion(for habit: HabitSnapshot, in days: [DayKey], calendar: Calendar) -> Completion {
        guard let target = habit.weeklyTarget else {
            let scheduled = scheduledDays(for: habit, in: days, calendar: calendar)
            let done = scheduled.filter(habit.completedDays.contains).count
            return Completion(completed: done, scheduled: scheduled.count)
        }
        let weeks = Dictionary(grouping: days) { WeekCalendar.weekStart(containing: $0, calendar: calendar) }
        return weeks.reduce(Completion()) { total, week in
            let weekEnd = week.key.adding(days: 6, calendar: calendar)
            guard weekEnd >= habit.startDay else { return total }
            let done = week.value.filter { $0 >= habit.startDay && habit.completedDays.contains($0) }.count
            let goal = Int((Double(target) * Double(min(week.value.count, 7)) / 7).rounded(.up))
            return total + Completion(completed: min(done, goal), scheduled: goal)
        }
    }

    /// Completed days in the week starting `weekStart` (on or after the habit's start).
    public static func doneInWeek(_ habit: HabitSnapshot, weekStart: DayKey, calendar: Calendar) -> Int {
        (0..<7).map { weekStart.adding(days: $0, calendar: calendar) }
            .filter { $0 >= habit.startDay && habit.completedDays.contains($0) }
            .count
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

    /// The current streak, counting back from `today`. Fixed-weekday habits count scheduled days done in
    /// a row (rest days are skipped, and an unfinished today doesn't break it). Flexible habits count
    /// weeks in a row that hit their target (this week counts once it's hit, and doesn't break it before).
    public static func currentStreak(for habit: HabitSnapshot, today: DayKey, calendar: Calendar) -> Int {
        if let target = habit.weeklyTarget {
            var week = WeekCalendar.weekStart(containing: today, calendar: calendar)
            var streak = doneInWeek(habit, weekStart: week, calendar: calendar) >= target ? 1 : 0
            week = week.adding(days: -7, calendar: calendar)
            while week.adding(days: 6, calendar: calendar) >= habit.startDay,
                  doneInWeek(habit, weekStart: week, calendar: calendar) >= target {
                streak += 1
                week = week.adding(days: -7, calendar: calendar)
            }
            return streak
        }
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

    /// The longest streak ever, in the same units as `currentStreak` (days, or weeks for flexible habits).
    public static func bestStreak(for habit: HabitSnapshot, today: DayKey, calendar: Calendar) -> Int {
        var best = 0
        var run = 0
        if let target = habit.weeklyTarget {
            var week = WeekCalendar.weekStart(containing: habit.startDay, calendar: calendar)
            let thisWeek = WeekCalendar.weekStart(containing: today, calendar: calendar)
            while week <= thisWeek {
                if doneInWeek(habit, weekStart: week, calendar: calendar) >= target {
                    run += 1
                    best = max(best, run)
                } else if week != thisWeek {
                    run = 0
                }
                week = week.adding(days: 7, calendar: calendar)
            }
            return best
        }
        var day = habit.startDay
        while day <= today {
            if habit.recurrence.isScheduled(on: day, calendar: calendar) {
                if habit.completedDays.contains(day) {
                    run += 1
                    best = max(best, run)
                } else if day != today {
                    run = 0
                }
            }
            day = day.adding(days: 1, calendar: calendar)
        }
        return best
    }

    /// Whether `day` still "wants" this habit: a scheduled day not yet done, or (flexible) any day not
    /// yet done in a week that hasn't hit its target. Drives reminders.
    public static func isDue(_ habit: HabitSnapshot, on day: DayKey, calendar: Calendar) -> Bool {
        guard day >= habit.startDay, !habit.completedDays.contains(day) else { return false }
        if let target = habit.weeklyTarget {
            let week = WeekCalendar.weekStart(containing: day, calendar: calendar)
            return doneInWeek(habit, weekStart: week, calendar: calendar) < target
        }
        return habit.recurrence.isScheduled(on: day, calendar: calendar)
    }

    /// The next `count` days from `today` (inclusive) on which a reminder should fire.
    public static func reminderDays(for habit: HabitSnapshot, from today: DayKey, count: Int = 7,
                                    calendar: Calendar) -> [DayKey] {
        (0..<count).map { today.adding(days: $0, calendar: calendar) }
            .filter { isDue(habit, on: $0, calendar: calendar) }
    }
}
