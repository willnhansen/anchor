import SwiftUI

/// Sign-in state and sync status. Hidden when the build has no backend (the offline demo).
struct AccountCard: View {
    @Environment(AccountStore.self) private var account
    @Environment(SyncService.self) private var sync

    var body: some View {
        if Backend.isConfigured {
            if account.isSignedIn { signedIn } else { SignInForm() }
        }
    }

    private var signedIn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(account.email ?? "Signed in", systemImage: "person.crop.circle.badge.checkmark")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Menu {
                    Button("Sync now", systemImage: "arrow.triangle.2.circlepath") {
                        Task { await sync.syncNow() }
                    }
                    Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        Task { await account.signOut() }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").imageScale(.large)
                }
                .accessibilityIdentifier("accountMenu")
            }
            statusLine
        }
        .card()
    }

    @ViewBuilder
    private var statusLine: some View {
        switch sync.status {
        case .idle:
            Text("Your habits and check-ins sync when a coach is linked.").font(.caption).foregroundStyle(.secondary)
        case .syncing:
            Label("Syncing…", systemImage: "arrow.triangle.2.circlepath").font(.caption).foregroundStyle(.secondary)
        case .synced(let date):
            Label("Synced \(date.formatted(.relative(presentation: .named)))", systemImage: "checkmark.icloud")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("syncStatus")
        case .failed(let message):
            Label("Offline: \(message) Changes are saved here and will sync.", systemImage: "icloud.slash")
                .font(.caption).foregroundStyle(.orange)
                .accessibilityIdentifier("syncStatus")
        }
    }
}

/// Debug builds: email + password against the local stack. Release: Sign in with Apple (#15).
private struct SignInForm: View {
    @Environment(AccountStore.self) private var account
    @AppStorage("userDisplayName") private var userName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Sign in to share with a real coach", systemImage: "person.crop.circle")
                .font(.headline)
            #if DEBUG
            Text("Developer sign-in for the local server. Sign in with Apple replaces this.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Your first name", text: $userName)
                .textContentType(.givenName)
                .accessibilityIdentifier("devName")
            // No .username/.password content types: this throwaway dev form shouldn't
            // trigger iOS's "Save Password?" sheet.
            TextField("Email", text: $email)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.emailAddress)
                .accessibilityIdentifier("devEmail")
            SecureField("Password (6+ characters)", text: $password)
                .accessibilityIdentifier("devPassword")
            if let error {
                Text(error).font(.caption).foregroundStyle(.red).accessibilityIdentifier("signInError")
            }
            HStack {
                Button("Create account") { submit(create: true) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("devSignUp")
                Button("Sign in") { submit(create: false) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("devSignIn")
                if working { ProgressView().padding(.leading, 4) }
            }
            .disabled(working || !email.contains("@") || password.count < 6)
            #else
            Text("Sign in with Apple is coming soon.").font(.subheadline).foregroundStyle(.secondary)
            #endif
        }
        .textFieldStyle(.roundedBorder)
        .card()
    }

    private func submit(create: Bool) {
        working = true
        error = nil
        let email = email.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                if create {
                    try await account.signUp(email: email, password: password, name: userName)
                } else {
                    try await account.signIn(email: email, password: password)
                }
                password = ""
            } catch {
                self.error = error.localizedDescription
            }
            working = false
        }
    }
}
