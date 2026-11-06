import Foundation

/// The rule the daily lapse job applies to decide whether to email a coach. Kept here as a pure
/// function so the app's coach preview and the backend Edge Function can share test cases.
public enum LapseStatus: Equatable, Sendable {
    case onTrack
    /// The user still opens the app but hasn't checked anything off for this many days.
    case lapsed(daysSinceLastCheckIn: Int)
    /// No activity at all for this many days (covers uninstalls).
    case inactive(daysSinceLastSeen: Int)
}

public enum LapseCheck {
    /// - Parameters:
    ///   - lastCheckIn: most recent day with a completed check-in, or nil if none yet.
    ///   - lastSeen: most recent day the app synced anything (falls back to `linkedSince`).
    ///   - linkedSince: day the coach link became active; the clock starts here.
    ///   - thresholdDays: alert when the gap is strictly greater than this.
    public static func status(
        lastCheckIn: DayKey?,
        lastSeen: DayKey?,
        linkedSince: DayKey,
        today: DayKey,
        thresholdDays: Int,
        calendar: Calendar
    ) -> LapseStatus {
        let seen = max(lastSeen ?? linkedSince, linkedSince)
        let seenGap = seen.days(until: today, calendar: calendar)
        if seenGap > thresholdDays {
            return .inactive(daysSinceLastSeen: seenGap)
        }
        let checkIn = max(lastCheckIn ?? linkedSince, linkedSince)
        let checkInGap = checkIn.days(until: today, calendar: calendar)
        if checkInGap > thresholdDays {
            return .lapsed(daysSinceLastCheckIn: checkInGap)
        }
        return .onTrack
    }
}
