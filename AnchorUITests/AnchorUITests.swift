import XCTest

/// Smoke test of the core loop: sample data → check off a habit → invite and accept a coach.
final class AnchorUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testCheckOffAndInviteCoach() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting", "-noSampleCoach"]
        app.launch()

        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))

        // Today's cell for the first habit toggles. (Future days are disabled, so target today.)
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEE")
        let today = app.buttons["Move for 30 min, \(formatter.string(from: .now))"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        let before = today.value as? String
        today.tap()
        XCTAssertNotEqual(today.value as? String, before, "tapping today's cell should toggle it")

        app.tabBars.buttons["Coach"].tap()
        app.buttons["inviteCoach"].tap()
        app.textFields["Name"].tap()
        app.textFields["Name"].typeText("Sam Rivera")
        app.textFields["Email"].tap()
        app.textFields["Email"].typeText("sam@example.com")
        app.buttons["Create invite"].tap()
        app.buttons["simulateAccept"].tap()
        XCTAssertTrue(app.staticTexts["Active"].waitForExistence(timeout: 3))

        // Offline lapse demo: skip ahead and preview the coach's email.
        app.swipeUp()
        app.buttons["Stops checking in"].tap()
        app.buttons["previewEmail"].tap()
        XCTAssertTrue(app.navigationBars["Email preview"].waitForExistence(timeout: 3))
    }

    /// #21: every habit serves a value, so a value that still has habits can't be deleted.
    func testValueWithHabitsCannotBeDeleted() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting"]
        app.launch()
        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Values"].tap()
        let health = app.cells.containing(.any, identifier: "valueRow-Health").firstMatch
        XCTAssertTrue(health.waitForExistence(timeout: 5))
        health.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.alerts["Can't delete yet"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(health.exists, "Health and its habits are still there")
    }
}
