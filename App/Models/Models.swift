import Foundation
import SwiftData
import AnchorCore

/// A personal value the user's habits serve ("Health", "Learning"). Users keep 3–5.
@Model
final class PersonalValue {
    var id: UUID
    var label: String
    /// SF Symbol name.
    var symbol: String
    /// Index into `ValuePalette`.
    var colorIndex: Int
    var sortOrder: Int
    var createdAt: Date
    /// Unused since sync landed; kept so existing stores open without a migration.
    var needsSync: Bool
    /// `SyncFingerprint` of this record as of the last successful sync; nil if never synced.
    var syncedFingerprint: String?

    /// Why this value matters to you, in your words (≤ 140 characters). Shown with the value.
    var why: String?

    @Relationship(deleteRule: .nullify, inverse: \Habit.value)
    var habits: [Habit] = []

    init(label: String, symbol: String = "star.fill", colorIndex: Int = 0, sortOrder: Int = 0) {
        self.id = UUID()
        self.label = label
        self.symbol = symbol
        self.colorIndex = colorIndex
        self.sortOrder = sortOrder
        self.createdAt = .now
        self.needsSync = true
    }

    var activeHabits: [Habit] {
        habits.filter { !$0.isArchived }.sorted { $0.sortOrder < $1.sortOrder }
    }
}

/// A recurring habit, shown as a row of weekly checkboxes. Never written to the calendar.
@Model
final class Habit {
    var id: UUID
    var name: String
    var value: PersonalValue?
    /// Calendar weekday numbers, 1 = Sunday … 7 = Saturday. Stored flat for SwiftData; use `recurrence`.
    var scheduledWeekdays: [Int]
    /// `DayKey` string of the first day this habit counts.
    var startDayKey: String
    var sortOrder: Int
    var isArchived: Bool
    var createdAt: Date
    /// Unused since sync landed; kept so existing stores open without a migration.
    var needsSync: Bool
    /// `SyncFingerprint` of this record as of the last successful sync; nil if never synced.
    var syncedFingerprint: String?
    /// "N times a week, any days" (1–6); nil = the fixed `scheduledWeekdays`.
    var weeklyTarget: Int?
    /// Daily reminder time in minutes after midnight; nil = no reminder. Stays on this device.
    var reminderMinutes: Int?
    /// Whether a coach who can view progress sees this habit and its check-ins. The server enforces it too.
    var sharedWithCoach: Bool = true

    @Relationship(deleteRule: .cascade, inverse: \CheckIn.habit)
    var checkIns: [CheckIn] = []

    init(name: String, value: PersonalValue?, recurrence: Recurrence = .daily, startDay: DayKey, sortOrder: Int = 0) {
        self.id = UUID()
        self.name = name
        self.value = value
        self.scheduledWeekdays = recurrence.weekdays.sorted()
        self.startDayKey = startDay.string
        self.sortOrder = sortOrder
        self.isArchived = false
        self.createdAt = .now
        self.needsSync = true
    }

    var recurrence: Recurrence {
        get { Recurrence(weekdays: scheduledWeekdays) }
        set { scheduledWeekdays = newValue.weekdays.sorted() }
    }

    var startDay: DayKey {
        DayKey(string: startDayKey) ?? DayKey(createdAt, calendar: .current)
    }

    func checkIn(on day: DayKey) -> CheckIn? {
        let key = day.string
        return checkIns.first { $0.dayKey == key }
    }

    func isCompleted(on day: DayKey) -> Bool {
        checkIn(on: day)?.completed ?? false
    }

    /// One-tap check-off. Toggles rather than deletes, so an "un-check" made offline syncs too.
    func toggle(on day: DayKey, in context: ModelContext) {
        if let existing = checkIn(on: day) {
            existing.completed.toggle()
            existing.updatedAt = .now
            existing.needsSync = true
        } else {
            let checkIn = CheckIn(dayKey: day.string, completed: true)
            context.insert(checkIn)
            checkIn.habit = self
        }
    }

    /// "Every day", "Mon, Wed, Fri", "3 times a week".
    func goalSummary(calendar: Calendar) -> String {
        if let target = weeklyTarget { return target == 1 ? "Once a week" : "\(target) times a week" }
        return recurrence.summary(calendar: calendar)
    }

