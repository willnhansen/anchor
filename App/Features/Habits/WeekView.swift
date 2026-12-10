import SwiftUI
import SwiftData
import AnchorCore

/// The home screen: this week's habits as a grid of checkboxes, plus progress by value.
struct WeekView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.calendar) private var calendar

    @Query(filter: #Predicate<Habit> { !$0.isArchived }, sort: \Habit.sortOrder)
    private var habits: [Habit]
    @Query(sort: \PersonalValue.sortOrder) private var values: [PersonalValue]

    @State private var weekOffset = 0
    @State private var editor: HabitEditorTarget?

    private var today: DayKey { .today(calendar: calendar) }
    private var days: [DayKey] { WeekCalendar.week(offset: weekOffset, from: today, calendar: calendar) }

    var body: some View {
        let snapshots = habits.map(\.snapshot)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    WeekHeader(days: days, weekOffset: $weekOffset, overall: ProgressCalculator.overall(
                        snapshots, in: days, calendar: calendar
                    ))
                    if habits.isEmpty {
                        emptyState
                    } else {
                        HabitGrid(days: days, today: today, habits: habits) { habit, day in
                            habit.toggle(on: day, in: context)
                            // Persist now (and let sync see it) rather than waiting for autosave.
                            try? context.save()
                        } onEdit: { habit in
                            editor = .edit(habit)
                        }
                        ValueSummary(values: values, snapshots: snapshots, days: days)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .navigationTitle(weekOffset == 0 ? "This week" : "Week of \(days[0].date(in: calendar).formatted(.dateTime.month().day()))")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editor = .new
                    } label: {
                        Label("Add habit", systemImage: "plus")
                    }
                    .accessibilityIdentifier("addHabit")
                }
            }
            .sheet(item: $editor) { target in
                HabitEditorView(target: target)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.dashed").font(.largeTitle).foregroundStyle(.secondary)
            Text("No habits yet").font(.headline)
            Text("Add one small daily habit for each of your values.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Add a habit") { editor = .new }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .card()
    }
}

// MARK: - Header

private struct WeekHeader: View {
    @Environment(\.calendar) private var calendar
    let days: [DayKey]
    @Binding var weekOffset: Int
    let overall: Completion

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                ProgressRing(fraction: overall.fraction, lineWidth: 9)
                Text(overall.percent).font(.headline.monospacedDigit())
            }
            .frame(width: 64, height: 64)

            VStack(alignment: .leading, spacing: 4) {
                Text(rangeText).font(.headline)
                Text("\(overall.completed) of \(overall.scheduled) check-ins")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 4) {
                Button { weekOffset -= 1 } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous week")
                Button { weekOffset += 1 } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Next week")
                    .disabled(weekOffset >= 0)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
        }
        .card()
    }

    private var rangeText: String {
        guard let first = days.first, let last = days.last else { return "" }
        let start = first.date(in: calendar)
        let end = last.date(in: calendar)
        return "\(start.formatted(.dateTime.month(.abbreviated).day())) – \(end.formatted(.dateTime.month(.abbreviated).day()))"
    }
}

// MARK: - Grid

private struct HabitGrid: View {
    @Environment(\.calendar) private var calendar
    let days: [DayKey]
    let today: DayKey
    let habits: [Habit]
    let onToggle: (Habit, DayKey) -> Void
    let onEdit: (Habit) -> Void

    var body: some View {
        VStack(spacing: 0) {
            dayHeader
                .padding(.bottom, 8)
            ForEach(habits) { habit in
                HabitRow(habit: habit, days: days, today: today, onToggle: onToggle, onEdit: { onEdit(habit) })
                    .contextMenu {
                        Button("Edit", systemImage: "pencil") { onEdit(habit) }
                    }
                if habit.id != habits.last?.id {
                    Divider().padding(.vertical, 6)
                }
            }
        }
        .card()
    }

    private var dayHeader: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let isToday = day == today
                VStack(spacing: 2) {
                    Text(calendar.veryShortWeekdaySymbols[day.weekday(in: calendar) - 1])
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("\(day.day)")
                        .font(.subheadline.weight(isToday ? .bold : .regular).monospacedDigit())
                        .foregroundStyle(isToday ? Color.white : Color.primary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(isToday ? Color.accentColor : .clear))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct HabitRow: View {
    @Environment(\.calendar) private var calendar
    let habit: Habit
    let days: [DayKey]
    let today: DayKey
    let onToggle: (Habit, DayKey) -> Void
    let onEdit: () -> Void

    var body: some View {
        let color = ValuePalette.color(for: habit.value)
        let streak = ProgressCalculator.currentStreak(for: habit.snapshot, today: today, calendar: calendar)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button(action: onEdit) {
                    HStack(spacing: 6) {
                        Image(systemName: habit.value?.symbol ?? "circle")
                            .font(.caption)
                            .foregroundStyle(color)
                        Text(habit.name).font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edit habit")
                Spacer()
                if streak >= 2 {
                    Label("\(streak)", systemImage: "flame.fill")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.orange)
                        .labelStyle(.titleAndIcon)
                }
            }
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    CheckCell(
                        state: cellState(day),
                        color: color,
                        action: { onToggle(habit, day) }
                    )
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(habit.name), \(day.date(in: calendar).formatted(.dateTime.weekday(.wide)))")
                }
            }
        }
    }

    private func cellState(_ day: DayKey) -> CheckCell.State {
        let scheduled = day >= habit.startDay && habit.recurrence.isScheduled(on: day, calendar: calendar)
        if day > today { return scheduled ? .future : .off }
        if !scheduled { return habit.isCompleted(on: day) ? .done : .off }
        return habit.isCompleted(on: day) ? .done : (day == today ? .open : .missed)
    }
}

private struct CheckCell: View {
    enum State { case done, open, missed, future, off }
    let state: State
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                switch state {
                case .done:
                    Circle().fill(color)
                    Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(.white)
                case .open:
                    Circle().strokeBorder(color, lineWidth: 2)
                case .missed:
                    Circle().strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1.5)
                case .future:
                    Circle().strokeBorder(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                case .off:
                    Circle().fill(Color.secondary.opacity(0.25)).frame(width: 6, height: 6)
                }
            }
            .frame(width: 34, height: 34)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(state == .future || state == .off)
        .sensoryFeedback(.impact(weight: .light), trigger: state == .done)
        .accessibilityValue(state == .done ? "Done" : "Not done")
    }
}

// MARK: - Value summary

private struct ValueSummary: View {
    @Environment(\.calendar) private var calendar
    let values: [PersonalValue]
    let snapshots: [HabitSnapshot]
    let days: [DayKey]

    var body: some View {
        let byValue = ProgressCalculator.completionByValue(snapshots, in: days, calendar: calendar)
        VStack(alignment: .leading, spacing: 14) {
            Text("By value").font(.headline)
            ForEach(values) { value in
                let completion = byValue[value.id] ?? Completion()
                let color = ValuePalette.color(value.colorIndex)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(value.label, systemImage: value.symbol)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(color)
                        Spacer()
                        Text(completion.scheduled == 0 ? "No habits" : "\(completion.label) check-ins")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    ProgressBar(fraction: completion.fraction, color: color)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

#Preview {
    WeekView().modelContainer(PreviewStore.container)
}
