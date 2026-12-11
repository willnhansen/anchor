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
    @State private var startDate = Date.now
    @State private var shareWithCoach = true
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

                    Section("Value") {
                        valueChooser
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
                        // An earlier start opens past days for check-ins, so a habit can be backfilled.
                        DatePicker("Started", selection: $startDate, in: ...Date.now, displayedComponents: .date)
                            .accessibilityIdentifier("habitStart")
                    } header: {
                        Text("How often")
                    }

                    Section {
                        Toggle("Coach can see this habit", isOn: $shareWithCoach)
                            .accessibilityIdentifier("habitShareWithCoach")
                    }

                    Section {
                        Toggle("Remind me", isOn: $remind)
                            .accessibilityIdentifier("habitRemind")
                        if remind {
                            DatePicker("Time", selection: $reminderTime, displayedComponents: .hourAndMinute)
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
                        }
                    }
                }
                .themedRows()
            }
            .themedList()
            // Controls take the chosen value's colour, so the habit reads as part of that value.
            .tint(value.map { ValuePalette.color($0.colorIndex) } ?? Theme.accent)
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

    /// One chip per value, in the value's own colour and icon.
    private var valueChooser: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
            ForEach(values) { option in
                let color = ValuePalette.color(option.colorIndex)
                let isOn = option.id == value?.id
                Button { value = option } label: {
                    Label(option.label, systemImage: option.symbol)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .padding(.horizontal, 8)
                        .foregroundStyle(isOn ? Color.white : color)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isOn ? color : color.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("valueChoice-\(option.label)")
            }
        }
        .padding(.vertical, 4)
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
                        .background(Circle().fill(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.15))))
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
        startDate = habit.startDay.date(in: calendar)
        shareWithCoach = habit.sharedWithCoach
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
        let start = DayKey(min(startDate, .now), calendar: calendar)
        let habit: Habit
        if let existing = editingHabit {
            habit = existing
            habit.name = trimmed
            habit.value = value
            habit.recurrence = recurrence
            habit.startDayKey = start.string
            habit.needsSync = true
        } else {
            habit = Habit(
                name: trimmed,
                value: value,
                recurrence: recurrence,
                startDay: start,
                sortOrder: (allHabits.map(\.sortOrder).max() ?? -1) + 1
            )
            context.insert(habit)
        }
        habit.weeklyTarget = target
        habit.sharedWithCoach = shareWithCoach
        habit.reminderMinutes = minutes
        try? context.save()
        ReminderScheduler.shared.reschedule(in: context, askPermission: minutes != nil)
        dismiss()
    }
}
