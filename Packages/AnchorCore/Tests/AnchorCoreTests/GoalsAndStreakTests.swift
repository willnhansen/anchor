import Foundation
import Testing
@testable import AnchorCore

/// "N times a week" habits, best streaks, and which days want a reminder.
@Suite("Flexible goals, best streak, reminders")
struct GoalsAndStreakTests {
    let cal = makeCalendar()
    // Weeks (Sun–Sat): Oct 25–31, Nov 1–7, Nov 8–14.

    func habit(
        _ recurrence: Recurrence = .daily,
        target: Int? = nil,
        start: String = "2026-10-01",
        done: [String]
    ) -> HabitSnapshot {
        HabitSnapshot(id: UUID(), valueID: nil, recurrence: recurrence, startDay: day(start),
                      completedDays: Set(done.map(day)), weeklyTarget: target)
    }

    var week: [DayKey] { WeekCalendar.week(containing: day("2026-11-04"), calendar: cal) }

    // MARK: - Flexible completion

    @Test("3× a week: any three days complete the week; extras don't overflow")
    func flexibleCompletion() {
        let gym = habit(target: 3, done: ["2026-11-01", "2026-11-03", "2026-11-06", "2026-11-07"])
        #expect(ProgressCalculator.completion(for: gym, in: week, calendar: cal) == Completion(completed: 3, scheduled: 3))
    }

    @Test("3× a week, partway through: the goal is pro-rated to the days so far, rounded up")
    func flexiblePartialWeek() {
        let gym = habit(target: 3, done: ["2026-11-02"])
        // Sun–Wed is 4 of 7 days: 3 × 4/7 = 1.7, so the goal so far is 2.
        let soFar = week.filter { $0 <= day("2026-11-04") }
        #expect(ProgressCalculator.completion(for: gym, in: soFar, calendar: cal) == Completion(completed: 1, scheduled: 2))
        // Ahead of pace still caps at 100%.
        let keen = habit(target: 3, done: ["2026-11-01", "2026-11-02", "2026-11-03"])
        #expect(ProgressCalculator.completion(for: keen, in: soFar, calendar: cal) == Completion(completed: 2, scheduled: 2))
        // On day one the goal is already 1, never 0.
        let first = week.filter { $0 <= day("2026-11-01") }
        #expect(ProgressCalculator.completion(for: gym, in: first, calendar: cal) == Completion(completed: 0, scheduled: 1))
    }

    @Test("so far this week: fixed-day habits count only days up to today")
    func fixedSoFar() {
        let run = habit(done: ["2026-11-01", "2026-11-03"])
        let soFar = week.filter { $0 <= day("2026-11-04") }
        #expect(ProgressCalculator.completion(for: run, in: soFar, calendar: cal) == Completion(completed: 2, scheduled: 4))
    }

    @Test("flexible over two weeks counts each week separately")
    func flexibleTwoWeeks() {
        let gym = habit(target: 2, done: ["2026-11-01", "2026-11-02", "2026-11-03", "2026-11-09"])
        let twoWeeks = week + WeekCalendar.week(containing: day("2026-11-10"), calendar: cal)
        #expect(ProgressCalculator.completion(for: gym, in: twoWeeks, calendar: cal) == Completion(completed: 3, scheduled: 4))
    }

    @Test("a flexible habit started after a week ended doesn't count that week")
    func flexibleStart() {
        let gym = habit(target: 2, start: "2026-11-08", done: [])
        #expect(ProgressCalculator.completion(for: gym, in: week, calendar: cal) == Completion())
    }

    @Test("a flexible habit has no fixed scheduled days")
    func flexibleNoScheduledDays() {
        #expect(ProgressCalculator.scheduledDays(for: habit(target: 3, done: []), in: week, calendar: cal).isEmpty)
    }

    @Test("weekly target is clamped to 1…6")
    func clamp() {
        #expect(habit(target: 0, done: []).weeklyTarget == 1)
        #expect(habit(target: 9, done: []).weeklyTarget == 6)
    }

    // MARK: - Streaks

    @Test("flexible streak counts weeks that hit the target; an unfinished this-week doesn't break it")
    func flexibleStreak() {
        let gym = habit(target: 2, done: [
            "2026-10-26", "2026-10-28",   // week of Oct 25: hit
            "2026-11-02", "2026-11-05",   // week of Nov 1: hit
            "2026-11-09",                 // week of Nov 8: 1 of 2 so far
        ])
        #expect(ProgressCalculator.currentStreak(for: gym, today: day("2026-11-10"), calendar: cal) == 2)
        let finished = habit(target: 2, done: ["2026-10-26", "2026-10-28", "2026-11-02", "2026-11-05",
                                               "2026-11-09", "2026-11-10"])
        #expect(ProgressCalculator.currentStreak(for: finished, today: day("2026-11-10"), calendar: cal) == 3)
    }

