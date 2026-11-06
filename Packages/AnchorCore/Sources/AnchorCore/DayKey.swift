import Foundation

/// A calendar day in the user's local calendar, independent of time of day and time zone offsets.
///
/// Check-ins are keyed by `DayKey` rather than by a `Date` at midnight, because midnight can be
/// ambiguous or missing on DST transition days, and a `Date` shifts day when the time zone changes.
public struct DayKey: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The local day that `date` falls on in `calendar` (which carries the time zone).
    public init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Parses `yyyy-MM-dd`. Returns nil for malformed or impossible dates such as `2026-02-30`.
    public init?(string: String) {
        let parts = string.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day) else { return nil }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(identifier: "UTC")!
        let candidate = DayKey(year: year, month: month, day: day)
        // Round-trip to reject days that don't exist in that month.
        guard DayKey(candidate.date(in: gregorian), calendar: gregorian) == candidate else { return nil }
        self = candidate
    }

    /// `yyyy-MM-dd`, the format used for storage and for the backend `date` column.
    public var string: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var description: String { string }

    /// Local noon on this day. Noon always exists, even on days whose midnight is skipped by DST.
    public func date(in calendar: Calendar) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: 12)
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    /// The first instant of this day in `calendar`.
    public func startOfDay(in calendar: Calendar) -> Date {
        calendar.startOfDay(for: date(in: calendar))
    }

    /// Calendar-day arithmetic (not 24-hour arithmetic), so it is safe across DST changes.
    public func adding(days: Int, calendar: Calendar) -> DayKey {
        guard let shifted = calendar.date(byAdding: .day, value: days, to: date(in: calendar)) else { return self }
        return DayKey(shifted, calendar: calendar)
    }

    /// 1 = Sunday … 7 = Saturday, matching `Calendar.component(.weekday, from:)`.
    public func weekday(in calendar: Calendar) -> Int {
        calendar.component(.weekday, from: date(in: calendar))
    }

    /// Number of calendar days from `self` to `other` (negative if `other` is earlier).
    public func days(until other: DayKey, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: date(in: calendar), to: other.date(in: calendar)).day ?? 0
    }

    public static func today(calendar: Calendar = .current, now: Date = Date()) -> DayKey {
        DayKey(now, calendar: calendar)
    }

    public static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

extension DayKey: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let key = DayKey(string: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid day: \(raw)")
        }
        self = key
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}
