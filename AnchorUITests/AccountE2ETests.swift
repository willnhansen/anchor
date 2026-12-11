import XCTest

/// Email accounts against the local Supabase stack: sign up, forgot password with the emailed code
/// (read from the stack's Mailpit inbox), then sign in with the new password. Run via
/// ./scripts/test-e2e.sh, like BackendE2ETests.
final class AccountE2ETests: XCTestCase {
    private let run = UUID().uuidString.prefix(8).lowercased()

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ANCHOR_E2E"] == "1", "set ANCHOR_E2E=1 to run")
        continueAfterFailure = false
    }

    func testForgotPasswordWithEmailedCode() throws {
        let email = "reset-\(run)@example.test"
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting", "-backend"]
        app.launch()
        app.buttons["coachOnly"].tap()

        // Too-short passwords can't be submitted for a new account.
        fill(app, mode: "New account", email: email, password: "short")
        XCTAssertFalse(app.buttons["accountSubmit"].isEnabled, "a 5-character password shouldn't be accepted")
        app.secureTextFields["accountPassword"].typeText("-but-now-long")
        app.buttons["accountSubmit"].tap()
        XCTAssertTrue(app.buttons["accountMenu"].waitForExistence(timeout: 10), errorText(app))
        signOut(app)

        // Wrong password: a plain message, still signed out.
        fill(app, mode: "Sign in", email: email, password: "not-my-password")
        app.buttons["accountSubmit"].tap()
        XCTAssertTrue(app.staticTexts["signInError"].waitForExistence(timeout: 10))
        XCTAssertTrue(errorText(app).contains("don't match"), errorText(app))

        // Forgot password → code by email → new password.
        app.buttons["forgotPassword"].tap()
        app.buttons["sendResetCode"].tap()
        let code = try XCTUnwrap(waitForResetCode(to: email), "the reset email should arrive in Mailpit")
        XCTAssertTrue(app.textFields["resetCode"].waitForExistence(timeout: 5))

        app.textFields["resetCode"].tap()
        app.textFields["resetCode"].typeText(code == "000000" ? "111111" : "000000")
        app.secureTextFields["newPassword"].tap()
        app.secureTextFields["newPassword"].typeText("new-password-\(run)")
        app.buttons["setNewPassword"].tap()
        XCTAssertTrue(waitForError(app, containing: "expired"), "a wrong code should be refused: \(errorText(app))")

        app.textFields["resetCode"].tap()
        app.textFields["resetCode"].typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + code)
        app.buttons["setNewPassword"].tap()
        XCTAssertTrue(app.buttons["accountMenu"].waitForExistence(timeout: 10), "reset should sign you in: \(errorText(app))")
        signOut(app)

        // The new password works.
        fill(app, mode: "Sign in", email: email, password: "new-password-\(run)")
        app.buttons["accountSubmit"].tap()
        XCTAssertTrue(app.buttons["accountMenu"].waitForExistence(timeout: 10), errorText(app))
    }

    // MARK: - Helpers

    private func fill(_ app: XCUIApplication, mode: String, email: String, password: String) {
        let picker = app.segmentedControls["accountMode"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10), "should be signed out")
        picker.buttons[mode].tap()
        let emailField = app.textFields["accountEmail"]
        emailField.tap()
        if let current = emailField.value as? String, !current.isEmpty, current != "Email" {
            emailField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        emailField.typeText(email)
        let passwordField = app.secureTextFields["accountPassword"]
        // iOS's password sheets can take the first tap; tap again until the field has focus.
        for _ in 0..<3 {
            passwordField.tap()
            if passwordField.value(forKey: "hasKeyboardFocus") as? Bool == true { break }
            dismissSavePasswordPrompt(app)
        }
        passwordField.typeText(password)
    }

    private func signOut(_ app: XCUIApplication) {
        // A save/update-password sheet can appear late and eat the tap, so retry.
        for _ in 0..<3 {
            dismissSavePasswordPrompt(app)
            app.buttons["accountMenu"].tap()
            if app.buttons["Sign out"].waitForExistence(timeout: 2) { break }
        }
        app.buttons["Sign out"].tap()
        XCTAssertTrue(app.segmentedControls["accountMode"].waitForExistence(timeout: 5))
    }

    /// iOS offers to save any password typed into a secure field; that sheet swallows taps.
    private func dismissSavePasswordPrompt(_ app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for host in [app, springboard] {
            for label in ["Not Now", "Never for This Website", "Don't Update"]
            where host.buttons[label].waitForExistence(timeout: 1) {
                host.buttons[label].tap()
                return
            }
        }
    }

    private func errorText(_ app: XCUIApplication) -> String {
        let label = app.staticTexts["signInError"]
        return label.exists ? label.label : "(no message)"
    }

    private func waitForError(_ app: XCUIApplication, containing text: String) -> Bool {
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if errorText(app).contains(text) { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    /// Polls the local stack's Mailpit API for the reset email and pulls out the 6-digit code.
    private func waitForResetCode(to email: String) -> String? {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if let code = latestCode(to: email) { return code }
            Thread.sleep(forTimeInterval: 1)
        }
        return nil
    }

    private func latestCode(to email: String) -> String? {
        var components = URLComponents(string: "http://127.0.0.1:54324/api/v1/search")
        components?.queryItems = [URLQueryItem(name: "query", value: "to:\(email)")]
        guard let url = components?.url,
              let data = fetch(url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let messages = json["messages"] as? [[String: Any]],
              let snippet = messages.first?["Snippet"] as? String,
              let range = snippet.range(of: #"\b\d{6}\b"#, options: .regularExpression)
        else { return nil }
        return String(snippet[range])
    }

    private func fetch(_ url: URL) -> Data? {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: Data?
        URLSession.shared.dataTask(with: url) { data, _, _ in
            result = data
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 5)
        return result
    }
}
