import SwiftUI
import AnchorCore

/// The coach's view of one client (#20): lapse status, then (if shared) this week's progress by
/// value and habit, and the last four weeks. Read-only; nothing here can change the client's data.
struct ClientProgressView: View {
    @Environment(SyncService.self) private var sync
    let link: ClientLink
    @State private var progress: ClientProgress?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.spacing) {
                statusCard
                if link.canViewProgress {
                    if let progress {
                        ClientWeekCard(link: link, progress: progress)
                        ClientTrendCard(link: link, progress: progress)
                    } else if let error {
                        Label(error, systemImage: "wifi.exclamationmark")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                    } else {
                        ProgressView().padding()
                    }
                } else {
                    Text(link.receivesLapseAlerts
                         ? "\(firstName) shares lapse alerts with you, not their habits."
                         : "\(firstName) isn't sharing progress or alerts with you right now.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                }
            }
            .padding(.horizontal, Theme.margin)
        }
        .themedScreen()
        .navigationTitle(link.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
    }

    private var firstName: String {
        link.displayName.split(separator: " ").first.map(String.init) ?? link.displayName
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let status = link.lapseStatus() {
                LapseBadge(status: status, firstName: firstName)
                    .brandFont(.title3, weight: 600)
                if let lastSeen = link.lastSeenAt {
                    Text("Last opened Anchor \(lastSeen, format: .relative(presentation: .named))")
                        .accessibilityIdentifier("clientLastSeen")
                }
                Text(lastCheckInText)
                Text("You're alerted after \(link.lapseThresholdDays) quiet day\(link.lapseThresholdDays == 1 ? "" : "s").")
            } else {
                Label("No activity shared", systemImage: "eye.slash").brandFont(.title3, weight: 600)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var lastCheckInText: String {
        guard let day = link.lastCheckIn.flatMap(DayKey.init(string:)) else { return "No check-ins yet." }
        let calendar = link.calendar
        let gap = day.days(until: DayKey.today(calendar: calendar), calendar: calendar)
        return switch gap {
        case ...0: "Last checked something off today."
        case 1: "Last checked something off yesterday."
        default: "Last checked something off \(gap) days ago."
        }
    }

    private func load() async {
        guard link.canViewProgress else { return }
        do {
            progress = try await sync.loadProgress(of: link)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// On track / lapsed / inactive, worded for the coach.
struct LapseBadge: View {
    let status: LapseStatus
    let firstName: String

    var body: some View {
        switch status {
        case .onTrack:
            Label("On track", systemImage: "checkmark.seal.fill")
                .foregroundStyle(.green)
                .accessibilityIdentifier("lapse-onTrack")
        case .lapsed(let days):
            Label("No check-ins for \(days) days", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityIdentifier("lapse-lapsed")
        case .inactive(let days):
            Label("\(firstName) hasn't opened Anchor in \(days) days", systemImage: "exclamationmark.octagon.fill")
                .foregroundStyle(.red)
                .accessibilityIdentifier("lapse-inactive")
        }
    }
}

/// This week, in the client's own calendar: totals per value, then each habit's days.
private struct ClientWeekCard: View {
    let link: ClientLink
    let progress: ClientProgress

    var body: some View {
        let calendar = link.calendar
        let today = DayKey.today(calendar: calendar)
        let week = WeekCalendar.week(containing: today, calendar: calendar)
        let snapshots = progress.snapshots
        let byValue = ProgressCalculator.completionByValue(snapshots, in: week.filter { $0 <= today }, calendar: calendar)

        VStack(alignment: .leading, spacing: 12) {
            Text("This week").brandFont(.title3, weight: 600)
            if snapshots.isEmpty {
                Text("No habits yet.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(progress.values, id: \.id) { value in
                let completion = byValue[value.id] ?? Completion()
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label(value.label, systemImage: value.symbol)
                            .foregroundStyle(ValuePalette.color(value.colorIndex))
                        Spacer()
                        Text(completion.label).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    ProgressBar(fraction: completion.fraction, color: ValuePalette.color(value.colorIndex))
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("clientValue-\(value.label)")
            }

            Divider()
            weekdayHeader(week, calendar: calendar)
            ForEach(snapshots) { habit in
                HabitWeekRow(
                    name: progress.habits.first { $0.id == habit.id }?.name ?? "",
                    habit: habit, week: week, today: today, calendar: calendar,
                    color: ValuePalette.color(progress.values.first { $0.id == habit.valueID }?.colorIndex ?? 0)
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func weekdayHeader(_ week: [DayKey], calendar: Calendar) -> some View {
        HStack(spacing: 6) {
            Spacer()
            ForEach(week, id: \.self) { day in
                Text(calendar.veryShortWeekdaySymbols[day.weekday(in: calendar) - 1])
                    .frame(width: 18)
            }
            Text("Streak").frame(width: 44, alignment: .trailing)
        }
        .font(.caption2).foregroundStyle(.secondary)
    }
}

private struct HabitWeekRow: View {
    let name: String
    let habit: HabitSnapshot
    let week: [DayKey]
    let today: DayKey
    let calendar: Calendar
    let color: Color

    var body: some View {
        let streak = ProgressCalculator.currentStreak(for: habit, today: today, calendar: calendar)
        // One line when the name fits; otherwise the name gets its own line rather than being cut off.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                Text(name).font(.subheadline).fixedSize()
                Spacer(minLength: 8)
                days(streak: streak)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.subheadline)
                HStack(spacing: 6) {
                    Spacer()
                    days(streak: streak)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(doneThisWeek) done this week, streak \(streak)")
        .accessibilityIdentifier("clientHabit-\(name)")
    }

    @ViewBuilder
    private func days(streak: Int) -> some View {
        ForEach(week, id: \.self) { day in
            dayMark(day).frame(width: 18, height: 18)
        }
        Text(habit.isFlexible ? "\(streak)w" : "\(streak)").monospacedDigit().font(.subheadline)
            .frame(width: 44, alignment: .trailing)
            .foregroundStyle(.secondary)
    }

    private var doneThisWeek: Int { week.filter(habit.completedDays.contains).count }

    @ViewBuilder
    private func dayMark(_ day: DayKey) -> some View {
        let scheduled = day >= habit.startDay && habit.recurrence.isScheduled(on: day, calendar: calendar)
        if habit.completedDays.contains(day) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(color)
        } else if !scheduled {
            Circle().fill(.secondary.opacity(0.15)).frame(width: 6, height: 6)
        } else if day > today {
            Circle().strokeBorder(.secondary.opacity(0.3), lineWidth: 1.5)
        } else if habit.isFlexible {
            // "N a week" habits have no fixed days, so an empty day isn't a miss.
            Circle().strokeBorder(day == today ? color : .secondary.opacity(0.3), lineWidth: 1.5)
        } else {
            // Scheduled and missed (or today, not yet done).
            Circle().strokeBorder(day == today ? color : .orange.opacity(0.8), lineWidth: 1.5)
        }
    }
}

/// Overall completion for each of the last four weeks, oldest first.
private struct ClientTrendCard: View {
    let link: ClientLink
    let progress: ClientProgress

    var body: some View {
        let calendar = link.calendar
        let today = DayKey.today(calendar: calendar)
        let snapshots = progress.snapshots

        VStack(alignment: .leading, spacing: 10) {
            Text("Last 4 weeks").brandFont(.title3, weight: 600)
            ForEach((-3...0), id: \.self) { offset in
                let week = WeekCalendar.week(offset: offset, from: today, calendar: calendar)
                    .filter { $0 <= today }
                let completion = ProgressCalculator.overall(snapshots, in: week, calendar: calendar)
                HStack {
                    Text(offset == 0 ? "This week" : weekLabel(week.first, calendar: calendar))
                        .frame(width: 92, alignment: .leading)
                    ProgressBar(fraction: completion.fraction, color: Theme.accent)
                    Text(completion.scheduled == 0 ? "–" : completion.percent)
                        .monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
                .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func weekLabel(_ start: DayKey?, calendar: Calendar) -> String {
        guard let start else { return "" }
        var format = Date.FormatStyle.dateTime.month(.abbreviated).day()
        format.timeZone = calendar.timeZone
        return start.date(in: calendar).formatted(format)
    }
}
