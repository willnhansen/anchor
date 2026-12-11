import Foundation
import Supabase
import AnchorCore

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
        clients = try await client.rpc("coached_clients").execute().value
    }

    /// Reports "the app is in use" for the lapse check (#17), at most every 15 minutes.
    /// The server stamps the time itself; the time zone lets it work out the user's "today".
    func sendLastSeenIfDue(_ client: SupabaseClient) async throws {
        if let lastSeenSent, Date.now.timeIntervalSince(lastSeenSent) < 15 * 60 { return }
        try await client.rpc("heartbeat", params: ["tz": TimeZone.current.identifier]).execute()
        lastSeenSent = .now
    }

    /// A client's values, active habits and recent completed check-ins, for the coach's view.
    /// RLS returns nothing unless the link is active and the client shares progress.
    func loadProgress(of link: ClientLink, days: Int = 35) async throws -> ClientProgress {
        guard let client else { throw BackendError.message("Not connected to a server.") }
        let owner = link.clientID.uuidString
        let since = DayKey.today(calendar: link.calendar).adding(days: -days, calendar: link.calendar)
        do {
            async let values: [ValueRecord] = client.from("personal_values")
                .select().eq("user_id", value: owner).order("sort_order").execute().value
            async let habits: [HabitRecord] = client.from("habits")
                .select().eq("user_id", value: owner).eq("is_archived", value: false)
                .order("sort_order").execute().value
            async let checkIns: [CheckInRecord] = client.from("checkins")
                .select("habit_id,day,completed,updated_at")
                .eq("user_id", value: owner).eq("completed", value: true)
                .gte("day", value: since.string).execute().value
            return try await ClientProgress(values: values, habits: habits, checkIns: checkIns)
        } catch {
            throw BackendError.from(error)
        }
    }
}

/// What a coach can see of one client, as plain rows (nothing is stored on the coach's device).
struct ClientProgress {
    var values: [ValueRecord]
    var habits: [HabitRecord]
    var checkIns: [CheckInRecord]

    var snapshots: [HabitSnapshot] {
        let done = Dictionary(grouping: checkIns, by: \.habitID)
            .mapValues { Set($0.compactMap { DayKey(string: $0.day) }) }
        return habits.compactMap { habit in
            guard let start = DayKey(string: habit.startDay) else { return nil }
            return HabitSnapshot(id: habit.id, valueID: habit.valueID,
                                 recurrence: Recurrence(weekdays: habit.scheduledWeekdays),
                                 startDay: start, completedDays: done[habit.id] ?? [],
                                 weeklyTarget: habit.weeklyTarget)
        }
    }
}

extension ClientLink {
    /// The client's own calendar: "today" and "this week" are theirs, not the coach's.
    var calendar: Calendar {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: timeZone) ?? .current
        return calendar
    }

    /// The same rule the lapse email job uses. Nil when the client shares neither progress nor alerts.
    func lapseStatus(now: Date = .now) -> LapseStatus? {
        guard canViewProgress || receivesLapseAlerts else { return nil }
        let calendar = calendar
        return LapseCheck.status(
            lastCheckIn: lastCheckIn.flatMap(DayKey.init(string:)),
            lastSeen: lastSeenAt.map { DayKey($0, calendar: calendar) },
            linkedSince: DayKey(activatedAt ?? now, calendar: calendar),
            today: DayKey.today(calendar: calendar, now: now),
            thresholdDays: lapseThresholdDays,
            calendar: calendar
        )
    }
}
