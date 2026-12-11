import SwiftUI
import SwiftData
import AnchorCore

/// Invite, manage, and revoke a coach, and preview exactly what they can see.
///
/// With a backend, "Invite" calls `invite-coach`, the coach accepts with `accept-invite` on their
/// device, and permission changes and revokes sync to `coach_links`. Without one (the offline
/// demo), the link lives only in SwiftData and acceptance is simulated.
struct CoachView: View {
    @Environment(\.modelContext) private var context
    @Environment(AccountStore.self) private var account
    @Environment(SyncService.self) private var sync
    @Query(sort: \CoachLink.createdAt, order: .reverse) private var links: [CoachLink]
    @State private var inviting = false

    /// Server-created links belong to an account, so they're hidden while signed out.
    private var current: CoachLink? {
        links.first { $0.status != .revoked && (account.isSignedIn || $0.remoteID == nil) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if Backend.isConfigured { AccountCard() } else { demoBanner }
                    if let link = current {
                        switch link.status {
                        case .pending: PendingInviteCard(link: link)
                        case .active: ActiveCoachSection(link: link)
                        case .revoked: EmptyView()
                        }
                    } else {
                        noCoach
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
                if account.isSignedIn {
                    CoachingSection().padding(.horizontal).padding(.bottom, 24)
                }
            }
            .themedScreen()
            .refreshable { await sync.syncNow() }
            .navigationTitle("Coach")
            .sheet(isPresented: $inviting) { InviteCoachSheet() }
        }
    }

    private var demoBanner: some View {
        Label("Demo mode: coach sharing runs on this device until the backend is connected.",
              systemImage: "wrench.and.screwdriver")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var noCoach: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.2.wave.2.fill")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
            Text("Add someone in your corner").font(.title3.bold())
            Text("A coach, mentor, or friend can see your weekly progress and is alerted if you go quiet. "
                 + "You choose what they see, and you can revoke access any time.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                inviting = true
            } label: {
                Text("Invite a coach").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(Backend.isConfigured && !account.isSignedIn)
            .accessibilityIdentifier("inviteCoach")
            if Backend.isConfigured && !account.isSignedIn {
                Text("Sign in above to invite a coach.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

// MARK: - Invite

private struct InviteCoachSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(SyncService.self) private var sync
    @State private var sending = false
    @State private var error: String?

    @State private var name = ""
    @State private var email = ""
    @State private var canViewProgress = true
    @State private var lapseAlerts = true
    @State private var threshold = 2
    @AppStorage("userDisplayName") private var userName = ""

    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && email.contains("@") && email.contains(".")
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section("You") {
                        TextField("Your first name", text: $userName)
                    }
                    Section("Your coach") {
                        TextField("Name", text: $name)
                        TextField("Email", text: $email)
                            .textContentType(.emailAddress)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            #endif
                    }
                    Section {
                        Toggle("See weekly progress", isOn: $canViewProgress)
                        Toggle("Alert them if I go quiet", isOn: $lapseAlerts)
                        if lapseAlerts {
                            Stepper("Alert after \(threshold) quiet day\(threshold == 1 ? "" : "s")",
                                    value: $threshold, in: 1...7)
                        }
                    } header: {
                        Text("Permissions")
                    } footer: {
                        Text("Your coach never sees your tasks or calendar. You can change these or revoke access later.")
                    }
                    if let error {
                        Section { Text(error).foregroundStyle(.red).accessibilityIdentifier("inviteError") }
                    }
                }
                .themedRows()
            }
            .themedList()
            .navigationTitle("Invite a coach")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if sending {
                        ProgressView()
                    } else {
                        Button("Create invite", action: create).disabled(!valid)
                    }
                }
            }
        }
    }
}

