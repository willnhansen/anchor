import Foundation
import Testing
@testable import AnchorCore

@Suite("ProgressCalculator")
struct ProgressCalculatorTests {
    let cal = makeCalendar()
    // Sun 2026-11-01 … Sat 2026-11-07
    var week: [DayKey] { WeekCalendar.week(containing: day("2026-11-05"), calendar: cal) }
    let health = UUID()
    let learning = UUID()

    func habit(
        _ recurrence: Recurrence = .daily,
        value: UUID? = nil,
        start: String = "2026-01-01",
        done: [String]
    ) -> HabitSnapshot {
        HabitSnapshot(
            id: UUID(), valueID: value, recurrence: recurrence,
            startDay: day(start), completedDays: Set(done.map(day))
        )
    }

    @Test("daily habit: completed over 7 scheduled days")
    func dailyHabit() {
        let run = habit(done: ["2026-11-01", "2026-11-02", "2026-11-04"])
        #expect(ProgressCalculator.completion(for: run, in: week, calendar: cal) == Completion(completed: 3, scheduled: 7))
    }

    @Test("check-ins on unscheduled days don't count")
    func unscheduledIgnored() {
        let gym = habit(.weekdaysOnly, done: ["2026-11-01", "2026-11-02", "2026-11-07"])
        #expect(ProgressCalculator.completion(for: gym, in: week, calendar: cal) == Completion(completed: 1, scheduled: 5))
    }

    @Test("a habit added mid-week isn't penalized for earlier days")
    func startDay() {
        let read = habit(start: "2026-11-04", done: ["2026-11-04"])
        #expect(ProgressCalculator.completion(for: read, in: week, calendar: cal) == Completion(completed: 1, scheduled: 4))
    }

    @Test("check-ins outside the week are ignored")
    func outsideWeek() {
        let run = habit(done: ["2026-10-31", "2026-11-08"])
        #expect(ProgressCalculator.completion(for: run, in: week, calendar: cal).completed == 0)
    }

    @Test("groups by value, with untagged habits under nil")
    func byValue() {
        let habits = [
            habit(value: health, done: ["2026-11-01", "2026-11-02"]),
            habit(.weekdaysOnly, value: health, done: ["2026-11-02"]),
            habit(value: learning, done: ["2026-11-03"]),
            habit(value: nil, done: [])
        ]
        let byValue = ProgressCalculator.completionByValue(habits, in: week, calendar: cal)
        #expect(byValue[health] == Completion(completed: 3, scheduled: 12))
        #expect(byValue[learning] == Completion(completed: 1, scheduled: 7))
        #expect(byValue[nil] == Completion(completed: 0, scheduled: 7))
        #expect(ProgressCalculator.overall(habits, in: week, calendar: cal) == Completion(completed: 4, scheduled: 26))
    }

    @Test("fraction is 0 when nothing is scheduled")
    func emptyFraction() {
        #expect(Completion().fraction == 0)
        #expect(Completion(completed: 1, scheduled: 4).fraction == 0.25)
    }

    @Test("streak counts back and doesn't break on an unfinished today")
    func streak() {
        let run = habit(done: ["2026-11-02", "2026-11-03", "2026-11-04"])
        #expect(ProgressCalculator.currentStreak(for: run, today: day("2026-11-05"), calendar: cal) == 3)
        let doneToday = habit(done: ["2026-11-04", "2026-11-05"])
        #expect(ProgressCalculator.currentStreak(for: doneToday, today: day("2026-11-05"), calendar: cal) == 2)
        let broken = habit(done: ["2026-11-01", "2026-11-02"])
        #expect(ProgressCalculator.currentStreak(for: broken, today: day("2026-11-05"), calendar: cal) == 0)
    }

    @Test("streak skips unscheduled days")
    func streakSkipsWeekend() {
        // Fri 11-06 and Mon 11-09 done; weekend unscheduled.
        let gym = habit(.weekdaysOnly, done: ["2026-11-05", "2026-11-06", "2026-11-09"])
        #expect(ProgressCalculator.currentStreak(for: gym, today: day("2026-11-09"), calendar: cal) == 3)
    }

    @Test("streak stops at the habit's start day")
    func streakStart() {
        let new = habit(start: "2026-11-04", done: ["2026-11-04", "2026-11-05"])
        #expect(ProgressCalculator.currentStreak(for: new, today: day("2026-11-05"), calendar: cal) == 2)
    }
}

@Suite("LapseCheck")
struct LapseCheckTests {
    let cal = makeCalendar()

    func status(checkIn: String?, seen: String?, linked: String = "2026-10-01", today: String = "2026-11-05") -> LapseStatus {
        LapseCheck.status(
            lastCheckIn: checkIn.map(day), lastSeen: seen.map(day), linkedSince: day(linked),
            today: day(today), thresholdDays: 2, calendar: cal
        )
    }

    @Test("on track within the threshold")
    func onTrack() {
        #expect(status(checkIn: "2026-11-03", seen: "2026-11-05") == .onTrack)
    }

    @Test("lapsed when opening the app but not checking in")
    func lapsed() {
        #expect(status(checkIn: "2026-11-02", seen: "2026-11-05") == .lapsed(daysSinceLastCheckIn: 3))
    }

    @Test("inactive (possible uninstall) beats lapsed")
    func inactive() {
        #expect(status(checkIn: "2026-10-20", seen: "2026-10-30") == .inactive(daysSinceLastSeen: 6))
    }

    @Test("a fresh link isn't flagged for history before it existed")
    func freshLink() {
        #expect(status(checkIn: nil, seen: nil, linked: "2026-11-04") == .onTrack)
        #expect(status(checkIn: "2026-09-01", seen: "2026-11-05", linked: "2026-11-04") == .onTrack)
    }

    @Test("no check-ins ever after linking eventually lapses")
    func neverCheckedIn() {
        #expect(status(checkIn: nil, seen: "2026-11-05", linked: "2026-11-01") == .lapsed(daysSinceLastCheckIn: 4))
    }

    @Test("threshold is strictly greater-than, across DST fall-back")
    func boundary() {
        #expect(status(checkIn: "2026-10-31", seen: "2026-11-02", today: "2026-11-02") == .onTrack)
        #expect(status(checkIn: "2026-10-31", seen: "2026-11-03", today: "2026-11-03") == .lapsed(daysSinceLastCheckIn: 3))
    }
}
