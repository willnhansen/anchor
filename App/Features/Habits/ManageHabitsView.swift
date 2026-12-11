import SwiftUI
import SwiftData
import AnchorCore

/// Reorder active habits (press and drag), delete by swiping left, and bring back archived ones.
struct ManageHabitsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Query(filter: #Predicate<Habit> { !$0.isArchived }, sort: \Habit.sortOrder) private var active: [Habit]
    @Query(filter: #Predicate<Habit> { $0.isArchived }, sort: \Habit.name) private var archived: [Habit]

    @State private var deleting: Habit?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        ForEach(active) { habit in
                            row(habit)
                                .swipeActions(edge: .trailing) { deleteButton(habit) }
                        }
                        .onMove(perform: move)
                    } header: {
                        Text("On your week")
                    }

                    Section {
                        if archived.isEmpty {
                            Text("Nothing archived. Archive a habit from its editor to pause it without losing its history.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        ForEach(archived) { habit in
                            row(habit)
                                .swipeActions(edge: .trailing) { deleteButton(habit) }
                                .contextMenu {
                                    Button("Restore", systemImage: "arrow.uturn.backward") { restore(habit) }
                                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = habit }
                                }
                        }
                    } header: {
                        Text("Archived")
                    }
                }
                .themedRows()
            }
            .themedList()
            .navigationTitle("Manage habits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Delete this habit and its history?",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let habit = deleting {
                        SyncTombstone.record(habit, in: context)
                        context.delete(habit)
                        try? context.save()
                        ReminderScheduler.shared.reschedule(in: context)
                    }
                    deleting = nil
                }
            }
        }
    }

    private func row(_ habit: Habit) -> some View {
        HStack(spacing: 10) {
            Image(systemName: habit.value?.symbol ?? "circle")
                .foregroundStyle(ValuePalette.color(for: habit.value))
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(habit.name)
                Text(habit.goalSummary(calendar: calendar)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !habit.sharedWithCoach {
                Image(systemName: "eye.slash")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Hidden from coach")
            }
            if habit.isArchived {
                Button("Restore") { restore(habit) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("restore-\(habit.name)")
            }
        }
    }

    /// Swipe left to delete. The swipe only asks; the dialog does the deleting.
    private func deleteButton(_ habit: Habit) -> some View {
        Button("Delete", systemImage: "trash") { deleting = habit }
            .tint(.red)
            .accessibilityIdentifier("deleteHabit-\(habit.name)")
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = active
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, habit) in ordered.enumerated() where habit.sortOrder != index {
            habit.sortOrder = index
            habit.needsSync = true
        }
        try? context.save()
    }

    private func restore(_ habit: Habit) {
        habit.isArchived = false
        habit.sortOrder = (active.map(\.sortOrder).max() ?? -1) + 1
        habit.needsSync = true
        try? context.save()
        ReminderScheduler.shared.reschedule(in: context)
    }
}