extension InviteCoachSheet {
    private func create() {
        let coachName = name.trimmingCharacters(in: .whitespaces)
        let coachEmail = email.trimmingCharacters(in: .whitespaces)
        guard Backend.isConfigured else {
            // Offline demo: the invite exists only on this device.
            context.insert(CoachLink(coachName: coachName, coachEmail: coachEmail, canViewProgress: canViewProgress,
                                     receivesLapseAlerts: lapseAlerts, lapseThresholdDays: threshold))
            try? context.save()
            dismiss()
            return
        }
        sending = true
        error = nil
        Task {
            do {
                try await sync.invite(coachName: coachName, coachEmail: coachEmail, canViewProgress: canViewProgress,
                                      receivesLapseAlerts: lapseAlerts, lapseThresholdDays: threshold)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            sending = false
        }
    }
}

private struct PendingInviteCard: View {
    @Environment(\.modelContext) private var context
    let link: CoachLink

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Waiting for \(link.coachName)", systemImage: "hourglass")
                .brandFont(.headline)
            Text("Send this code to \(link.coachEmail). They enter it to accept.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(link.inviteCode)
                .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                .textSelection(.enabled)
                .accessibilityIdentifier("inviteCodeLabel")
            ShareLink(item: "I'm using Anchor to build habits and I'd like you to keep me accountable. "
                      + "Accept with code \(link.inviteCode).") {
                Label("Share invite", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Divider()
            if link.remoteID == nil {
                Button {
                    link.status = .active
                    link.activatedAt = .now
                    try? context.save()
                } label: {
                    Label("Simulate coach accepting", systemImage: "play.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("simulateAccept")
            } else {
                Text("Pull down to check whether they've accepted. Codes expire after 7 days.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Cancel invite", role: .destructive) {
                link.status = .revoked
                link.revokedAt = .now
                try? context.save()
            }
            .frame(maxWidth: .infinity)
        }
        .card()
    }
}

// MARK: - Active coach

private struct ActiveCoachSection: View {
    @Environment(\.modelContext) private var context
    @Bindable var link: CoachLink
    @State private var confirmingRevoke = false

    var body: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Text(initials)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.accent))
                    VStack(alignment: .leading) {
                        Text(link.coachName).brandFont(.headline)
                        Text(link.coachEmail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("Active")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.green.opacity(0.18), in: Capsule())
                        .foregroundStyle(.green)
                }
                Divider()
                Toggle("Can see weekly progress", isOn: $link.canViewProgress)
                Toggle("Gets lapse alerts", isOn: $link.receivesLapseAlerts)
                if link.receivesLapseAlerts {
                    Stepper("After \(link.lapseThresholdDays) quiet day\(link.lapseThresholdDays == 1 ? "" : "s")",
                            value: $link.lapseThresholdDays, in: 1...7)
                }
                Button("Revoke access", role: .destructive) { confirmingRevoke = true }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
            .card()

            CoachPreview(link: link)
        }
        .confirmationDialog("Revoke \(link.coachName)'s access?", isPresented: $confirmingRevoke, titleVisibility: .visible) {
            Button("Revoke", role: .destructive) {
                link.status = .revoked
                link.revokedAt = .now
                try? context.save()
            }
        } message: {
            Text("They'll immediately lose access to your progress and stop getting alerts.")
        }
    }