    @Test("best streak survives a later break (fixed days)")
    func bestStreakFixed() {
        // Daily: Oct 1–5 done (5), Oct 6 missed, Oct 7–8 done (2, current).
        let read = habit(done: ["2026-10-01", "2026-10-02", "2026-10-03", "2026-10-04", "2026-10-05",
                                "2026-10-07", "2026-10-08"])
        #expect(ProgressCalculator.bestStreak(for: read, today: day("2026-10-08"), calendar: cal) == 5)
        #expect(ProgressCalculator.currentStreak(for: read, today: day("2026-10-08"), calendar: cal) == 2)
    }

    @Test("best streak skips rest days, and an unfinished today doesn't reset it")
    func bestStreakRestDays() {
        let lift = habit(Recurrence(weekdays: [2, 4, 6]), start: "2026-11-01",
                         done: ["2026-11-02", "2026-11-04", "2026-11-06"])
        // Mon Nov 9 is scheduled and not done yet.
        #expect(ProgressCalculator.bestStreak(for: lift, today: day("2026-11-09"), calendar: cal) == 3)
    }

    @Test("best streak, flexible, in weeks")
    func bestStreakFlexible() {
        let gym = habit(target: 1, start: "2026-10-25", done: ["2026-10-26", "2026-11-02", "2026-11-15"])
        // Oct 25 ✓, Nov 1 ✓, Nov 8 ✗, Nov 15 ✓ → best 2.
        #expect(ProgressCalculator.bestStreak(for: gym, today: day("2026-11-16"), calendar: cal) == 2)
    }

    // MARK: - Reminders

    @Test("fixed habit: reminders only on scheduled days not yet done")
    func remindersFixed() {
        let lift = habit(Recurrence(weekdays: [2, 4, 6]), done: ["2026-11-02"])
        let days = ProgressCalculator.reminderDays(for: lift, from: day("2026-11-02"), calendar: cal)
        #expect(days == [day("2026-11-04"), day("2026-11-06")])   // Mon done; Wed, Fri left this run of 7
    }

    @Test("flexible habit: reminders stop for the week once the target is hit")
    func remindersFlexible() {
        let gym = habit(target: 2, done: ["2026-11-02", "2026-11-03"])
        let days = ProgressCalculator.reminderDays(for: gym, from: day("2026-11-04"), calendar: cal)
        // Rest of the week of Nov 1 is covered; next week starts Sun Nov 8.
        #expect(days == [day("2026-11-08"), day("2026-11-09"), day("2026-11-10")])
    }

    @Test("no reminders before the habit starts")
    func remindersStart() {
        let read = habit(start: "2026-11-06", done: [])
        let days = ProgressCalculator.reminderDays(for: read, from: day("2026-11-04"), count: 4, calendar: cal)
        #expect(days == [day("2026-11-06"), day("2026-11-07")])
    }
}

@Suite("Month grid")
struct MonthGridTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.firstWeekday = 1
        return calendar
    }

    @Test func december2026StartsOnTuesday() {
        let grid = WeekCalendar.monthGrid(offset: 0, from: DayKey(year: 2026, month: 12, day: 10), calendar: calendar)
        #expect(grid.count % 7 == 0)
        #expect(grid.prefix(2).allSatisfy { $0 == nil })
        #expect(grid[2] == DayKey(year: 2026, month: 12, day: 1))
        #expect(grid.compactMap { $0 }.count == 31)
    }

    @Test func offsetsCrossYears() {
        let today = DayKey(year: 2026, month: 12, day: 10)
        #expect(WeekCalendar.monthGrid(offset: 1, from: today, calendar: calendar).compactMap { $0 }.first
                == DayKey(year: 2027, month: 1, day: 1))
        #expect(WeekCalendar.monthGrid(offset: -12, from: today, calendar: calendar).compactMap { $0 }.first
                == DayKey(year: 2025, month: 12, day: 1))
        #expect(WeekCalendar.monthGrid(offset: -10, from: today, calendar: calendar).compactMap { $0 }.count
                == 28) // Feb 2026
    }

    @Test func mondayFirstWeekPadsDifferently() {
        var monday = calendar
        monday.firstWeekday = 2
        let grid = WeekCalendar.monthGrid(offset: 0, from: DayKey(year: 2026, month: 12, day: 10), calendar: monday)
        #expect(grid[1] == DayKey(year: 2026, month: 12, day: 1))
    }
}
