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
    @State private var confirmingDelete = false

    private enum Preset: String, CaseIterable, Identifiable {
        case daily = "Every day", weekdays = "Weekdays", custom = "Custom"
        var id: String { rawValue }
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
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !recurrence.isEmpty && value != nil
    }

    var body: some View {
        NavigationStack {
            Form {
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

                Section("How often") {
                    Picker("Repeat", selection: $preset) {
                        ForEach(Preset.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if preset == .custom {
                        weekdayPicker
                    }
                }

                if editingHabit != nil {
                    Section {
                        Button("Delete habit", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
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
                        .background(Circle().fill(isOn ? Color.accentColor : Color.secondary.opacity(0.15)))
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
        if let habit = editingHabit {
            habit.name = trimmed
            habit.value = value
            habit.recurrence = recurrence
            habit.needsSync = true
        } else {
            let habit = Habit(
                name: trimmed,
                value: value,
                recurrence: recurrence,
                startDay: .today(calendar: calendar),
                sortOrder: (allHabits.map(\.sortOrder).max() ?? -1) + 1
            )
            context.insert(habit)
        }
        try? context.save()
        dismiss()
    }
}
