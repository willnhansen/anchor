import Foundation
import Testing
@testable import AnchorCore

@Suite("WeekCalendar")
struct WeekCalendarTests {
    @Test("Sunday-start week containing a Thursday")
    func sundayStart() {
        let week = WeekCalendar.week(containing: day("2026-11-05"), calendar: makeCalendar(firstWeekday: 1))
        #expect(week.first == day("2026-11-01"))
        #expect(week.last == day("2026-11-07"))
    }

    @Test("Monday-start week containing a Sunday puts Sunday last")
    func mondayStartSunday() {
        let week = WeekCalendar.week(containing: day("2026-11-08"), calendar: makeCalendar(firstWeekday: 2))
        #expect(week.first == day("2026-11-02"))
        #expect(week.last == day("2026-11-08"))
    }

    @Test("a week that spans New Year")
    func newYear() {
        let sunday = WeekCalendar.week(containing: day("2026-12-31"), calendar: makeCalendar(firstWeekday: 1))
        #expect(sunday.map(\.string) == [
            "2026-12-27", "2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02"
        ])
        let monday = WeekCalendar.week(containing: day("2027-01-03"), calendar: makeCalendar(firstWeekday: 2))
        #expect(monday.first == day("2026-12-28"))
        #expect(monday.last == day("2027-01-03"))
    }

    @Test("DST weeks still have 7 distinct consecutive days", arguments: ["2026-03-10", "2026-11-04"])
    func dstWeek(_ raw: String) {
        let cal = makeCalendar("America/New_York")
        let week = WeekCalendar.week(containing: day(raw), calendar: cal)
        #expect(Set(week).count == 7)
        for (earlier, later) in zip(week, week.dropFirst()) {
            #expect(earlier.days(until: later, calendar: cal) == 1)
        }
    }

    @Test("every day of a week maps back to the same week start")
    func stableStart() {
        let cal = makeCalendar(firstWeekday: 2)
        let week = WeekCalendar.week(containing: day("2026-11-05"), calendar: cal)
        for member in week {
            #expect(WeekCalendar.weekStart(containing: member, calendar: cal) == week[0])
        }
    }

    @Test("week offsets move whole weeks")
    func offsets() {
        let cal = makeCalendar()
        #expect(WeekCalendar.week(offset: -1, from: day("2026-11-05"), calendar: cal).first == day("2026-10-25"))
        #expect(WeekCalendar.week(offset: 1, from: day("2026-11-05"), calendar: cal).first == day("2026-11-08"))
    }

    @Test("ordered weekdays follow firstWeekday")
    func orderedWeekdays() {
        #expect(WeekCalendar.orderedWeekdays(calendar: makeCalendar(firstWeekday: 1)) == [1, 2, 3, 4, 5, 6, 7])
        #expect(WeekCalendar.orderedWeekdays(calendar: makeCalendar(firstWeekday: 2)) == [2, 3, 4, 5, 6, 7, 1])
    }
}

@Suite("Recurrence")
struct RecurrenceTests {
    let cal = makeCalendar()

    @Test("daily is scheduled every day")
    func daily() {
        let week = WeekCalendar.week(containing: day("2026-11-05"), calendar: cal)
        #expect(week.allSatisfy { Recurrence.daily.isScheduled(on: $0, calendar: cal) })
    }

    @Test("weekdays-only skips Saturday and Sunday")
    func weekdaysOnly() {
        #expect(!Recurrence.weekdaysOnly.isScheduled(on: day("2026-11-07"), calendar: cal))
        #expect(!Recurrence.weekdaysOnly.isScheduled(on: day("2026-11-08"), calendar: cal))
        #expect(Recurrence.weekdaysOnly.isScheduled(on: day("2026-11-09"), calendar: cal))
    }

    @Test("ignores out-of-range weekday numbers")
    func sanitizes() {
        #expect(Recurrence(weekdays: [0, 2, 8, 9]).weekdays == [2])
    }

    @Test("summaries")
    func summaries() {
        #expect(Recurrence.daily.summary(calendar: cal) == "Every day")
        #expect(Recurrence.weekdaysOnly.summary(calendar: cal) == "Weekdays")
        #expect(Recurrence.weekends.summary(calendar: cal) == "Weekends")
        #expect(Recurrence(weekdays: [6, 2, 4]).summary(calendar: cal) == "Mon, Wed, Fri")
        #expect(Recurrence(weekdays: [1, 3]).summary(calendar: makeCalendar(firstWeekday: 2)) == "Tue, Sun")
        #expect(Recurrence(weekdays: []).summary(calendar: cal) == "Never")
    }
}
