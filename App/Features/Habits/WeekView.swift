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
    @State private var detail: Habit?
    @State private var managing = false

    private var today: DayKey { .today(calendar: calendar) }
    private var days: [DayKey] { WeekCalendar.week(offset: weekOffset, from: today, calendar: calendar) }
    /// The week up to today: progress counts only days that have happened.
    private var daysSoFar: [DayKey] { days.filter { $0 <= today } }
    /// Habits that had started by the end of the week being shown.
    private var weekHabits: [Habit] {
        guard let last = days.last else { return habits }
        return habits.filter { $0.startDay <= last }
    }

    var body: some View {
        let weekHabits = self.weekHabits
        let snapshots = weekHabits.map(\.snapshot)
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.spacing) {
                    WeekHeader(days: days, weekOffset: $weekOffset, overall: ProgressCalculator.overall(
                        snapshots, in: daysSoFar, calendar: calendar
                    ))
                    if habits.isEmpty {
                        emptyState
                    } else {
                        if !weekHabits.isEmpty {
                            HabitGrid(days: days, today: today, habits: weekHabits) { habit, day in
                                habit.toggle(on: day, in: context)
                                // Persist now (and let sync see it) rather than waiting for autosave.
                                try? context.save()
                                ReminderScheduler.shared.reschedule(in: context)
                            } onEdit: { habit in
                                editor = .edit(habit)
                            } onOpen: { habit in
                                detail = habit
                            }
                        }
                        ValueSummary(values: values, snapshots: snapshots, days: daysSoFar)
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 24)
            }
            .themedScreen()
            .navigationTitle(weekOffset == 0 ? "This week" : "Week of \(days[0].date(in: calendar).formatted(.dateTime.month().day()))")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Manage") { managing = true }
                        .accessibilityIdentifier("manageHabits")
                }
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
            .sheet(isPresented: $managing) { ManageHabitsView() }
            .navigationDestination(item: $detail) { habit in
                HabitDetailView(habit: habit)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            AnchorMark(color: Theme.sage).frame(width: 40, height: 40).accessibilityHidden(true)
            Text("No habits yet").brandFont(.title3, weight: 600)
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
                ProgressRing(fraction: overall.fraction, lineWidth: 10, track: Theme.sage.opacity(0.22))
                Text(overall.percent).font(.headline.monospacedDigit()).foregroundStyle(Theme.ink)
            }
            .frame(width: 72, height: 72)

            VStack(alignment: .leading, spacing: 4) {
                Text(rangeText).brandFont(.title3, weight: 600).foregroundStyle(Theme.ink)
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
    let onOpen: (Habit) -> Void

    var body: some View {
        VStack(spacing: 0) {
            dayHeader
                .padding(.bottom, 8)
            ForEach(habits) { habit in
                HabitRow(habit: habit, days: days, today: today, onToggle: onToggle, onOpen: { onOpen(habit) })
                    .contextMenu {
                        Button("History", systemImage: "calendar") { onOpen(habit) }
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
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("\(day.day)")
                        .font(.body.weight(isToday ? .bold : .regular).monospacedDigit())
                        .foregroundStyle(isToday ? Color.white : Color.primary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(isToday ? Theme.accent : .clear))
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
    let onOpen: () -> Void

    var body: some View {
        let color = ValuePalette.color(for: habit.value)
        let snapshot = habit.snapshot
        let streak = ProgressCalculator.currentStreak(for: snapshot, today: today, calendar: calendar)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button(action: onOpen) {
                    HStack(spacing: 8) {
                        Image(systemName: habit.value?.symbol ?? "circle")
                            .font(.subheadline)
                            .foregroundStyle(color)
                        Text(habit.name).brandFont(.body, weight: 600)
                            .foregroundStyle(.primary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Show history")
                .accessibilityIdentifier("habitTitle-\(habit.name)")
                Spacer()
                if let target = habit.weeklyTarget, let first = days.first {
                    let done = ProgressCalculator.doneInWeek(snapshot, weekStart: first, calendar: calendar)
                    Text("\(min(done, target))/\(target) this week")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(done >= target ? color : .secondary)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(color.opacity(done >= target ? 0.15 : 0.08)))
                        .accessibilityIdentifier("weeklyProgress-\(habit.name)")
                }
                if streak >= 2 {
                    Label(habit.weeklyTarget == nil ? "\(streak)" : "\(streak)w", systemImage: "flame.fill")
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
        if habit.weeklyTarget != nil {
            // Any day counts toward the weekly goal, so nothing is "missed" on its own.
            if day > today || day < habit.startDay { return day > today ? .future : .off }
            return habit.isCompleted(on: day) ? .done : (day == today ? .open : .missed)
        }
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
                    Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                case .open:
                    Circle().strokeBorder(color, lineWidth: 2.5)
                case .missed:
                    Circle().strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1.5)
                case .future:
                    Circle().strokeBorder(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                case .off:
                    Circle().fill(Color.secondary.opacity(0.25)).frame(width: 6, height: 6)
                }
            }
            .frame(width: 40, height: 40)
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
            Text("By value").brandFont(.title3, weight: 600).foregroundStyle(Theme.ink)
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
