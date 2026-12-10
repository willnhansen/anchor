import Foundation
import Testing
@testable import AnchorCore

@Suite("Sync: three-way merge (values, habits)")
struct ThreeWayMergeTests {
    @Test func newLocalRecordIsPushed() {
        #expect(SyncMerge.threeWay(local: "Run", base: nil, remote: nil as String?) == .push)
    }

    @Test func remoteOnlyRecordIsPulled() {
        #expect(SyncMerge.threeWay(local: nil as String?, base: nil, remote: "Run") == .takeRemote)
    }

    @Test func inAgreementDoesNothing() {
        #expect(SyncMerge.threeWay(local: "Run", base: "Run", remote: "Run") == .none)
        // Same content even if base is stale (e.g. the ack was lost): nothing to do.
        #expect(SyncMerge.threeWay(local: "Run", base: "Walk", remote: "Run") == .none)
    }

    @Test func localEditWins() {
        #expect(SyncMerge.threeWay(local: "Run 5k", base: "Run", remote: "Run") == .push)
        // Both sides edited: this device's edit wins.
        #expect(SyncMerge.threeWay(local: "Run 5k", base: "Run", remote: "Jog") == .push)
    }

    @Test func remoteEditIsTakenWhenUnchangedHere() {
        #expect(SyncMerge.threeWay(local: "Run", base: "Run", remote: "Jog") == .takeRemote)
    }

    @Test func deletedElsewhereIsDeletedHere() {
        #expect(SyncMerge.threeWay(local: "Run", base: "Run", remote: nil as String?) == .deleteLocal)
    }

    @Test func editedHereButDeletedElsewhereIsRestored() {
        // Losing an edit silently is worse than resurrecting a row the user can delete again.
        #expect(SyncMerge.threeWay(local: "Run 5k", base: "Run", remote: nil as String?) == .push)
    }
}

@Suite("Sync: last-write-wins (check-ins)")
struct LastWriteWinsTests {
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    var later: Date { base.addingTimeInterval(60) }

    @Test func dirtyLocalOnlyIsPushed() {
        #expect(SyncMerge.lastWriteWins(local: (base, true), remote: nil) == .push)
        #expect(SyncMerge.lastWriteWins(local: (base, false), remote: nil) == .none)
    }

    @Test func remoteOnlyIsPulled() {
        #expect(SyncMerge.lastWriteWins(local: nil, remote: base) == .takeRemote)
    }

    @Test func newerSideWins() {
        #expect(SyncMerge.lastWriteWins(local: (later, true), remote: base) == .push)
        #expect(SyncMerge.lastWriteWins(local: (base, true), remote: later) == .takeRemote, "stale offline edit loses")
        #expect(SyncMerge.lastWriteWins(local: (base, false), remote: later) == .takeRemote)
    }

    @Test func equalTimesOnlyPushIfDirty() {
        #expect(SyncMerge.lastWriteWins(local: (base, false), remote: base) == .none)
        #expect(SyncMerge.lastWriteWins(local: (base, true), remote: base) == .push)
    }

    /// Regression: the server rounds to milliseconds, so a just-pushed row came back looking
    /// "older" than the device's copy and every sync re-pushed everything.
    @Test func subMillisecondDifferencesAreTheSameEdit() {
        let device = Date(timeIntervalSince1970: 1_800_000_000.123_456_7)
        let server = Date(timeIntervalSince1970: 1_800_000_000.123)
        #expect(SyncMerge.lastWriteWins(local: (device, false), remote: server) == .none)
        #expect(SyncMerge.lastWriteWins(local: (server, false), remote: device) == .none)
        #expect(SyncMerge.lastWriteWins(local: (device.addingTimeInterval(0.01), false), remote: server) == .push)
    }

    /// The spec's "offline check-ins sync correctly after simulated network loss":
    /// edits made while offline stay dirty across failed pushes and go out once online,
    /// and an edit made during an in-flight push isn't marked clean by that push's ack.
    @Test func networkLossScenario() {
        var local = (updatedAt: base, needsSync: true)
        var server: Date?

        // Offline: two failed attempts leave the row dirty.
        for _ in 0..<2 {
            #expect(SyncMerge.lastWriteWins(local: local, remote: server) == .push)
            // request fails; nothing changes
        }

        // Back online: push base, but the user un-checks (later) before the ack arrives.
        let sent = local.updatedAt
        server = sent
        local.updatedAt = later
        #expect(!SyncMerge.isClean(afterPushOf: sent, current: local.updatedAt))

        // Next sync sends the newer edit and only then is the row clean.
        #expect(SyncMerge.lastWriteWins(local: local, remote: server) == .push)
        server = local.updatedAt
        #expect(SyncMerge.isClean(afterPushOf: local.updatedAt, current: local.updatedAt))
        local.needsSync = false
        #expect(SyncMerge.lastWriteWins(local: local, remote: server) == .none)
    }
}

@Suite("Sync: fingerprints")
struct FingerprintTests {
    @Test func fieldBoundariesMatter() {
        #expect(SyncFingerprint.make("a b", "c") != SyncFingerprint.make("a", "b c"))
    }

    @Test func sameFieldsSameFingerprint() {
        #expect(SyncFingerprint.make("Run", [2, 4, 6], true, 3) == SyncFingerprint.make("Run", [2, 4, 6], true, 3))
        #expect(SyncFingerprint.make("Run", [2, 4, 6]) != SyncFingerprint.make("Run", [2, 4]))
    }
}
