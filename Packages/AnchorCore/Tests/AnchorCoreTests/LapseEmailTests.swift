import Testing
@testable import AnchorCore

@Suite("LapseEmailComposer")
struct LapseEmailTests {
    @Test("no email when on track")
    func onTrack() {
        #expect(LapseEmailComposer.compose(status: .onTrack, clientName: "Will", coachName: "Sam Rivera") == nil)
    }

    @Test("lapsed email names the client, the gap, and greets the coach by first name")
    func lapsed() throws {
        let email = try #require(LapseEmailComposer.compose(
            status: .lapsed(daysSinceLastCheckIn: 3), clientName: "Will", coachName: "Sam Rivera"
        ))
        #expect(email.subject == "Will hasn't checked in for 3 days")
        #expect(email.body.hasPrefix("Hi Sam,"))
        #expect(email.body.contains("still opening Anchor"))
    }

    @Test("inactive email suggests the app may have been abandoned")
    func inactive() throws {
        let email = try #require(LapseEmailComposer.compose(
            status: .inactive(daysSinceLastSeen: 6), clientName: "Will", coachName: "Sam"
        ))
        #expect(email.subject == "Will has been inactive for 6 days")
        #expect(email.body.contains("stopped using the app"))
    }

    @Test("falls back to a generic name when the client hasn't set one")
    func blankName() throws {
        let email = try #require(LapseEmailComposer.compose(
            status: .lapsed(daysSinceLastCheckIn: 4), clientName: "  ", coachName: ""
        ))
        #expect(email.subject.hasPrefix("Your client"))
        #expect(email.body.hasPrefix("Hi,"))
    }
}
