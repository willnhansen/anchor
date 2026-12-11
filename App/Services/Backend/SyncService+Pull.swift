import Foundation
import SwiftData
import Supabase
import AnchorCore

/// Pulling the server's rows and merging them into SwiftData (see `SyncMerge`).
/// Every query filters to the signed-in user's own rows: RLS would also return a
/// coach's clients' rows, which must never be imported as the coach's own.
extension SyncService {
    func pullValues(_ client: SupabaseClient, owner: UUID) async throws -> Bool {
        let remote: [ValueRecord] = try await client.from("personal_values")
            .select("id,label,symbol,color_index,sort_order,why,updated_at")
            .eq("user_id", value: owner.uuidString)  // RLS would also return clients' rows to a coach
            .execute().value
        let tombstoned = try tombstonedIDs()
        var pending = false
        applying {
            let local = (try? context.fetch(FetchDescriptor<PersonalValue>())) ?? []
            let remoteByID = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for value in local {
                let row = remoteByID[value.id]
                switch SyncMerge.threeWay(local: value.fingerprint, base: value.syncedFingerprint, remote: row?.fingerprint) {
                case .push: pending = true
                case .takeRemote:
                    if let row { apply(row, to: value) }
                case .deleteLocal: context.delete(value)
                case .none: value.syncedFingerprint = value.fingerprint
                }
            }
            let localIDs = Set(local.map(\.id))
            for row in remote where !localIDs.contains(row.id) && !tombstoned.contains(row.id) {
                let value = PersonalValue(label: row.label)
                value.id = row.id
                apply(row, to: value)
                context.insert(value)
            }
        }
        return pending
    }

    func apply(_ row: ValueRecord, to value: PersonalValue) {
        value.label = row.label
        value.symbol = row.symbol
        value.colorIndex = row.colorIndex
        value.sortOrder = row.sortOrder
        value.why = row.why
        value.syncedFingerprint = row.fingerprint
    }

    func pullHabits(_ client: SupabaseClient, owner: UUID) async throws -> Bool {
        let remote: [HabitRecord] = try await client.from("habits")
            .select("id,value_id,name,scheduled_weekdays,start_day,sort_order,is_archived,weekly_target,shared_with_coach,updated_at")
            .eq("user_id", value: owner.uuidString)
            .execute().value
        let tombstoned = try tombstonedIDs()
        var pending = false
        applying {
            let values = (try? context.fetch(FetchDescriptor<PersonalValue>())) ?? []
            let valueByID = Dictionary(values.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let local = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
            let remoteByID = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for habit in local {
                let row = remoteByID[habit.id]
                switch SyncMerge.threeWay(local: habit.fingerprint, base: habit.syncedFingerprint, remote: row?.fingerprint) {
                case .push: pending = true
                case .takeRemote:
                    if let row { apply(row, to: habit, values: valueByID) }
                case .deleteLocal: context.delete(habit)
                case .none: habit.syncedFingerprint = habit.fingerprint
                }
            }
            let localIDs = Set(local.map(\.id))
            for row in remote where !localIDs.contains(row.id) && !tombstoned.contains(row.id) {
                let habit = Habit(name: row.name, value: nil, startDay: DayKey(string: row.startDay) ?? .today())
                habit.id = row.id
                context.insert(habit)
                apply(row, to: habit, values: valueByID)
            }
        }
        return pending
    }

    func apply(_ row: HabitRecord, to habit: Habit, values: [UUID: PersonalValue]) {
        habit.name = row.name
        habit.value = row.valueID.flatMap { values[$0] }
        habit.scheduledWeekdays = row.scheduledWeekdays.sorted()
        habit.startDayKey = row.startDay
        habit.sortOrder = row.sortOrder
        habit.isArchived = row.isArchived
        habit.weeklyTarget = row.weeklyTarget
        habit.sharedWithCoach = row.sharedWithCoach ?? true
        habit.syncedFingerprint = row.fingerprint
    }

    func pullCheckIns(_ client: SupabaseClient, owner: UUID) async throws -> Bool {
        let cutoff = DayKey.today().adding(days: -pullWindowDays, calendar: .current).string
        let remote: [CheckInRecord] = try await client.from("checkins")
            .select("habit_id,day,completed,updated_at")
            .eq("user_id", value: owner.uuidString)
            .gte("day", value: cutoff)
            .execute().value
        var pending = false
        applying {
            let habits = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
            let habitByID = Dictionary(habits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for row in remote {
                guard let habit = habitByID[row.habitID] else { continue }
                let local = habit.checkIns.first { $0.dayKey == row.day }
                let action = SyncMerge.lastWriteWins(
                    local: local.map { ($0.updatedAt, $0.needsSync) }, remote: row.updatedAt
                )
                switch action {
                case .takeRemote:
                    let checkIn = local ?? {
                        let new = CheckIn(dayKey: row.day, completed: row.completed)
                        context.insert(new)
                        new.habit = habit
                        return new
                    }()
                    checkIn.completed = row.completed
                    checkIn.updatedAt = row.updatedAt
                    checkIn.needsSync = false
                case .push:
                    local?.needsSync = true
                    pending = true
                case .deleteLocal, .none:
                    break
                }
            }
        }
        return pending
    }

    func pullCoachLinks(_ client: SupabaseClient, owner: UUID) async throws -> Bool {
        let remote: [CoachLinkRecord] = try await client.from("coach_links")
            .select("id,coach_name,coach_email,invite_code,status,can_view_progress,receives_lapse_alerts,"
                    + "lapse_threshold_days,created_at,activated_at,revoked_at")
            .eq("client_id", value: owner.uuidString)
            .execute().value
        var pending = false
        applying {
            let local = (try? context.fetch(FetchDescriptor<CoachLink>())) ?? []
            let localByRemoteID = Dictionary(local.compactMap { link in link.remoteID.map { ($0, link) } },
                                             uniquingKeysWith: { first, _ in first })
            for row in remote {
                guard let link = localByRemoteID[row.id] else {
                    let link = CoachLink(coachName: row.coachName, coachEmail: row.coachEmail,
                                         canViewProgress: row.canViewProgress, receivesLapseAlerts: row.receivesLapseAlerts,
                                         lapseThresholdDays: row.lapseThresholdDays)
                    link.remoteID = row.id
                    link.createdAt = row.createdAt
                    apply(row, to: link)
                    context.insert(link)
                    continue
                }
                switch SyncMerge.threeWay(local: link.fingerprint, base: link.syncedFingerprint, remote: row.fingerprint) {
                case .push: pending = true
                case .takeRemote: apply(row, to: link)
                case .deleteLocal, .none:
                    link.activatedAt = row.activatedAt
                    link.revokedAt = row.revokedAt
                    link.syncedFingerprint = link.fingerprint
                }
            }
        }
        return pending
    }

    func apply(_ row: CoachLinkRecord, to link: CoachLink) {
        link.coachName = row.coachName
        link.coachEmail = row.coachEmail
        link.inviteCode = row.inviteCode
        link.statusRaw = row.status
        link.canViewProgress = row.canViewProgress
        link.receivesLapseAlerts = row.receivesLapseAlerts
        link.lapseThresholdDays = row.lapseThresholdDays
        link.activatedAt = row.activatedAt
        link.revokedAt = row.revokedAt
        link.syncedFingerprint = row.fingerprint
    }
}
