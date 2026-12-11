import Foundation
import SwiftData
import AnchorCore

/// Seeds a realistic two-week history so the demo has something to show.
enum SampleData {
    @MainActor
    /// The full demo: values, habits with history, tasks, and an already-active sample coach
    /// (on this device only, never synced). UI tests that walk through inviting a coach pass `-noSampleCoach`.
    static func load(
        into context: ModelContext, calendar: Calendar = .current, today: DayKey? = nil,
        includeCoach: Bool = !ProcessInfo.processInfo.arguments.contains("-noSampleCoach")
    ) {
        let today = today ?? .today(calendar: calendar)

        let health = PersonalValue(label: "Health", symbol: "heart.fill", colorIndex: 0, sortOrder: 0)
        let learning = PersonalValue(label: "Learning", symbol: "book.fill", colorIndex: 1, sortOrder: 1)
        let connection = PersonalValue(label: "Connection", symbol: "person.2.fill", colorIndex: 2, sortOrder: 2)
        let rest = PersonalValue(label: "Rest", symbol: "moon.zzz.fill", colorIndex: 3, sortOrder: 3)
        [health, learning, connection, rest].forEach(context.insert)

        let start = today.adding(days: -21, calendar: calendar)
        let specs: [HabitSpec] = [
            .init(name: "Move for 30 min", value: health, recurrence: .daily, chance: 0.75),
            .init(name: "Lift", value: health, recurrence: Recurrence(weekdays: [2, 4, 6]), chance: 0.8),
            .init(name: "Read 20 pages", value: learning, recurrence: .daily, chance: 0.6),
            .init(name: "Review lecture notes", value: learning, recurrence: .weekdaysOnly, chance: 0.7),
            .init(name: "Call or text a friend", value: connection, recurrence: Recurrence(weekdays: [1, 4]), chance: 0.9),
            .init(name: "Lights out by 11:30", value: rest, recurrence: .daily, chance: 0.55)
        ]

        var generator = SeededGenerator(seed: 42)
        for (index, spec) in specs.enumerated() {
            let habit = Habit(name: spec.name, value: spec.value, recurrence: spec.recurrence, startDay: start, sortOrder: index)
            context.insert(habit)
            var day = start
            while day < today {
                if spec.recurrence.isScheduled(on: day, calendar: calendar), Double.random(in: 0..<1, using: &generator) < spec.chance {
                    let checkIn = CheckIn(dayKey: day.string, completed: true)
                    checkIn.needsSync = false
                    context.insert(checkIn)
                    checkIn.habit = habit
                }
                day = day.adding(days: 1, calendar: calendar)
            }
        }

        let now = Date()
        let tasks: [(String, TimeInterval)] = [
            ("Problem set 6", 2 * 86_400),
            ("Email advisor about thesis", 0.5 * 86_400),
            ("Dentist appointment", 5 * 86_400)
        ]
        for task in tasks {
            context.insert(TaskItem(title: task.0, dueDate: now.addingTimeInterval(task.1)))
        }
        if includeCoach {
            let coach = CoachLink(
                coachName: "Sam Rivera", coachEmail: "sam@example.com",
                canViewProgress: true, receivesLapseAlerts: true, lapseThresholdDays: 2
            )
            coach.status = .active
            coach.createdAt = now.addingTimeInterval(-10 * 86_400)
            coach.activatedAt = now.addingTimeInterval(-9 * 86_400)
            context.insert(coach)
        }
        try? context.save()
    }

    /// A sample habit and the chance it was completed on each scheduled past day.
    private struct HabitSpec {
        let name: String
        let value: PersonalValue
        let recurrence: Recurrence
        let chance: Double
    }

    /// "Reset demo": erase everything on this device and go back to onboarding.
    ///
    /// Deletes object by object (a batch `delete(model:)` left the habits behind), in two steps:
    /// the values first, which sends `RootView` back to onboarding and tears down the tabs, then
    /// everything else once those views are gone, so no screen draws a deleted habit.
    @MainActor
    static func deleteAll(in context: ModelContext) {
        UserDefaults.standard.removeObject(forKey: "skippedValues")
        erase(PersonalValue.self, in: context)
        try? context.save()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            erase(CheckIn.self, in: context)
            erase(Habit.self, in: context)
            erase(TaskItem.self, in: context)
            erase(CoachLink.self, in: context)
            try? context.save()
            ReminderScheduler.shared.reschedule(in: context)
        }
    }

    @MainActor
    private static func erase<Model: PersistentModel>(_: Model.Type, in context: ModelContext) {
        for object in (try? context.fetch(FetchDescriptor<Model>())) ?? [] {
            context.delete(object)
        }
    }
}

/// Deterministic RNG so the sample week looks the same every demo.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
