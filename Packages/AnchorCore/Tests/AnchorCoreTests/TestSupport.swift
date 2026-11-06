import Foundation
@testable import AnchorCore

func makeCalendar(_ zone: String = "America/New_York", firstWeekday: Int = 1) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.locale = Locale(identifier: "en_US_POSIX")
    calendar.firstWeekday = firstWeekday
    return calendar
}

func day(_ string: String) -> DayKey {
    guard let key = DayKey(string: string) else { fatalError("bad test day \(string)") }
    return key
}
