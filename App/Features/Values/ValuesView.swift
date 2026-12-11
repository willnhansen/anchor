import SwiftUI
import SwiftData
import AnchorCore

/// The user's 3–5 values, each with its habits and this week's progress.
struct ValuesView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.modelContext) private var context
    @Environment(\.calendar) private var calendar
    @Query(sort: \PersonalValue.sortOrder) private var values: [PersonalValue]

    @State private var editing: ValueEditorTarget?
    @State private var confirmingReset = false
    @State private var blockedDelete: String?

    private let maxValues = 5

    var body: some View {
        let today = DayKey.today(calendar: calendar)
        // Progress so far this week, not counting days still to come.
        let week = WeekCalendar.week(containing: today, calendar: calendar).filter { $0 <= today }
        NavigationStack {
            List {
                Group {
                    Section {
                        ForEach(values) { value in
                            valueRow(value, week: week)
                        }
                        .onDelete(perform: delete)
                    }
                }
                .themedRows()
            }
            .themedList()
            .navigationTitle("Your values")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: add) {
                        Label("Add value", systemImage: "plus")
                    }
                    .disabled(values.count >= maxValues)
                    .accessibilityIdentifier("addValue")
                }
                ToolbarItem(placement: .topBarLeading) {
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
            .sheet(item: $editing) { target in
                ValueEditorView(target: target)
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
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(color))
                VStack(alignment: .leading, spacing: 2) {
                    Text(value.label).brandFont(.title3, weight: 600)
                    if habits.isEmpty {
                        Text("No habits yet").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                ZStack {
                    ProgressRing(fraction: completion.fraction, color: color, lineWidth: 6)
                    Text(completion.percent).font(.caption.weight(.semibold).monospacedDigit())
                }
                .frame(width: 50, height: 50)
            }
            if let why = value.why?.trimmingCharacters(in: .whitespacesAndNewlines), !why.isEmpty {
                whyQuote(why, color: color)
            }
            if !habits.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(habits) { habit in
                        HStack {
                            Text(habit.name)
                            Spacer()
                            Text(habit.goalSummary(calendar: calendar)).foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { editing = .edit(value) }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Edit value")
        .accessibilityIdentifier("valueRow-\(value.label)")
        .contextMenu {
            Button("Edit", systemImage: "pencil") { editing = .edit(value) }
        }
    }

    /// The reason, set like a pull quote: the value's colour as a rule, in the display face.
    private func whyQuote(_ why: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Capsule().fill(color).frame(width: 3)
            Text(why)
                .brandFont(.body, weight: 420)
                .foregroundStyle(Theme.ink.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Opens the editor for a new value, starting on the first colour not already taken.
    private func add() {
        guard values.count < maxValues else { return }
        let next = (values.map(\.sortOrder).max() ?? -1) + 1
        let usedColors = Set(values.map(\.colorIndex))
        let color = (0..<ValuePalette.colors.count).first { !usedColors.contains($0) } ?? next
        editing = .new(colorIndex: color, sortOrder: next)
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
