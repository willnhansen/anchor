import Testing
@testable import AnchorCore

@Suite("Calendar titles")
struct CalendarTitleTests {
    @Test("open and done titles round-trip")
    func roundTrip() {
        for done in [false, true] {
            let parsed = CalendarTitle.parse(CalendarTitle.make("Dentist", isDone: done))
            #expect(parsed.title == "Dentist")
            #expect(parsed.isDone == done)
        }
    }

    @Test("hand-edited titles in Calendar", arguments: [
        ("✓Dentist", "Dentist", true),
        ("  ✓   Dentist  ", "Dentist", true),
        ("Dentist ✓", "Dentist ✓", false),
        ("Renamed in Calendar", "Renamed in Calendar", false),
        ("✓", "", true),
        ("", "", false),
    ])
    func handEdited(raw: String, title: String, isDone: Bool) {
        let parsed = CalendarTitle.parse(raw)
        #expect(parsed.title == title)
        #expect(parsed.isDone == isDone)
    }
}