    /// The reminder time as a date today, or nil if there's no reminder.
    var reminderComponents: DateComponents? {
        reminderMinutes.map { DateComponents(hour: $0 / 60, minute: $0 % 60) }
    }

    var snapshot: HabitSnapshot {
        HabitSnapshot(
            id: id,
            valueID: value?.id,
            recurrence: recurrence,
            startDay: startDay,
            completedDays: Set(checkIns.filter(\.completed).compactMap { DayKey(string: $0.dayKey) }),
            weeklyTarget: weeklyTarget
        )
    }
}

/// One habit on one day. Mirrors the backend `checkins` row: `{habit_id, date, completed}`.
@Model
final class CheckIn {
    var id: UUID
    var habit: Habit?
    var dayKey: String
    var completed: Bool
    var updatedAt: Date
    /// True until the sync engine has pushed this row (only once a coach link exists).
    var needsSync: Bool

    init(dayKey: String, completed: Bool) {
        self.id = UUID()
        self.dayKey = dayKey
        self.completed = completed
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// A one-off task with a due date. Lives on-device and optionally in the user's calendar; never synced.
@Model
final class TaskItem {
    var id: UUID
    var title: String
    var dueDate: Date
    var isDone: Bool
    /// EventKit identifier, if the task was added to the calendar.
    var calendarEventID: String?
    var createdAt: Date

    init(title: String, dueDate: Date) {
        self.id = UUID()
        self.title = title
        self.dueDate = dueDate
        self.isDone = false
        self.createdAt = .now
    }
}

enum CoachLinkStatus: String, Codable, CaseIterable {
    case pending, active, revoked
}

/// The user's side of a coach relationship. Mirrors the backend `coach_links` row.
@Model
final class CoachLink {
    var id: UUID
    var coachName: String
    var coachEmail: String
    var inviteCode: String
    var statusRaw: String
    var canViewProgress: Bool
    var receivesLapseAlerts: Bool
    var lapseThresholdDays: Int
    var createdAt: Date
    var activatedAt: Date?
    var revokedAt: Date?
    /// The server's `coach_links.id`. Nil for a link made in the offline demo.
    var remoteID: UUID?
    /// `SyncFingerprint` of the client-editable fields as of the last sync.
    var syncedFingerprint: String?

    init(coachName: String, coachEmail: String, canViewProgress: Bool, receivesLapseAlerts: Bool, lapseThresholdDays: Int) {
        self.id = UUID()
        self.coachName = coachName
        self.coachEmail = coachEmail
        self.inviteCode = CoachLink.makeCode()
        self.statusRaw = CoachLinkStatus.pending.rawValue
        self.canViewProgress = canViewProgress
        self.receivesLapseAlerts = receivesLapseAlerts
        self.lapseThresholdDays = lapseThresholdDays
        self.createdAt = .now
    }

    var status: CoachLinkStatus {
        get { CoachLinkStatus(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }

    /// Short, unambiguous code (no 0/O/1/I). The real code will come from `/functions/v1/invite-coach`.
    static func makeCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let part = { String((0..<4).map { _ in alphabet.randomElement()! }) }
        return "\(part())-\(part())"
    }
}

/// A value or habit deleted on this device, waiting to be deleted on the server.
@Model
final class SyncTombstone {
    /// "personal_values" or "habits".
    var table: String
    var rowID: UUID
    var deletedAt: Date

    init(table: String, rowID: UUID) {
        self.table = table
        self.rowID = rowID
        self.deletedAt = .now
    }

    /// Call right before `context.delete(_:)` on a synced model.
    static func record(_ value: PersonalValue, in context: ModelContext) {
        if value.syncedFingerprint != nil { context.insert(SyncTombstone(table: "personal_values", rowID: value.id)) }
    }

    static func record(_ habit: Habit, in context: ModelContext) {
        if habit.syncedFingerprint != nil { context.insert(SyncTombstone(table: "habits", rowID: habit.id)) }
    }
}

enum AnchorSchema {
    static var models: [any PersistentModel.Type] {
        [PersonalValue.self, Habit.self, CheckIn.self, TaskItem.self, CoachLink.self, SyncTombstone.self]
    }
}
