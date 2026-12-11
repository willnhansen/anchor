import XCTest

/// End to end against the local Supabase stack: sync, a real invite, and restore from the server.
///
/// Skipped unless ANCHOR_E2E=1 (run via ./scripts/test-e2e.sh, which starts nothing itself:
/// it needs `supabase start`, `supabase functions serve`, and a build pointed at the stack by
/// ./scripts/use-local-backend.sh).
final class BackendE2ETests: XCTestCase {
    private let run = UUID().uuidString.prefix(8).lowercased()
    private var password: String { "pw-\(run)-test" }

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ANCHOR_E2E"] == "1", "set ANCHOR_E2E=1 to run")
        continueAfterFailure = false
    }

    func testInviteAcceptAndRestore() throws {
        let alice = "alice-\(run)@example.test"
        let carol = "carol-\(run)@example.test"

        // 1. Alice: sample data, create an account, everything uploads, invite Carol.
        var app = launch()
        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Coach"].tap()
        signUp(app, name: "Alice", email: alice)
        XCTAssertTrue(waitForSynced(app), "first sync should succeed")

        app.buttons["inviteCoach"].tap()
        app.textFields["Name"].tap()
        app.textFields["Name"].typeText("Carol")
        app.textFields["Email"].tap()
        app.textFields["Email"].typeText(carol)
        app.buttons["Create invite"].tap()
        let codeLabel = app.staticTexts["inviteCodeLabel"]
        XCTAssertTrue(codeLabel.waitForExistence(timeout: 10), "invite should come back from the server")
        let code = codeLabel.label
        XCTAssertNotNil(code.range(of: #"^[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$"#, options: .regularExpression), code)
        signOut(app)
        app.terminate()

        // 2. Carol, on a fresh install: coach-only, sign up, accept the code.
        app = launch()
        app.buttons["coachOnly"].tap()
        signUp(app, name: "Carol", email: carol)
        let field = app.textFields["inviteCodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(code.lowercased().replacingOccurrences(of: "-", with: " "))
        app.buttons["acceptInvite"].tap()
        let message = app.staticTexts["acceptMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        XCTAssertEqual(message.label, "You're now Alice's coach.")
        let aliceRow = app.buttons["client-Alice"]
        XCTAssertTrue(aliceRow.waitForExistence(timeout: 10))

        checkClientProgress(app, row: aliceRow)

        // Same code again: dead.
        field.tap()
        field.typeText(code)
        app.buttons["acceptInvite"].tap()
        XCTAssertTrue(app.staticTexts["acceptMessage"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["acceptMessage"].label.contains("isn't valid"), app.staticTexts["acceptMessage"].label)
        signOut(app)
        app.terminate()

        // 3. Alice on a new install: signing in restores her values and habits from the server,
        //    and the link shows as active.
        app = launch()
        app.buttons["coachOnly"].tap()
        signIn(app, email: alice)
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 15), "data should restore from the server")
        XCTAssertTrue(app.staticTexts["Move for 30 min"].exists)
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.staticTexts["Active"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Carol"].exists)
        signOut(app)
    }

    /// A weekly goal and a value's "why" set on one install come back on another, and clearing
    /// the why (a null) and changing the goal on that second install reach a third.
    func testGoalAndWhySyncAcrossDevices() throws {
        let email = "goals-\(run)@example.test"
        let habit = "Move for 30 min"
        let why = "Energy for the people I love"

        // Device 1: set a 4-a-week goal and Health's why, let it sync.
        var app = launch()
        if !app.buttons["loadSampleData"].waitForExistence(timeout: 5) {
            // A session left in the Keychain by an earlier run restored someone's data.
            if app.tabBars.buttons["Coach"].exists { app.tabBars.buttons["Coach"].tap() }
            signOut(app)
            app.terminate()
            app = launch()
        }
        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Coach"].tap()
        signUp(app, name: "Goals", email: email)
        XCTAssertTrue(waitForSynced(app))
        app.tabBars.buttons["Week"].tap()
        setWeeklyGoal(app, habit: habit, steps: 1)
        XCTAssertTrue(app.staticTexts["weeklyProgress-\(habit)"].label.hasSuffix("/4 this week"))
        setWhy(app, value: "Health", to: why)
        waitForResync(app)
        signOut(app)
        app.terminate()

        // Device 2: fresh install, sign in, both came back. Then change the goal to 2 and clear the why.
        app = launch()
        app.buttons["coachOnly"].tap()
        signIn(app, email: email)
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 15))
        let chip = app.staticTexts["weeklyProgress-\(habit)"]
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "the weekly goal should restore")
        XCTAssertTrue(chip.label.hasSuffix("/4 this week"), chip.label)
        app.tabBars.buttons["Values"].tap()
        XCTAssertTrue(mentions(app, why).waitForExistence(timeout: 5), "the why should restore")
        app.tabBars.buttons["Week"].tap()
        setWeeklyGoal(app, habit: habit, steps: -2)
        setWhy(app, value: "Health", to: "")
        waitForResync(app)
        signOut(app)
        app.terminate()

        // Device 3: the edits from device 2 won.
        app = launch()
        app.buttons["coachOnly"].tap()
        signIn(app, email: email)
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 15))
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        XCTAssertTrue(chip.label.hasSuffix("/2 this week"), chip.label)
        app.tabBars.buttons["Values"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["valueRow-Health"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(mentions(app, why).exists, "the cleared why should stay cleared")
        app.tabBars.buttons["Coach"].tap()
        signOut(app)
    }

    /// Network loss: scripts/test-e2e.sh --offline stops the API gateway once this account
    /// exists, and restarts it ~25 s later. A check-off made meanwhile must reach the server.
    func testCheckInMadeOfflineSyncsLater() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ANCHOR_E2E_OFFLINE"] == "1",
                          "needs the outage orchestrated by scripts/test-e2e.sh --offline")
        let app = launch()
        app.buttons["loadSampleData"].tap()
        app.tabBars.buttons["Coach"].tap()
        signUp(app, name: "Offline", email: "offline-\(run)@example.test")
        XCTAssertTrue(waitForSynced(app))

        // Wait for the script to take the server away.
        XCTAssertTrue(app.staticTexts["syncStatus"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Week"].tap()
        RunLoop.current.run(until: Date().addingTimeInterval(16))

        let today = app.buttons[todayCell("Read 20 pages")]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        if today.value as? String == "Done" { today.tap() }  // sample data may have it done already
        today.tap()
        XCTAssertEqual(today.value as? String, "Done")

        app.tabBars.buttons["Coach"].tap()
        let status = app.staticTexts["syncStatus"]
        XCTAssertTrue(waitFor(status, prefix: "Offline", timeout: 30), "sync should fail while the server is down: \(status.label)")
        XCTAssertTrue(waitFor(status, prefix: "Synced", timeout: 60), "and recover once it's back: \(status.label)")
        signOut(app)
    }

    // MARK: - Helpers

    /// From the Week tab: open the habit's editor, switch to "per week", step the target, save.
    private func setWeeklyGoal(_ app: XCUIApplication, habit: String, steps: Int) {
        app.buttons["habitTitle-\(habit)"].tap()
        app.buttons["editHabit"].tap()
        app.segmentedControls["habitFrequency"].buttons["Per week"].tap()
        let stepper = app.steppers["weeklyTarget"]
        XCTAssertTrue(stepper.waitForExistence(timeout: 5))
        for _ in 0..<abs(steps) { stepper.buttons.element(boundBy: steps > 0 ? 1 : 0).tap() }
        app.buttons["Save"].tap()
        XCTAssertTrue(app.steppers["weeklyTarget"].waitForNonExistence(timeout: 5), "editor should close")
        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(app.staticTexts["weeklyProgress-\(habit)"].waitForExistence(timeout: 5), app.debugDescription)
    }

    private func setWhy(_ app: XCUIApplication, value: String, to text: String) {
        app.tabBars.buttons["Values"].tap()
        app.descendants(matching: .any)["valueRow-\(value)"].firstMatch.tap()
        let field = app.textViews["valueWhy"].exists ? app.textViews["valueWhy"] : app.textFields["valueWhy"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if app.buttons["clearWhy"].exists { app.buttons["clearWhy"].tap() }
        XCTAssertFalse(app.buttons["clearWhy"].exists, "field should be empty")
        if !text.isEmpty {
            field.tap()
            field.typeText(text)
        }
        app.buttons["saveValue"].tap()
        app.tabBars.buttons["Week"].tap()
    }

    private func mentions(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Let the debounced sync after an edit run, then wait for "Synced".
    private func waitForResync(_ app: XCUIApplication) {
        app.tabBars.buttons["Coach"].tap()
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        XCTAssertTrue(waitForSynced(app), "edits should sync")
    }

    /// Week cells are labelled "<habit>, <weekday>"; future days are disabled but also "Not done".
    /// Carol opens Alice's progress: read from the server through RLS, in Alice's calendar.
    private func checkClientProgress(_ app: XCUIApplication, row: XCUIElement) {
        row.tap()
        XCTAssertTrue(app.staticTexts["lapse-onTrack"].waitForExistence(timeout: 10), "Alice just checked in and synced")
        XCTAssertTrue(app.staticTexts["clientLastSeen"].exists, "the heartbeat should have reached the server")
        XCTAssertTrue(app.otherElements["clientHabit-Move for 30 min"].waitForExistence(timeout: 10)
                      || app.staticTexts["clientHabit-Move for 30 min"].exists)
        XCTAssertTrue(app.staticTexts["Last 4 weeks"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "coach-client-progress"
        shot.lifetime = .keepAlways
        add(shot)
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    private func todayCell(_ habit: String) -> String {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEE")
        return "\(habit), \(formatter.string(from: .now))"
    }

    private func waitFor(_ element: XCUIElement, prefix: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists && element.label.hasPrefix(prefix) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        return false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting", "-backend", "-noSampleCoach"]
        app.launch()
        return app
    }

    private func fillAccountForm(_ app: XCUIApplication, name: String?, email: String) {
        let mode = app.segmentedControls["accountMode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5), "should be signed out")
        mode.buttons[name == nil ? "Sign in" : "New account"].tap()
        if let name {
            let nameField = app.textFields["accountName"]
            XCTAssertTrue(nameField.waitForExistence(timeout: 5))
            nameField.tap()
            nameField.typeText(name)
        }
        let emailField = app.textFields["accountEmail"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 5))
        emailField.tap()
        emailField.typeText(email)
        app.secureTextFields["accountPassword"].tap()
        app.secureTextFields["accountPassword"].typeText(password)
    }

    private func signUp(_ app: XCUIApplication, name: String, email: String) {
        signOutIfNeeded(app)
        fillAccountForm(app, name: name, email: email)
        app.buttons["accountSubmit"].tap()
        XCTAssertTrue(app.buttons["accountMenu"].waitForExistence(timeout: 10), app.staticTexts["signInError"].label)
        dismissSavePasswordPrompt()
    }

    /// iOS may offer to save the password; that sheet swallows the next taps.
    private func dismissSavePasswordPrompt() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for host in [XCUIApplication(), springboard] where host.buttons["Not Now"].waitForExistence(timeout: 2) {
            host.buttons["Not Now"].tap()
            return
        }
    }

    private func signIn(_ app: XCUIApplication, email: String) {
        signOutIfNeeded(app)
        fillAccountForm(app, name: nil, email: email)
        app.buttons["accountSubmit"].tap()
        dismissSavePasswordPrompt()
    }

    /// The Supabase session lives in the Keychain, so it survives app relaunches.
    private func signOutIfNeeded(_ app: XCUIApplication) {
        if app.buttons["accountMenu"].waitForExistence(timeout: 2) { signOut(app) }
    }

    private func signOut(_ app: XCUIApplication) {
        app.buttons["accountMenu"].tap()
        app.buttons["Sign out"].tap()
        XCTAssertTrue(app.segmentedControls["accountMode"].waitForExistence(timeout: 5))
    }

    private func waitForSynced(_ app: XCUIApplication) -> Bool {
        let status = app.staticTexts["syncStatus"]
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if status.exists && status.label.hasPrefix("Synced") { return true }
            if status.exists && status.label.hasPrefix("Offline") { XCTFail(status.label); return false }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        return false
    }
}
