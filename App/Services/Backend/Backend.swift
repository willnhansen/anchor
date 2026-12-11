import Foundation
import Supabase
import AnchorCore

/// The Supabase connection, or nil when the app runs offline-only.
///
/// Offline when: no URL/key in the build (Config/Secrets.xcconfig absent), or launched with
/// `-demo` / `-uitesting` (in-memory sample data must never reach a real account), unless
/// `-backend` is also passed (end-to-end UI tests).
enum Backend {
    static let client: SupabaseClient? = {
        let args = ProcessInfo.processInfo.arguments
        let demo = args.contains("-demo") || args.contains("-uitesting")
        if demo && !args.contains("-backend") { return nil }
        let info = Bundle.main.infoDictionary ?? [:]
        guard let urlString = info["SUPABASE_URL"] as? String, !urlString.isEmpty,
              let url = URL(string: urlString),
              let key = info["SUPABASE_ANON_KEY"] as? String, !key.isEmpty
        else { return nil }
        // Fail fast on a dead or hung server so the UI says "offline" and sync retries,
        // instead of sitting on URLSession's 60 s default.
        let session = URLSessionConfiguration.default
        session.timeoutIntervalForRequest = 15
        return SupabaseClient(
            supabaseURL: url,
            supabaseKey: key,
            options: SupabaseClientOptions(
                auth: .init(emitLocalSessionAsInitialSession: true),
                global: .init(session: URLSession(configuration: session))
            )
        )
    }()

    static var isConfigured: Bool { client != nil }
}

/// A user-facing message from a failed backend call.
enum BackendError: LocalizedError {
    case notConfigured
    case message(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "This build isn't connected to a server."
        case .message(let text): text
        }
    }

    /// Unwraps an Edge Function's `{ "error": "…" }` body, or describes the failure plainly.
    static func from(_ error: Error) -> BackendError {
        if let error = error as? BackendError { return error }
        if case let FunctionsError.httpError(_, data) = error,
           let body = try? JSONDecoder().decode([String: String].self, from: data),
           let text = body["error"] {
            return .message(text.prefix(1).uppercased() + text.dropFirst())
        }
        if let auth = error as? AuthError, let text = authMessage(auth) {
            return .message(text)
        }
        if (error as? URLError) != nil {
            return .message("Can't reach the server. Check your connection and try again.")
        }
        return .message(error.localizedDescription)
    }
}

/// Plain-English versions of the Supabase Auth errors people actually hit.
private func authMessage(_ error: AuthError) -> String? {
    if case .weakPassword = error { return "Pick a longer password: at least 8 characters." }
    switch error.errorCode {
    case .invalidCredentials: return "That email and password don't match. Check them, or reset your password."
    case .userAlreadyExists, .emailExists: return "There's already an account with that email. Sign in instead."
    case .weakPassword: return "Pick a longer password: at least 8 characters."
    case .emailNotConfirmed: return "Confirm your email first: open the link we sent you, then sign in."
    case .otpExpired: return "That code is wrong or has expired. Check it, or ask for a new one."
    case .samePassword: return "That's your current password. Choose a different one."
    case .overEmailSendRateLimit, .overRequestRateLimit: return "Too many attempts. Wait a minute and try again."
    case .signupDisabled: return "New accounts are turned off on this server."
    default: return nil
    }
}

// MARK: - Rows (snake_case, matching supabase/migrations)

struct ValueRecord: Codable, Equatable {
    var id: UUID
    var label: String
    var symbol: String
    var colorIndex: Int
    var sortOrder: Int
    var why: String?
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, label, symbol, why
        case colorIndex = "color_index"
        case sortOrder = "sort_order"
        case updatedAt = "updated_at"
    }

    init(_ value: PersonalValue, updatedAt: Date = .now) {
        id = value.id
        label = value.label
        symbol = value.symbol
        colorIndex = value.colorIndex
        sortOrder = value.sortOrder
        why = value.why
        self.updatedAt = updatedAt
    }

    /// Always encode why, so clearing it sends an explicit null.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(label, forKey: .label)
        try container.encode(symbol, forKey: .symbol)
        try container.encode(colorIndex, forKey: .colorIndex)
        try container.encode(sortOrder, forKey: .sortOrder)
        try container.encode(why, forKey: .why)
        try container.encode(updatedAt, forKey: .updatedAt)
    }

    var fingerprint: String { SyncFingerprint.make(label, symbol, colorIndex, sortOrder, why ?? "-") }
}

