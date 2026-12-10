import SwiftUI
import SwiftData
import AnchorCore

/// The user's 3–5 values, each with its habits and this week's progress.
struct ValuesView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.modelContext) private var context
    @Environment(\.calendar) private var calendar
    @Query(sort: \PersonalValue.sortOrder) private var values: [PersonalValue]

    @State private var newValue = ""
    @State private var renaming: PersonalValue?
    @State private var renameText = ""
    @State private var confirmingReset = false
    @State private var blockedDelete: String?

    private let maxValues = 5

    var body: some View {
        let week = WeekCalendar.week(containing: .today(calendar: calendar), calendar: calendar)
        NavigationStack {
            List {
                Section {
                    ForEach(values) { value in
                        valueRow(value, week: week)
                    }
                    .onDelete(perform: delete)
                } footer: {
                    Text("Aim for 3–5. To delete a value, first move its habits to another value or delete them.")
                }

                if values.count < maxValues {
                    Section("Add a value") {
                        HStack {
                            TextField("e.g. Creativity", text: $newValue)
                                .onSubmit(add)
                            Button("Add", action: add)
                                .disabled(newValue.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
            }
            .navigationTitle("Your values")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        // Signed in, the server copy would just sync back; sign out to reset.
                        Button("Reset demo", systemImage: "arrow.counterclockwise", role: .destructive) {
                            confirmingReset = true
                        }
                        .disabled(account.isSignedIn)
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
            .alert("Rename value", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $renameText)
                Button("Save") {
                    let trimmed = renameText.trimmingCharacters(in: .whitespaces)
                    if let value = renaming, !trimmed.isEmpty {
                        value.label = trimmed
                        value.needsSync = true
                    }
                    renaming = nil
                }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
            .alert("Can't delete yet", isPresented: Binding(get: { blockedDelete != nil },
                                                           set: { if !$0 { blockedDelete = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(blockedDelete ?? "")
            }
            .confirmationDialog("Erase all data and start over?", isPresented: $confirmingReset, titleVisibility: .visible) {
                Button("Erase everything", role: .destructive) { SampleData.deleteAll(in: context) }
            }
        }
    }

    private func valueRow(_ value: PersonalValue, week: [DayKey]) -> some View {
        let color = ValuePalette.color(value.colorIndex)
        let habits = value.activeHabits
        let completion = ProgressCalculator.overall(habits.map(\.snapshot), in: week, calendar: calendar)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: value.symbol)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color))
                VStack(alignment: .leading, spacing: 2) {
                    Text(value.label).font(.headline)
                    Text(habits.isEmpty ? "No habits yet" : "\(completion.label) check-ins this week")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                ZStack {
                    ProgressRing(fraction: completion.fraction, color: color, lineWidth: 5)
                    Text(completion.percent).font(.caption2.weight(.semibold).monospacedDigit())
                }
                .frame(width: 42, height: 42)
            }
            if !habits.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(habits) { habit in
                        HStack {
                            Text(habit.name)
                            Spacer()
                            Text(habit.recurrence.summary(calendar: calendar)).foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }
                }
                .padding(.leading, 52)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Rename", systemImage: "pencil") {
                renameText = value.label
                renaming = value
            }
        }
    }

    private func add() {
        let label = newValue.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty, values.count < maxValues else { return }
        let next = (values.map(\.sortOrder).max() ?? -1) + 1
        let usedColors = Set(values.map(\.colorIndex))
        let color = (0..<ValuePalette.colors.count).first { !usedColors.contains($0) } ?? next
        context.insert(PersonalValue(label: label, colorIndex: color, sortOrder: next))
        try? context.save()
        newValue = ""
    }

    private func delete(at offsets: IndexSet) {
        // Keep at least one value; with zero the app returns to onboarding.
        guard values.count - offsets.count >= 1 else { return }
        // Every habit serves a value (#21), so a value with habits can't be deleted out from under them.
        if let busy = offsets.map({ values[$0] }).first(where: { !$0.activeHabits.isEmpty }) {
            let count = busy.activeHabits.count
            blockedDelete = "\(busy.label) still has \(count) habit\(count == 1 ? "" : "s"). "
                + "Move \(count == 1 ? "it" : "them") to another value or delete \(count == 1 ? "it" : "them") first."
            return
        }
        for index in offsets {
            SyncTombstone.record(values[index], in: context)
            context.delete(values[index])
        }
        try? context.save()
    }
}

#Preview {
    ValuesView()
        .modelContainer(PreviewStore.container)
        .environment(AccountStore())
}
