import XCTest

/// A habit reminder asks for permission, then shows up as a notification at its time.
/// Takes about a minute and a half, so it only runs when ANCHOR_REMINDERS=1 (scripts/test-reminders.sh).
final class ReminderTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ANCHOR_REMINDERS"] == "1", "set ANCHOR_REMINDERS=1 to run")
        continueAfterFailure = false
    }

    func testReminderAsksPermissionAndFires() {
        let habit = "Read 20 pages"
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting", "-reminderSoon"]
        app.launch()
        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))

        // Reminders only fire on days the habit is still due, so make sure today isn't done.
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEE")
        let today = app.buttons["\(habit), \(formatter.string(from: .now))"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        if today.value as? String == "Done" { today.tap() }

        app.buttons["habitTitle-\(habit)"].tap()
        app.buttons["editHabit"].tap()
        app.switches["habitRemind"].switches.firstMatch.tap()
        app.buttons["Save"].tap()

        // First reminder: iOS asks. (A rerun on the same install may already have permission.)
        let allow = springboard.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }

        // Go home so the notification shows as a banner, then wait for it.
        XCUIDevice.shared.press(.home)
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", habit)).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 100), "the reminder should arrive within ~70 s")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "habit-reminder"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(banner.label.contains("Learning"), "the body names the value: \(banner.label)")
    }
}
