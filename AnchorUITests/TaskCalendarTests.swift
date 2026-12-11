import XCTest

/// Tasks ↔ Calendar against the simulator's real calendar store. Run by `scripts/test-calendar.sh`,
/// which also checks the calendar database while this runs (the test runner can't read EventKit).
final class TaskCalendarTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ANCHOR_CALENDAR"] == "1",
                          "run via scripts/test-calendar.sh")
        continueAfterFailure = false
    }

    func testTaskEventFollowsTheTask() throws {
        let title = ProcessInfo.processInfo.environment["ANCHOR_CALENDAR_TITLE"] ?? "Anchor calendar test"
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting"]
        app.launch()
        // A prompt left over from an earlier run would swallow the first tap.
        allowCalendarAccess(timeout: 2)
        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Tasks"].tap()

        // New task, choosing a calendar (asks for full access the first time).
        app.navigationBars["Tasks"].buttons["Add task"].tap()
        app.textFields["What needs doing?"].tap()
        app.textFields["What needs doing?"].typeText(title)
        if app.buttons["chooseCalendar"].waitForExistence(timeout: 3) {
            app.buttons["chooseCalendar"].tap()
            allowCalendarAccess()
        }
        let picker = app.buttons["calendarPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "with access, the calendar picker should appear")
        snap(app, "task-calendar-picker")
        picker.tap()
        snap(app, "task-calendar-menu")
        let target = ProcessInfo.processInfo.environment["ANCHOR_CALENDAR_TARGET"] ?? "Calendar"
        XCTAssertTrue(app.buttons[target].waitForExistence(timeout: 3), "calendar \(target) should be listed")
        app.buttons[target].tap()
        app.navigationBars["New task"].buttons["Save"].tap()

        let row = app.cells.containing(.staticText, identifier: title).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.images["In calendar"].exists, "the task should be linked to an event")
        pause("created")

        // Tick it off: the event is marked done.
        row.buttons.firstMatch.tap()
        pause("done")

        // Delete it: the event goes.
        let doneRow = app.cells.containing(.staticText, identifier: title).firstMatch
        doneRow.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertFalse(doneRow.waitForExistence(timeout: 2))
        pause("deleted")
    }

    /// Gives the watching script time to record this state.
    private func pause(_ state: String) {
        print("ANCHOR_CALENDAR_STATE \(state)")
        Thread.sleep(forTimeInterval: 4)
    }

    private func allowCalendarAccess(timeout: TimeInterval = 5) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow Full Access"].firstMatch
        if allow.waitForExistence(timeout: timeout) { allow.tap() }
        // iOS can ask a second time to confirm full access.
        if allow.waitForExistence(timeout: 2) { allow.tap() }
    }

    private func snap(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
