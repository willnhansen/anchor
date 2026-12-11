import Foundation

/// What to do with one record when reconciling the device with the server.
public enum SyncAction: Equatable, Sendable {
    /// Send the local version to the server.
    case push
    /// Overwrite (or create) the local record from the server's version.
    case takeRemote
    /// The record was synced before and is gone from the server: delete it here too.
    case deleteLocal
    /// Already in agreement.
    case none
}

/// Pure merge rules for offline-first sync. No networking or storage here.
public enum SyncMerge {
    /// Three-way merge for edited-in-place records (values, habits).
    ///
    /// - Parameters:
    ///   - local: the record's current content on this device, or nil if it doesn't exist here.
    ///   - base: the content as of the last successful sync, or nil if it was never synced.
    ///   - remote: the server's content, or nil if the server has no such row.
    ///
    /// A local edit since the last sync wins (the user made it on this device most recently
    /// as far as this device knows). Otherwise the server's version is taken.
    public static func threeWay<Content: Equatable>(local: Content?, base: Content?, remote: Content?) -> SyncAction {
        switch (local, remote) {
        case (nil, nil):
            return .none
        case (nil, .some):
            // Deleted here and not yet pushed? The caller tracks tombstones; this only sees "missing".
            return .takeRemote
        case let (.some(local), nil):
            // Never synced: upload it. Synced before and now missing remotely: deleted elsewhere.
            return base == nil ? .push : (local == base ? .deleteLocal : .push)
        case let (.some(local), .some(remote)):
            if local == remote { return .none }
            return local != base ? .push : .takeRemote
        }
    }

    /// Last-write-wins for check-ins, keyed by (habit, day).
    ///
    /// - Parameters:
    ///   - local: the device's edit time and whether it's waiting to be pushed, or nil.
    ///   - remote: the server's edit time, or nil.
    ///
    /// The newer edit wins. The server applies the same rule, so pushing an older edit is
    /// harmless, but there's no point sending one.
    public static func lastWriteWins(local: (updatedAt: Date, needsSync: Bool)?, remote: Date?) -> SyncAction {
        switch (local, remote) {
        case (nil, nil):
            return .none
        case (nil, .some):
            return .takeRemote
        case let (.some(local), nil):
            return local.needsSync ? .push : .none
        case let (.some(local), .some(remote)):
            // The server keeps timestamps to the millisecond (as sent in JSON); the device keeps
            // more. Anything closer than that is the same edit, not a newer one.
            let delta = local.updatedAt.timeIntervalSince(remote)
            if delta <= -timestampResolution { return .takeRemote }
            // A newer local row the server doesn't have yet (even if marked clean) self-heals.
            if delta >= timestampResolution { return .push }
            return local.needsSync ? .push : .none
        }
    }

    /// Edits closer together than this are treated as simultaneous.
    public static let timestampResolution: TimeInterval = 0.001

    /// After a push succeeds, a record is clean only if it didn't change while the request
    /// was in flight. Otherwise it stays dirty so the newer edit goes out next time.
    public static func isClean(afterPushOf sentVersion: Date, current: Date) -> Bool {
        current <= sentVersion
    }
}

/// A stable summary of a record's synced fields, for `SyncMerge.threeWay`.
public enum SyncFingerprint {
    /// Joins the parts with a unit separator, so ("a b", "c") and ("a", "b c") differ.
    public static func make(_ parts: any CustomStringConvertible...) -> String {
        parts.map(\.description).joined(separator: "\u{1F}")
    }
}
