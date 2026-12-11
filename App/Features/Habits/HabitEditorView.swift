import SwiftUI
import SwiftData
import AnchorCore

enum HabitEditorTarget: Identifiable {
    case new
    case edit(Habit)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let habit): habit.id.uuidString
        }
    }
}

struct HabitEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Query(sort: \PersonalValue.sortOrder) private var values: [PersonalValue]
    @Query private var allHabits: [Habit]

    let target: HabitEditorTarget

    @State private var name = ""
    @State private var value: PersonalValue?
    @State private var preset: Preset = .daily
    @State private var customDays: Set<Int> = Set(2...6)
    @State private var weeklyTarget = 3
    @State private var remind = false
    @State private var reminderTime = Self.defaultReminderTime
    @State private var confirmingDelete = false

    private enum Preset: String, CaseIterable, Identifiable {
        case daily = "Every day", weekdays = "Weekdays", custom = "Pick days", perWeek = "Per week"
        var id: String { rawValue }
    }

    /// 8:00, or under `-reminderSoon` (UI tests) about a minute from now so a reminder can be seen firing.
    private static var defaultReminderTime: Date {
        if ProcessInfo.processInfo.arguments.contains("-reminderSoon") { return .now.addingTimeInterval(70) }
        return Calendar.current.date(from: DateComponents(hour: 8, minute: 0)) ?? .now
    }

    private var editingHabit: Habit? {
        if case .edit(let habit) = target { return habit }
        return nil
    }

    private var recurrence: Recurrence {
        switch preset {
        case .daily: .daily
        case .weekdays: .weekdaysOnly
        case .custom: Recurrence(weekdays: customDays)
        // Flexible habits can land on any day; the weekly target is what counts.
        case .perWeek: .daily
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !recurrence.isEmpty && value != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("e.g. Walk 20 minutes", text: $name)
                            .accessibilityIdentifier("habitName")
                    } header: {
                        Text("Habit")
                    }

                    Section {
                        Picker("Serves", selection: $value) {
                            if value == nil { Text("Choose a value").tag(PersonalValue?.none) }
                            ForEach(values) { value in
                                Label(value.label, systemImage: value.symbol).tag(Optional(value))
                            }
                        }
                    } header: {
                        Text("Why")
                    } footer: {
                        Text(value == nil
                             ? "Pick the value this habit serves to save it."
                             : "Every habit serves one of your values. That's what shows up in your weekly summary.")
                    }

                    Section {
                        Picker("Repeat", selection: $preset) {
                            ForEach(Preset.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("habitFrequency")
                        if preset == .custom {
                            weekdayPicker
                        }
                        if preset == .perWeek {
                            Stepper(value: $weeklyTarget, in: 1...6) {
                                Text(weeklyTarget == 1 ? "Once a week" : "\(weeklyTarget) times a week")
                                    .monospacedDigit()
                            }
                            .accessibilityIdentifier("weeklyTarget")
                        }
                    } header: {
                        Text("How often")
                    } footer: {
                        if preset == .perWeek {
                            Text("Any days you like. Your streak counts weeks you hit the goal.")
                        }
                    }

                    Section {
                        Toggle("Remind me", isOn: $remind)
                            .accessibilityIdentifier("habitRemind")
                        if remind {
                            DatePicker("Time", selection: $reminderTime, displayedComponents: .hourAndMinute)
                        }
                    } footer: {
                        if remind {
                            Text(preset == .perWeek
                                 ? "Only on days you still need, until you hit this week's goal."
                                 : "Only on days it's due and not yet done.")
                        }
                    }

                    if let habit = editingHabit {
                        Section {
                            Button(habit.isArchived ? "Restore habit" : "Archive habit") {
                                habit.isArchived.toggle()
                                habit.needsSync = true
                                try? context.save()
                                ReminderScheduler.shared.reschedule(in: context)
                                dismiss()
                            }
                            .accessibilityIdentifier("archiveHabit")
                            Button("Delete habit", role: .destructive) { confirmingDelete = true }
                        } footer: {
                            Text(habit.isArchived
                                 ? "Restoring puts it back on your week with its history."
                                 : "Archiving hides it from your week but keeps its history. "
                                   + "Restore it any time from Manage on the Week tab.")
                        }
                    }
                }
                .themedRows()
            }
            .themedList()
            .navigationTitle(editingHabit == nil ? "New habit" : "Edit habit")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!canSave)
                }
            }
            .confirmationDialog("Delete this habit and its history?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let habit = editingHabit {
                        SyncTombstone.record(habit, in: context)
                        context.delete(habit)
                        try? context.save()
                        ReminderScheduler.shared.reschedule(in: context)
                    }
                    dismiss()
                }
            }
            .onAppear(perform: load)
        }
    }

    private var weekdayPicker: some View {
        HStack(spacing: 6) {
            ForEach(WeekCalendar.orderedWeekdays(calendar: calendar), id: \.self) { weekday in
                let isOn = customDays.contains(weekday)
                Button {
                    if isOn { customDays.remove(weekday) } else { customDays.insert(weekday) }
                } label: {
                    Text(calendar.veryShortWeekdaySymbols[weekday - 1])
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(isOn ? .white : .primary)
                        .background(Circle().fill(isOn ? Theme.accent : Color.secondary.opacity(0.15)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }

    private func load() {
        guard let habit = editingHabit else {
            value = value ?? values.first
            return
        }
        name = habit.name
        value = habit.value
        if let minutes = habit.reminderMinutes {
            remind = true
            reminderTime = calendar.date(from: DateComponents(hour: minutes / 60, minute: minutes % 60)) ?? reminderTime
        }
        if let target = habit.weeklyTarget {
            preset = .perWeek
            weeklyTarget = target
            return
        }
        switch habit.recurrence {
        case .daily: preset = .daily
        case .weekdaysOnly: preset = .weekdays
        default:
            preset = .custom
            customDays = habit.recurrence.weekdays
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let target = preset == .perWeek ? weeklyTarget : nil
        let time = calendar.dateComponents([.hour, .minute], from: reminderTime)
        let minutes = remind ? (time.hour ?? 8) * 60 + (time.minute ?? 0) : nil
        let habit: Habit
        if let existing = editingHabit {
            habit = existing
            habit.name = trimmed
            habit.value = value
            habit.recurrence = recurrence
            habit.needsSync = true
        } else {
            habit = Habit(
                name: trimmed,
                value: value,
                recurrence: recurrence,
                startDay: .today(calendar: calendar),
                sortOrder: (allHabits.map(\.sortOrder).max() ?? -1) + 1
            )
            context.insert(habit)
        }
        habit.weeklyTarget = target
        habit.reminderMinutes = minutes
        try? context.save()
        ReminderScheduler.shared.reschedule(in: context, askPermission: minutes != nil)
        dismiss()
    }
}