struct HabitRecord: Codable, Equatable {
    var id: UUID
    var valueID: UUID?
    var name: String
    var scheduledWeekdays: [Int]
    var startDay: String
    var sortOrder: Int
    var isArchived: Bool
    var weeklyTarget: Int?
    /// Nil from older servers or partial selects; treated as shared.
    var sharedWithCoach: Bool?
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name
        case weeklyTarget = "weekly_target"
        case sharedWithCoach = "shared_with_coach"
        case valueID = "value_id"
        case scheduledWeekdays = "scheduled_weekdays"
        case startDay = "start_day"
        case sortOrder = "sort_order"
        case isArchived = "is_archived"
        case updatedAt = "updated_at"
    }

    init(_ habit: Habit, updatedAt: Date = .now) {
        id = habit.id
        valueID = habit.value?.id
        name = habit.name
        scheduledWeekdays = habit.scheduledWeekdays.sorted()
        startDay = habit.startDayKey
        sortOrder = habit.sortOrder
        isArchived = habit.isArchived
        weeklyTarget = habit.weeklyTarget
        sharedWithCoach = habit.sharedWithCoach
        self.updatedAt = updatedAt
    }

    /// Always encode value_id, so un-linking a value sends an explicit null.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(valueID, forKey: .valueID)
        try container.encode(name, forKey: .name)
        try container.encode(scheduledWeekdays, forKey: .scheduledWeekdays)
        try container.encode(startDay, forKey: .startDay)
        try container.encode(sortOrder, forKey: .sortOrder)
        try container.encode(isArchived, forKey: .isArchived)
        try container.encode(weeklyTarget, forKey: .weeklyTarget)
        try container.encode(sharedWithCoach ?? true, forKey: .sharedWithCoach)
        try container.encode(updatedAt, forKey: .updatedAt)
    }

    /// Hidden habits add a marker; shared ones keep the fingerprint they had before visibility existed.
    var fingerprint: String {
        let base = SyncFingerprint.make(name, valueID?.uuidString ?? "-", scheduledWeekdays.sorted(), startDay, sortOrder,
                                        isArchived, weeklyTarget.map(String.init) ?? "-")
        return sharedWithCoach == false ? SyncFingerprint.make(base, "hidden") : base
    }
}

/// Check-ins are keyed by (habit_id, day) on the server; the local id isn't sent.
struct CheckInRecord: Codable, Equatable {
    var habitID: UUID
    var day: String
    var completed: Bool
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case day, completed
        case habitID = "habit_id"
        case updatedAt = "updated_at"
    }
}

struct CoachLinkRecord: Codable, Equatable {
    var id: UUID
    var coachName: String
    var coachEmail: String
    var inviteCode: String
    var status: String
    var canViewProgress: Bool
    var receivesLapseAlerts: Bool
    var lapseThresholdDays: Int
    var createdAt: Date
    var activatedAt: Date?
    var revokedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, status
        case coachName = "coach_name"
        case coachEmail = "coach_email"
        case inviteCode = "invite_code"
        case canViewProgress = "can_view_progress"
        case receivesLapseAlerts = "receives_lapse_alerts"
        case lapseThresholdDays = "lapse_threshold_days"
        case createdAt = "created_at"
        case activatedAt = "activated_at"
        case revokedAt = "revoked_at"
    }

    var fingerprint: String {
        SyncFingerprint.make(coachName, canViewProgress, receivesLapseAlerts, lapseThresholdDays, status)
    }
}

extension CoachLink {
    /// The fields this device may change (see the coach_links guard trigger).
    var fingerprint: String {
        SyncFingerprint.make(coachName, canViewProgress, receivesLapseAlerts, lapseThresholdDays, statusRaw)
    }
}

extension PersonalValue {
    var fingerprint: String { ValueRecord(self).fingerprint }
}

extension Habit {
    var fingerprint: String { HabitRecord(self).fingerprint }
}

// MARK: - Edge Function and coach_links payloads

struct InviteRequest: Encodable {
    let coachName: String
    let coachEmail: String
    let canViewProgress: Bool
    let receivesLapseAlerts: Bool
    let lapseThresholdDays: Int

    enum CodingKeys: String, CodingKey {
        case coachName = "coach_name"
        case coachEmail = "coach_email"
        case canViewProgress = "can_view_progress"
        case receivesLapseAlerts = "receives_lapse_alerts"
        case lapseThresholdDays = "lapse_threshold_days"
    }
}

struct InviteResponse: Decodable {
    let id: UUID
    let inviteCode: String

    enum CodingKeys: String, CodingKey {
        case id
        case inviteCode = "invite_code"
    }
}

struct AcceptResponse: Decodable {
    let id: UUID
    let clientName: String?

    enum CodingKeys: String, CodingKey {
        case id
        case clientName = "client_name"
    }
}

/// Only the fields the coach_links guard trigger lets a client change.
struct LinkPatch: Encodable {
    let coachName: String
    let canViewProgress: Bool
    let receivesLapseAlerts: Bool
    let lapseThresholdDays: Int
    /// Sent only when revoking; nil is omitted, not sent as null.
    let status: String?

    enum CodingKeys: String, CodingKey {
        case status
        case coachName = "coach_name"
        case canViewProgress = "can_view_progress"
        case receivesLapseAlerts = "receives_lapse_alerts"
        case lapseThresholdDays = "lapse_threshold_days"
    }
}

/// One row of `coached_clients()`: a coach's view of an active link. The last-seen and
/// last-check-in fields are null unless the client shares progress or has alerts on.
struct ClientLink: Decodable, Identifiable, Equatable {
    let id: UUID
    let clientID: UUID
    let clientName: String?
    let timeZone: String
    let canViewProgress: Bool
    let receivesLapseAlerts: Bool
    let lapseThresholdDays: Int
    let activatedAt: Date?
    let lastSeenAt: Date?
    let lastCheckIn: String?

    enum CodingKeys: String, CodingKey {
        case id = "link_id"
        case clientID = "client_id"
        case clientName = "display_name"
        case timeZone = "time_zone"
        case canViewProgress = "can_view_progress"
        case receivesLapseAlerts = "receives_lapse_alerts"
        case lapseThresholdDays = "lapse_threshold_days"
        case activatedAt = "activated_at"
        case lastSeenAt = "last_seen_at"
        case lastCheckIn = "last_check_in"
    }

    var displayName: String { clientName ?? "Unnamed client" }
}
