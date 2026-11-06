import Foundation

/// The alert a coach receives when `LapseCheck` flags a client. The offline demo previews it;
/// the backend's daily job will send the same wording.
public struct LapseEmail: Equatable, Sendable {
    public let subject: String
    public let body: String
}

public enum LapseEmailComposer {
    /// Returns nil when no email should go out.
    public static func compose(status: LapseStatus, clientName: String, coachName: String) -> LapseEmail? {
        let client = clientName.trimmingCharacters(in: .whitespaces).isEmpty ? "Your client" : clientName
        let coach = coachName.split(separator: " ").first.map(String.init) ?? coachName
        let greeting = coach.isEmpty ? "Hi," : "Hi \(coach),"
        switch status {
        case .onTrack:
            return nil
        case .lapsed(let days):
            return LapseEmail(
                subject: "\(client) hasn't checked in for \(days) days",
                body: """
                \(greeting)

                \(client) is still opening Anchor but hasn't checked off a habit in \(days) days. \
                A quick message from you could help them get back on track.

                You're getting this because \(client) asked you to keep them accountable. \
                They can turn these alerts off at any time.
                """
            )
        case .inactive(let days):
            return LapseEmail(
                subject: "\(client) has been inactive for \(days) days",
                body: """
                \(greeting)

                Anchor hasn't heard from \(client) in \(days) days. They may have stopped using the app. \
                It might be a good moment to reach out.

                You're getting this because \(client) asked you to keep them accountable. \
                They can turn these alerts off at any time.
                """
            )
        }
    }
}
