import SwiftUI
import SwiftData
import AnchorCore

/// One habit's history: a month calendar of check-ins plus streaks and recent completion.
/// Past days can be checked off here too, for the day you forgot to tap.
struct HabitDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    let habit: Habit

    @State private var monthOffset = 0
    @State private var editing = false

    private var today: DayKey { .today(calendar: calendar) }

    var body: some View {
        // The editor can delete the habit; don't touch a deleted model.
        if habit.modelContext == nil || habit.isDeleted {
            Color.clear.onAppear { dismiss() }
        } else {
            content
        }
    }

    private var content: some View {
        let snapshot = habit.snapshot
        let color = ValuePalette.color(for: habit.value)
        return ScrollView {
            VStack(spacing: Theme.spacing) {
                header(color: color)
                StatsCard(habit: habit, snapshot: snapshot, today: today, color: color)
                MonthCard(habit: habit, snapshot: snapshot, today: today, color: color, monthOffset: $monthOffset) { day in
                    habit.toggle(on: day, in: context)
                    try? context.save()
                    ReminderScheduler.shared.reschedule(in: context)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 24)
        }
        .themedScreen()
        .navigationTitle(habit.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Edit") { editing = true }
                .accessibilityIdentifier("editHabit")
        }
        .sheet(isPresented: $editing) { HabitEditorView(target: .edit(habit)) }
    }

    private func header(color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: habit.value?.symbol ?? "circle")
                .font(.title3).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(color))
            VStack(alignment: .leading, spacing: 2) {
                Text(habit.name).brandFont(.title3, weight: 600)
                Text([habit.value?.label, habit.goalSummary(calendar: calendar)].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
                if let why = habit.value?.why, !why.isEmpty {
                    Text(why).font(.caption).italic().foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .card()
    }
}

private struct StatsCard: View {
    @Environment(\.calendar) private var calendar
    let habit: Habit
    let snapshot: HabitSnapshot
    let today: DayKey
    let color: Color

    var body: some View {
        let unit = snapshot.isFlexible ? "weeks" : "days"
        let current = ProgressCalculator.currentStreak(for: snapshot, today: today, calendar: calendar)
        let best = ProgressCalculator.bestStreak(for: snapshot, today: today, calendar: calendar)
        let last30 = (0..<30).map { today.adding(days: -$0, calendar: calendar) }
        let recent = ProgressCalculator.completion(for: snapshot, in: last30, calendar: calendar)
        HStack(spacing: 0) {
            stat("\(current)", "Streak (\(unit))", id: "statStreak")
            Divider().frame(height: 36)
            stat("\(best)", "Best (\(unit))", id: "statBest")
            Divider().frame(height: 36)
            stat(recent.scheduled == 0 ? "–" : recent.percent, "Last 30 days", id: "statRecent")
            Divider().frame(height: 36)
            stat("\(snapshot.completedDays.count)", "Check-ins", id: "statTotal")
        }
        .card()
    }

    private func stat(_ value: String, _ label: String, id: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(color)
                .accessibilityIdentifier(id)
            Text(label).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct MonthCard: View {
    @Environment(\.calendar) private var calendar
    let habit: Habit
    let snapshot: HabitSnapshot
    let today: DayKey
    let color: Color
    @Binding var monthOffset: Int
    let onToggle: (DayKey) -> Void

    var body: some View {
        let cells = WeekCalendar.monthGrid(offset: monthOffset, from: today, calendar: calendar)
        let month = cells.compactMap { $0 }
        let completion = ProgressCalculator.completion(for: snapshot, in: month.filter { $0 <= today }, calendar: calendar)
        VStack(spacing: 12) {
            HStack {
                Text(title(month.first)).font(.headline)
                Spacer()
                if completion.scheduled > 0 {
                    Text("\(completion.label) · \(completion.percent)")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                Button { monthOffset -= 1 } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous month")
                    .disabled((month.first ?? today) <= habit.startDay)
                Button { monthOffset += 1 } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Next month")
                    .disabled(monthOffset >= 0)
            }
            .buttonStyle(.borderless)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(WeekCalendar.orderedWeekdays(calendar: calendar), id: \.self) { weekday in
                    Text(calendar.veryShortWeekdaySymbols[weekday - 1])
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day { cell(day) } else { Color.clear.frame(height: 34) }
                }
            }
        }
        .card()
    }

    private func cell(_ day: DayKey) -> some View {
        let done = snapshot.completedDays.contains(day)
        let active = day >= habit.startDay && day <= today
        let expected = !snapshot.isFlexible && habit.recurrence.isScheduled(on: day, calendar: calendar)
        return Button { onToggle(day) } label: {
            Text("\(day.day)")
                .font(.footnote.weight(day == today ? .bold : .regular).monospacedDigit())
                .foregroundStyle(done ? .white : (active ? .primary : .secondary.opacity(0.5)))
                .frame(maxWidth: .infinity, minHeight: 34)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(done ? color : (active && expected ? color.opacity(0.08) : .clear))
                }
                .overlay {
                    if day == today && !done {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(color, lineWidth: 1.5)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(!active)
        .accessibilityLabel(day.date(in: calendar).formatted(.dateTime.month().day()))
        .accessibilityValue(done ? "Done" : "Not done")
        .accessibilityIdentifier("historyDay-\(day.string)")
    }

    private func title(_ first: DayKey?) -> String {
        guard let first else { return "" }
        return first.date(in: calendar).formatted(.dateTime.month(.wide).year())
    }
}