    private var initials: String {
        link.coachName.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// What the coach sees, computed from local data with the same rules as their dashboard
/// (`coached_clients()` + ClientProgressView).
private struct CoachPreview: View {
    @Environment(\.calendar) private var calendar
    let link: CoachLink
    @Query(filter: #Predicate<Habit> { !$0.isArchived }, sort: \Habit.sortOrder) private var habits: [Habit]
    @Query(sort: \PersonalValue.sortOrder) private var values: [PersonalValue]
    @Query(filter: #Predicate<CheckIn> { $0.completed }) private var checkIns: [CheckIn]
    @AppStorage("userDisplayName") private var userName = ""

    /// Offline demo: pretend the daily lapse job runs a few days from now.
    enum Simulation: String, CaseIterable, Identifiable {
        case now = "Today"
        case stopsCheckingIn = "Stops checking in"
        case goesSilent = "Goes silent"
        var id: String { rawValue }
    }
    @State private var simulation: Simulation = .now
    @State private var previewingEmail: LapseEmail?

    var body: some View {
        let today = DayKey.today(calendar: calendar)
        let week = WeekCalendar.week(containing: today, calendar: calendar)
        let snapshots = habits.map(\.snapshot)
        let byValue = ProgressCalculator.completionByValue(snapshots, in: week, calendar: calendar)
        let status = lapseStatus(today: today)

        VStack(alignment: .leading, spacing: 14) {
            Label("What \(firstName) sees", systemImage: "eye")
                .brandFont(.headline)

            if link.receivesLapseAlerts {
                lapseRow(status)
                lapseSimulator(status)
            }

            if link.canViewProgress {
                Text("This week by value").font(.subheadline.weight(.semibold)).padding(.top, 4)
                ForEach(values) { value in
                    let completion = byValue[value.id] ?? Completion()
                    HStack {
                        Label(value.label, systemImage: value.symbol)
                            .foregroundStyle(ValuePalette.color(value.colorIndex))
                        Spacer()
                        Text(completion.label).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
                Text("By habit").font(.subheadline.weight(.semibold)).padding(.top, 4)
                ForEach(habits) { habit in
                    let completion = ProgressCalculator.completion(for: habit.snapshot, in: week, calendar: calendar)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(habit.name)
                            Spacer()
                            Text(completion.label).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        ProgressBar(fraction: completion.fraction, color: ValuePalette.color(for: habit.value))
                    }
                }
            } else {
                Text("Progress is hidden. \(firstName) only sees whether you're active.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var firstName: String {
        link.coachName.split(separator: " ").first.map(String.init) ?? link.coachName
    }

    /// Runs the same rule the backend job will, optionally from a simulated future day.
    private func lapseStatus(today: DayKey) -> LapseStatus {
        let lastCheckIn = checkIns.compactMap { DayKey(string: $0.dayKey) }.max()
        let linkedSince = DayKey(link.activatedAt ?? link.createdAt, calendar: calendar)
        // Skip just past the threshold so the alert always fires in the demo.
        let jobDay = today.adding(days: link.lapseThresholdDays + 1, calendar: calendar)
        let (evaluatedOn, lastSeen): (DayKey, DayKey) = switch simulation {
        case .now: (today, today)
        case .stopsCheckingIn: (jobDay, jobDay)   // still opens the app, checks nothing off
        case .goesSilent: (jobDay, today)         // app never opened again (e.g. deleted)
        }
        return LapseCheck.status(
            lastCheckIn: lastCheckIn, lastSeen: lastSeen, linkedSince: linkedSince,
            today: evaluatedOn, thresholdDays: link.lapseThresholdDays, calendar: calendar
        )
    }

    private func lapseSimulator(_ status: LapseStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Demo: what if you…").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Picker("Simulate", selection: $simulation) {
                ForEach(Simulation.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("lapseSimulation")
            // Lapse emails (#19) aren't sent yet, so only the offline demo offers a preview.
            if !Backend.isConfigured,
               let email = LapseEmailComposer.compose(status: status, clientName: userName, coachName: link.coachName) {
                Button {
                    previewingEmail = email
                } label: {
                    Label("Preview the email \(firstName) gets", systemImage: "envelope.open")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("previewEmail")
            }
        }
        .sheet(item: $previewingEmail) { email in
            EmailPreview(email: email, recipient: link.coachEmail)
        }
    }

    @ViewBuilder
    private func lapseRow(_ status: LapseStatus) -> some View {
        switch status {
        case .onTrack:
            Label("On track. Nothing to flag.", systemImage: "checkmark.seal.fill")
                .foregroundStyle(.green)
                .font(.subheadline)
        case .lapsed(let days):
            Label("No check-ins for \(days) days. \(firstName) would see an alert.",
                  systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.subheadline)
        case .inactive(let days):
            Label("Inactive for \(days) days. \(firstName) would see an alert.",
                  systemImage: "exclamationmark.octagon.fill")
                .foregroundStyle(.red)
                .font(.subheadline)
        }
    }
}

extension LapseEmail: @retroactive Identifiable {
    public var id: String { subject }
}

/// What the lapse alert looks like in the coach's inbox. Nothing is sent from the demo.
private struct EmailPreview: View {
    @Environment(\.dismiss) private var dismiss
    let email: LapseEmail
    let recipient: String

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                        GridRow { Text("From").foregroundStyle(.secondary); Text("Anchor alerts") }
                        GridRow { Text("To").foregroundStyle(.secondary); Text(recipient) }
                        GridRow { Text("Subject").foregroundStyle(.secondary); Text(email.subject).bold() }
                    }
                    .font(.subheadline)
                    Divider()
                    Text(email.body)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding()
            }
            .themedScreen()
            .navigationTitle("Email preview")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Label("Preview only. The demo doesn't send email.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding()
            }
        }
    }
}

#Preview {
    CoachView()
        .modelContainer(PreviewStore.container)
        .environment(AccountStore())
        .environment(SyncService(container: PreviewStore.container))
}
