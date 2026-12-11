import SwiftUI

/// Email + password accounts on Supabase Auth: create one, sign in, or reset a forgotten password
/// with a code sent by email.
struct SignInForm: View {
    @Environment(AccountStore.self) private var account
    @AppStorage("userDisplayName") private var userName = ""

    enum Mode: String, CaseIterable, Identifiable {
        case create = "New account", signIn = "Sign in"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .create
    @State private var email = ""
    @State private var password = ""
    @State private var resetting = false
    @State private var codeSent = false
    @State private var code = ""
    @State private var newPassword = ""
    @State private var working = false
    @State private var message: (text: String, isError: Bool)?

    static let minimumPassword = 8
    /// UI tests turn off the email/password content types so iOS doesn't offer to save the
    /// throwaway test passwords (that sheet swallows taps).
    private let autofill = !ProcessInfo.processInfo.arguments.contains("-uitesting")

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(resetting ? "Reset your password" : "Sign in to share with a coach", systemImage: "person.crop.circle")
                .brandFont(.headline)
            if resetting { resetFields } else { accountFields }
            if let message {
                Text(message.text)
                    .font(.caption)
                    .foregroundStyle(message.isError ? .red : .green)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("signInError")
            }
        }
        .textFieldStyle(.roundedBorder)
        .card()
    }

    // MARK: - Create / sign in

    @ViewBuilder
    private var accountFields: some View {
        Text("Your habits back up to your account, and a coach you invite can follow along.")
            .font(.caption).foregroundStyle(.secondary)
        Picker("Account", selection: $mode) {
            ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("accountMode")

        if mode == .create {
            TextField("Your first name", text: $userName)
                .textContentType(.givenName)
                .accessibilityIdentifier("accountName")
        }
        emailField
        SecureField(mode == .create ? "Password (\(Self.minimumPassword)+ characters)" : "Password", text: $password)
            .textContentType(autofill ? (mode == .create ? .newPassword : .password) : nil)
            .accessibilityIdentifier("accountPassword")

        HStack {
            Button(mode == .create ? "Create account" : "Sign in") { submit() }
                .buttonStyle(.borderedProminent)
                .disabled(working || !canSubmit)
                .accessibilityIdentifier("accountSubmit")
            if working { ProgressView().padding(.leading, 4) }
            Spacer()
            if mode == .signIn {
                Button("Forgot password?") {
                    resetting = true
                    password = ""
                    message = nil
                }
                .font(.caption)
                .accessibilityIdentifier("forgotPassword")
            }
        }
    }

    private var emailField: some View {
        TextField("Email", text: $email)
            .textContentType(autofill ? .username : nil)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .keyboardType(.emailAddress)
            .accessibilityIdentifier("accountEmail")
    }

    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespaces) }
    private var emailLooksValid: Bool { trimmedEmail.contains("@") && trimmedEmail.contains(".") }

    private var canSubmit: Bool {
        emailLooksValid && (mode == .create ? password.count >= Self.minimumPassword : !password.isEmpty)
    }

    private func submit() {
        run {
            if mode == .create {
                let result = try await account.signUp(email: trimmedEmail, password: password, name: userName)
                if result == .needsEmailConfirmation {
                    mode = .signIn
                    return ("Check your inbox at \(trimmedEmail) and open the link to confirm, then sign in.", false)
                }
            } else {
                try await account.signIn(email: trimmedEmail, password: password)
            }
            password = ""
            return nil
        }
    }

    // MARK: - Forgot password

    @ViewBuilder
    private var resetFields: some View {
        if !codeSent {
            Text("We'll email you a 6-digit code.").font(.caption).foregroundStyle(.secondary)
            emailField
            Button("Email me a code") {
                run {
                    try await account.sendPasswordReset(email: trimmedEmail)
                    codeSent = true
                    return ("If there's an account for \(trimmedEmail), a code is on its way.", false)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(working || !emailLooksValid)
            .accessibilityIdentifier("sendResetCode")
        } else {
            TextField("6-digit code", text: $code)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .accessibilityIdentifier("resetCode")
            SecureField("New password (\(Self.minimumPassword)+ characters)", text: $newPassword)
                .textContentType(autofill ? .newPassword : nil)
                .accessibilityIdentifier("newPassword")
            Button("Set new password") {
                run {
                    try await account.resetPassword(email: trimmedEmail, code: code.filter(\.isNumber),
                                                    newPassword: newPassword)
                    newPassword = ""
                    code = ""
                    resetting = false
                    codeSent = false
                    return nil
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(working || code.filter(\.isNumber).count != 6 || newPassword.count < Self.minimumPassword)
            .accessibilityIdentifier("setNewPassword")
        }
        Button("Back to sign in") {
            resetting = false
            codeSent = false
            code = ""
            newPassword = ""
            message = nil
        }
        .font(.caption)
    }

    /// Runs an account action with a spinner; the closure returns an optional success message.
    private func run(_ action: @escaping () async throws -> (String, Bool)?) {
        working = true
        message = nil
        Task {
            do {
                message = try await action().map { (text: $0.0, isError: $0.1) }
            } catch {
                message = (error.localizedDescription, true)
            }
            working = false
        }
    }
}
