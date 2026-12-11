import SwiftUI

/// The coach's side: redeem an invite code and see who you coach.
struct CoachingSection: View {
    @Environment(SyncService.self) private var sync
    @State private var code = ""
    @State private var working = false
    @State private var message: (text: String, isError: Bool)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("People you coach", systemImage: "person.2")
                .brandFont(.title3, weight: 600)

            if sync.clients.isEmpty {
                Text("When someone invites you, enter their code here.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(sync.clients) { client in
                    NavigationLink {
                        ClientProgressView(link: client)
                    } label: {
                        ClientRow(client: client)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("client-\(client.clientName ?? "unnamed")")
                }
            }

            HStack {
                TextField("Invite code", text: $code)
                    .font(.system(.body, design: .monospaced))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("inviteCodeField")
                Button("Accept") { accept() }
                    .buttonStyle(.borderedProminent)
                    .disabled(working || code.filter { $0.isLetter || $0.isNumber }.count != 8)
                    .accessibilityIdentifier("acceptInvite")
            }
            if let message {
                Text(message.text)
                    .font(.caption)
                    .foregroundStyle(message.isError ? .red : .green)
                    .accessibilityIdentifier("acceptMessage")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func accept() {
        working = true
        message = nil
        Task {
            do {
                let name = try await sync.acceptInvite(code: code)
                message = ("You're now \(name.map { "\($0)'s" } ?? "their") coach.", false)
                code = ""
            } catch {
                message = (error.localizedDescription, true)
            }
            working = false
        }
    }
}

/// One person you coach: name, what they share, and whether they've gone quiet.
private struct ClientRow: View {
    let client: ClientLink

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(client.displayName).font(.subheadline.weight(.semibold))
                if let status = client.lapseStatus() {
                    LapseBadge(status: status, firstName: firstName).font(.caption)
                } else {
                    Text("Not sharing activity").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(client.canViewProgress ? "Shares progress" : "Alerts only")
                .font(.caption).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }

    private var firstName: String {
        client.displayName.split(separator: " ").first.map(String.init) ?? client.displayName
    }
}

/// For someone who only installed Anchor to coach: no values or habits of their own.
struct CoachOnlyHomeView: View {
    @Environment(AccountStore.self) private var account
    @AppStorage("coachOnly") private var coachOnly = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    AccountCard()
                    if account.isSignedIn { CoachingSection() }
                    Button("Set up my own habits instead") { coachOnly = false }
                        .font(.subheadline)
                        .padding(.top, 8)
                }
                .padding(.horizontal, Theme.margin)
            }
            .themedScreen()
            .navigationTitle("Coaching")
        }
    }
}
