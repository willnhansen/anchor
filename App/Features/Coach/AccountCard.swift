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
            Text("Your habits and check-ins back up to your account.").font(.caption).foregroundStyle(.secondary)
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
