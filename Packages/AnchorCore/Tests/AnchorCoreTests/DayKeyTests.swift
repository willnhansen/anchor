import Foundation
import Testing
@testable import AnchorCore

@Suite("DayKey")
struct DayKeyTests {
    @Test("parses and formats yyyy-MM-dd")
    func roundTrip() {
        #expect(day("2026-11-05").string == "2026-11-05")
        #expect(DayKey(year: 2027, month: 1, day: 2).string == "2027-01-02")
    }

    @Test("rejects malformed and impossible dates", arguments: [
        "2026-02-30", "2026-13-01", "2026-1-01", "26-01-01", "2026/01/01", "", "2026-00-10", "2025-02-29"
    ])
    func rejectsInvalid(_ raw: String) {
        #expect(DayKey(string: raw) == nil)
    }

    @Test("accepts leap day")
    func leapDay() {
        #expect(DayKey(string: "2028-02-29") != nil)
    }

    @Test("ordering is chronological")
    func ordering() {
        #expect(day("2026-12-31") < day("2027-01-01"))
        #expect(day("2026-02-10") < day("2026-10-02"))
    }

    @Test("adding days crosses month and year boundaries")
    func addingAcrossBoundaries() {
        let cal = makeCalendar()
        #expect(day("2026-12-31").adding(days: 1, calendar: cal) == day("2027-01-01"))
        #expect(day("2026-03-01").adding(days: -1, calendar: cal) == day("2026-02-28"))
        #expect(day("2028-03-01").adding(days: -1, calendar: cal) == day("2028-02-29"))
    }

    @Test("adding days is DST-safe in New York (spring forward and fall back)")
    func dstNewYork() {
        let cal = makeCalendar("America/New_York")
        // 2026-03-08: clocks skip 2:00 → 3:00. 2026-11-01: 2:00 repeats.
        #expect(day("2026-03-07").adding(days: 1, calendar: cal) == day("2026-03-08"))
        #expect(day("2026-03-08").adding(days: 1, calendar: cal) == day("2026-03-09"))
        #expect(day("2026-10-31").adding(days: 1, calendar: cal) == day("2026-11-01"))
        #expect(day("2026-11-01").adding(days: 1, calendar: cal) == day("2026-11-02"))
        #expect(day("2026-03-01").days(until: day("2026-03-15"), calendar: cal) == 14)
        #expect(day("2026-10-25").days(until: day("2026-11-08"), calendar: cal) == 14)
    }

    @Test("handles a day whose midnight doesn't exist (São Paulo 2018-11-04)")
    func skippedMidnight() {
        let cal = makeCalendar("America/Sao_Paulo")
        let skipped = day("2018-11-04")
        #expect(day("2018-11-03").adding(days: 1, calendar: cal) == skipped)
        #expect(skipped.adding(days: 1, calendar: cal) == day("2018-11-05"))
        #expect(DayKey(skipped.startOfDay(in: cal), calendar: cal) == skipped)
    }

    @Test("the same instant is a different day in different time zones")
    func timeZones() {
        // 2026-11-05 03:00 UTC
        let instant = Date(timeIntervalSince1970: 1_793_847_600)
        #expect(DayKey(instant, calendar: makeCalendar("UTC")) == day("2026-11-05"))
        #expect(DayKey(instant, calendar: makeCalendar("America/Los_Angeles")) == day("2026-11-04"))
        #expect(DayKey(instant, calendar: makeCalendar("Asia/Tokyo")) == day("2026-11-05"))
    }

    @Test("late-night check-in belongs to the local day")
    func lateNight() {
        let cal = makeCalendar("America/Los_Angeles")
        let elevenFiftyNine = cal.date(from: DateComponents(year: 2026, month: 11, day: 5, hour: 23, minute: 59))!
        #expect(DayKey(elevenFiftyNine, calendar: cal) == day("2026-11-05"))
    }

    @Test("weekday numbering matches Calendar (1 = Sunday)")
    func weekday() {
        let cal = makeCalendar()
        #expect(day("2026-11-01").weekday(in: cal) == 1)
        #expect(day("2026-11-05").weekday(in: cal) == 5)
        #expect(day("2026-11-07").weekday(in: cal) == 7)
    }

    @Test("encodes as a plain string")
    func codable() throws {
        let data = try JSONEncoder().encode([day("2026-11-05")])
        #expect(String(decoding: data, as: UTF8.self) == "[\"2026-11-05\"]")
        #expect(try JSONDecoder().decode([DayKey].self, from: data) == [day("2026-11-05")])
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([DayKey].self, from: Data("[\"nope\"]".utf8))
        }
    }
}
