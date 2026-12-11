import Foundation
import Observation
import Supabase

/// The signed-in Supabase user, if any. Accounts are email + password on Supabase Auth (Sign in with
/// Apple would need a paid Apple developer account; any other provider plugs into the same users).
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

    enum SignUpResult { case signedIn, needsEmailConfirmation }

    /// Creates the account. If the server requires email confirmation (the hosted default), there's
    /// no session yet and the person has to open the link before signing in.
    func signUp(email: String, password: String, name: String) async throws -> SignUpResult {
        guard let client else { throw BackendError.notConfigured }
        do {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            let data: [String: AnyJSON]? = trimmed.isEmpty ? nil : ["full_name": .string(trimmed)]
            let response = try await client.auth.signUp(email: email, password: password, data: data)
            if case .user = response { return .needsEmailConfirmation }
            return .signedIn
        } catch {
            throw BackendError.from(error)
        }
    }

    /// Emails a 6-digit reset code (see supabase/templates/recovery.html).
    func sendPasswordReset(email: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        do {
            try await client.auth.resetPasswordForEmail(email)
        } catch {
            throw BackendError.from(error)
        }
    }

    /// Exchanges the emailed code for a session, then sets the new password. Leaves you signed in.
    func resetPassword(email: String, code: String, newPassword: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        do {
            try await client.auth.verifyOTP(email: email, token: code, type: .recovery)
            try await client.auth.update(user: UserAttributes(password: newPassword))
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
