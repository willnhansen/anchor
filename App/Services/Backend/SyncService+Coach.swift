import Foundation
import Supabase

/// Coach links: creating and redeeming invites (Edge Functions), and the coach's client list.
extension SyncService {
    /// Creates the invite on the server (`invite-coach`) and mirrors it locally.
    func invite(coachName: String, coachEmail: String, canViewProgress: Bool,
                receivesLapseAlerts: Bool, lapseThresholdDays: Int) async throws {
        guard let client, userID != nil else { throw BackendError.message("Sign in to invite a coach.") }
        let response: InviteResponse
        do {
            response = try await client.functions.invoke(
                "invite-coach",
                options: FunctionInvokeOptions(body: InviteRequest(
                    coachName: coachName, coachEmail: coachEmail, canViewProgress: canViewProgress,
                    receivesLapseAlerts: receivesLapseAlerts, lapseThresholdDays: lapseThresholdDays
                ))
            )
        } catch {
            throw BackendError.from(error)
        }
        let link = CoachLink(coachName: coachName, coachEmail: coachEmail, canViewProgress: canViewProgress,
                             receivesLapseAlerts: receivesLapseAlerts, lapseThresholdDays: lapseThresholdDays)
        link.remoteID = response.id
        link.inviteCode = response.inviteCode
        link.syncedFingerprint = link.fingerprint
        applying { context.insert(link) }
        schedule(after: .zero)
    }

    /// The coach's side: redeem a code (`accept-invite`). Returns the client's name, if known.
    @discardableResult
    func acceptInvite(code: String) async throws -> String? {
        guard let client, userID != nil else { throw BackendError.message("Sign in to accept an invite.") }
        do {
            let response: AcceptResponse = try await client.functions.invoke(
                "accept-invite", options: FunctionInvokeOptions(body: ["code": code])
            )
            schedule(after: .zero)
            return response.clientName
        } catch {
            throw BackendError.from(error)
        }
    }

    func pullClients(_ client: SupabaseClient, owner: UUID) async throws {
        let links: [ClientLinkRow] = try await client.from("coach_links")
            .select("id,client_id,can_view_progress,activated_at")
            .eq("coach_id", value: owner.uuidString)
            .eq("status", value: "active")
            .execute().value
        var names: [UUID: String] = [:]
        if !links.isEmpty {
            let profiles: [ProfileRow] = try await client.from("profiles")
                .select("id,display_name")
                .in("id", values: links.map(\.clientID.uuidString))
                .execute().value
            for profile in profiles { names[profile.id] = profile.displayName }
        }
        clients = links.map {
            ClientLink(id: $0.id, clientID: $0.clientID, clientName: names[$0.clientID],
                       canViewProgress: $0.canViewProgress, activatedAt: $0.activatedAt)
        }
    }
}
