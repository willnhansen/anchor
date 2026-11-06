import Foundation
import SwiftData
import AnchorCore

/// Seeds a realistic two-week history so the demo has something to show.
enum SampleData {
    @MainActor
    static func load(into context: ModelContext, calendar: Calendar = .current, today: DayKey? = nil) {
        let today = today ?? .today(calendar: calendar)

        let health = PersonalValue(label: "Health", symbol: "heart.fill", colorIndex: 0, sortOrder: 0)
        let learning = PersonalValue(label: "Learning", symbol: "book.fill", colorIndex: 1, sortOrder: 1)
        let connection = PersonalValue(label: "Connection", symbol: "person.2.fill", colorIndex: 2, sortOrder: 2)
        let rest = PersonalValue(label: "Rest", symbol: "moon.zzz.fill", colorIndex: 3, sortOrder: 3)
        [health, learning, connection, rest].forEach(context.insert)

        let start = today.adding(days: -21, calendar: calendar)
        // (name, value, recurrence, chance of completion on a scheduled past day)
        let specs: [(String, PersonalValue, Recurrence, Double)] = [
            ("Move for 30 min", health, .daily, 0.75),
            ("Lift", health, Recurrence(weekdays: [2, 4, 6]), 0.8),
            ("Read 20 pages", learning, .daily, 0.6),
            ("Review lecture notes", learning, .weekdaysOnly, 0.7),
            ("Call or text a friend", connection, Recurrence(weekdays: [1, 4]), 0.9),
            ("Lights out by 11:30", rest, .daily, 0.55)
        ]

        var generator = SeededGenerator(seed: 42)
        for (index, spec) in specs.enumerated() {
            let habit = Habit(name: spec.0, value: spec.1, recurrence: spec.2, startDay: start, sortOrder: index)
            context.insert(habit)
            var day = start
            while day < today {
                if spec.2.isScheduled(on: day, calendar: calendar), Double.random(in: 0..<1, using: &generator) < spec.3 {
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
        try? context.save()
    }

    @MainActor
    static func deleteAll(in context: ModelContext) {
        try? context.delete(model: CheckIn.self)
        try? context.delete(model: Habit.self)
        try? context.delete(model: PersonalValue.self)
        try? context.delete(model: TaskItem.self)
        try? context.delete(model: CoachLink.self)
        try? context.save()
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
