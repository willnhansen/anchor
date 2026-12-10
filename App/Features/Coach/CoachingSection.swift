import SwiftUI

/// The coach's side: redeem an invite code and see who you coach.
/// (Viewing a client's progress is #20.)
struct CoachingSection: View {
    @Environment(SyncService.self) private var sync
    @State private var code = ""
    @State private var working = false
    @State private var message: (text: String, isError: Bool)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("People you coach", systemImage: "person.2")
                .font(.headline)

            if sync.clients.isEmpty {
                Text("When someone invites you, enter their code here.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(sync.clients) { client in
                    HStack {
                        Text(client.clientName ?? "Unnamed client").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(client.canViewProgress ? "Shares progress" : "Alerts only")
                            .font(.caption).foregroundStyle(.secondary)
                    }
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
                .padding(.horizontal)
            }
            .navigationTitle("Coaching")
        }
    }
}
