import Foundation
import Observation
import Supabase

/// The signed-in Supabase user, if any. Sign in with Apple (#15) replaces the email/password
/// path, which exists only in Debug builds for the local stack.
@MainActor
@Observable
final class AccountStore {
    private(set) var userID: UUID?
    private(set) var email: String?
    var isSignedIn: Bool { userID != nil }

    @ObservationIgnored private let client = Backend.client
    @ObservationIgnored private var watcher: Task<Void, Never>?

    init() {
        guard let client else { return }
        let freshInstall = ProcessInfo.processInfo.arguments.contains("-uitesting")
        watcher = Task { [weak self] in
            // UI tests start signed out; the Keychain session otherwise outlives relaunches.
            if freshInstall { try? await client.auth.signOut(scope: .local) }
            for await (_, session) in client.auth.authStateChanges {
                // Expired stored sessions refresh on first use; a failed refresh signs out.
                self?.userID = session?.user.id
                self?.email = session?.user.email
            }
        }
    }

    func signUp(email: String, password: String, name: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        do {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            let data: [String: AnyJSON]? = trimmed.isEmpty ? nil : ["full_name": .string(trimmed)]
            try await client.auth.signUp(email: email, password: password, data: data)
        } catch {
            throw BackendError.from(error)
        }
    }

    func signIn(email: String, password: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        do {
            try await client.auth.signIn(email: email, password: password)
        } catch {
            throw BackendError.from(error)
        }
    }

    func signOut() async {
        try? await client?.auth.signOut()
    }
}
