import Foundation
import Network
import Observation
import SwiftData
import Supabase
import AnchorCore

/// Offline-first sync between SwiftData and Supabase (#16), plus the coach-link calls (#18).
///
/// SwiftData stays the source of truth for the UI. Every local save schedules a sync; a sync
/// pushes local changes, then pulls the server's rows and merges them with `SyncMerge`.
/// Failures leave records dirty and retry later, so nothing made offline is lost.
/// Tasks are never synced.
@MainActor
@Observable
final class SyncService {
    enum Status: Equatable {
        case idle
        case syncing
        case synced(Date)
        case failed(String)
    }

    private(set) var status: Status = .idle
    /// Links where the signed-in user is the coach.
    var clients: [ClientLink] = []

    @ObservationIgnored let client = Backend.client
    @ObservationIgnored let context: ModelContext
    @ObservationIgnored private(set) var userID: UUID?
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var rerun = false
    @ObservationIgnored private var applyingRemote = false
    @ObservationIgnored private var saveObserver: NSObjectProtocol?
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    /// When `last_seen_at` was last sent; in memory, so every launch reports once.
    @ObservationIgnored var lastSeenSent: Date?

    /// How far back check-ins are pulled. Older history stays wherever it already is.
    let pullWindowDays = 120

    init(container: ModelContainer) {
        context = container.mainContext
        guard client != nil else { return }
        saveObserver = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: context, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.applyingRemote else { return }
                self.schedule()
            }
        }
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in self?.schedule(after: .milliseconds(500)) }
        }
        monitor.start(queue: DispatchQueue(label: "anchor.sync.network"))
        // Backstop for edits that don't go through an explicit save (SwiftData autosave
        // doesn't reliably post didSave): sync whenever something is dirty.
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard let self, self.userID != nil, !self.running, self.scheduled == nil,
                      self.hasLocalChanges() else { continue }
                await self.syncNow()
            }
        }
    }

    /// Cheap check for anything waiting to be pushed.
    private func hasLocalChanges() -> Bool {
        let tombstones = (try? context.fetchCount(FetchDescriptor<SyncTombstone>())) ?? 0
        if tombstones > 0 { return true }
        if ((try? context.fetch(FetchDescriptor<CheckIn>())) ?? []).contains(where: \.needsSync) { return true }
        if ((try? context.fetch(FetchDescriptor<PersonalValue>())) ?? []).contains(where: { $0.fingerprint != $0.syncedFingerprint }) {
            return true
        }
        if ((try? context.fetch(FetchDescriptor<Habit>())) ?? []).contains(where: { $0.fingerprint != $0.syncedFingerprint }) {
            return true
        }
        return ((try? context.fetch(FetchDescriptor<CoachLink>())) ?? [])
            .contains { $0.remoteID != nil && $0.fingerprint != $0.syncedFingerprint }
    }

    // MARK: - Triggers

    func accountChanged(to id: UUID?) {
        guard id != userID else { return }
        userID = id
        clients = []
        lastSeenSent = nil
        guard let id else {
            status = .idle
            return
        }
        adopt(account: id)
        schedule(after: .zero)
    }

    /// Debounced, so a burst of check-offs becomes one request.
    func schedule(after delay: Duration = .seconds(1.5)) {
        guard client != nil, userID != nil else { return }
        scheduled?.cancel()
        scheduled = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.scheduled = nil
            await self?.syncNow()
        }
    }

    func syncNow() async {
        guard let client, let owner = userID else { return }
        if running {
            rerun = true
            return
        }
        running = true
        status = .syncing
        defer { running = false }
        do {
            let morePending = try await run(client, owner: owner)
            status = .synced(.now)
            ReminderScheduler.shared.reschedule(in: context)
            if morePending || rerun {
                rerun = false
                schedule(after: .seconds(1))
            }
        } catch is CancellationError {
            status = .idle
        } catch {
            status = .failed(BackendError.from(error).localizedDescription)
            schedule(after: .seconds(30))
        }
    }

    // MARK: - The sync pass

    /// One push-then-pull pass. Returns true if something still needs pushing.
    private func run(_ client: SupabaseClient, owner: UUID) async throws -> Bool {
        try await pushTombstones(client)
        try await pushValues(client)
        try await pushHabits(client)
        try await pushCheckIns(client)
        try await pushCoachLinks(client)
        try await sendLastSeenIfDue(client)

        var pending = false
        pending = try await pullValues(client, owner: owner) || pending
        pending = try await pullHabits(client, owner: owner) || pending
        pending = try await pullCheckIns(client, owner: owner) || pending
        pending = try await pullCoachLinks(client, owner: owner) || pending
        try await pullClients(client, owner: owner)
        return pending
    }

    private func pushTombstones(_ client: SupabaseClient) async throws {
        let tombstones = try context.fetch(FetchDescriptor<SyncTombstone>())
        for (table, group) in Dictionary(grouping: tombstones, by: \.table) {
            try await client.from(table).delete().in("id", values: group.map(\.rowID.uuidString)).execute()
            applying { group.forEach(context.delete) }
        }
    }

    private func pushValues(_ client: SupabaseClient) async throws {
        let dirty = try context.fetch(FetchDescriptor<PersonalValue>()).filter { $0.fingerprint != $0.syncedFingerprint }
        guard !dirty.isEmpty else { return }
        let sent = dirty.map { ($0, $0.fingerprint) }
        try await client.from("personal_values").upsert(dirty.map { ValueRecord($0) }, onConflict: "id").execute()
        applying { for (value, fingerprint) in sent where value.fingerprint == fingerprint { value.syncedFingerprint = fingerprint } }
    }

    private func pushHabits(_ client: SupabaseClient) async throws {
        let dirty = try context.fetch(FetchDescriptor<Habit>()).filter { $0.fingerprint != $0.syncedFingerprint }
        guard !dirty.isEmpty else { return }
        let sent = dirty.map { ($0, $0.fingerprint) }
        try await client.from("habits").upsert(dirty.map { HabitRecord($0) }, onConflict: "id").execute()
        applying { for (habit, fingerprint) in sent where habit.fingerprint == fingerprint { habit.syncedFingerprint = fingerprint } }
    }

    private func pushCheckIns(_ client: SupabaseClient) async throws {
        let dirty = try context.fetch(FetchDescriptor<CheckIn>(predicate: #Predicate { $0.needsSync }))
            .filter { $0.habit != nil }
        guard !dirty.isEmpty else { return }
        let sent = dirty.map { ($0, $0.updatedAt) }
        let rows = dirty.compactMap { checkIn in
            checkIn.habit.map {
                CheckInRecord(habitID: $0.id, day: checkIn.dayKey, completed: checkIn.completed, updatedAt: checkIn.updatedAt)
            }
        }
        try await client.from("checkins").upsert(rows, onConflict: "habit_id,day").execute()
        applying {
            for (checkIn, version) in sent where SyncMerge.isClean(afterPushOf: version, current: checkIn.updatedAt) {
                checkIn.needsSync = false
            }
        }
    }

    private func pushCoachLinks(_ client: SupabaseClient) async throws {
        let dirty = try context.fetch(FetchDescriptor<CoachLink>())
            .filter { $0.remoteID != nil && $0.fingerprint != $0.syncedFingerprint }
        for link in dirty {
            guard let id = link.remoteID else { continue }
            let fingerprint = link.fingerprint
            let patch = LinkPatch(
                coachName: link.coachName, canViewProgress: link.canViewProgress,
                receivesLapseAlerts: link.receivesLapseAlerts, lapseThresholdDays: link.lapseThresholdDays,
                // Revoking is the only status change a client can make; everything else comes from the server.
                status: link.status == .revoked ? "revoked" : nil
            )
            try await client.from("coach_links").update(patch).eq("id", value: id.uuidString).execute()
            applying { if link.fingerprint == fingerprint { link.syncedFingerprint = fingerprint } }
        }
    }

    // MARK: - Helpers

    func tombstonedIDs() throws -> Set<UUID> {
        Set(try context.fetch(FetchDescriptor<SyncTombstone>()).map(\.rowID))
    }

    /// Applies remote changes and saves without re-triggering a sync.
    func applying(_ changes: () -> Void) {
        applyingRemote = true
        defer { applyingRemote = false }
        changes()
        try? context.save()
    }

    /// First sync for an account on this device: if the device last synced with a different
    /// account (or none), treat all local data as new so it uploads to this one, and drop
    /// coach links that belonged to the other account.
    private func adopt(account id: UUID) {
        let key = "syncAccountID"
        guard UserDefaults.standard.string(forKey: key) != id.uuidString else { return }
        applying {
            for value in (try? context.fetch(FetchDescriptor<PersonalValue>())) ?? [] { value.syncedFingerprint = nil }
            for habit in (try? context.fetch(FetchDescriptor<Habit>())) ?? [] { habit.syncedFingerprint = nil }
            for checkIn in (try? context.fetch(FetchDescriptor<CheckIn>())) ?? [] { checkIn.needsSync = true }
            for link in (try? context.fetch(FetchDescriptor<CoachLink>())) ?? [] where link.remoteID != nil {
                context.delete(link)
            }
            try? context.delete(model: SyncTombstone.self)
        }
        UserDefaults.standard.set(id.uuidString, forKey: key)
    }
}
