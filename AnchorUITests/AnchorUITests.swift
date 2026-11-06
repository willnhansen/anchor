import XCTest

/// Smoke test of the core loop: sample data → check off a habit → invite and accept a coach.
final class AnchorUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testCheckOffAndInviteCoach() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting"]
        app.launch()

        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))

        // Today's open cell for the first habit is tappable.
        let todayCells = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Move for 30 min' AND value == 'Not done'"))
        if todayCells.count > 0 {
            todayCells.element(boundBy: todayCells.count - 1).tap()
        }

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
        app.segmentedControls["lapseSimulation"].buttons["Stops checking in"].tap()
        app.buttons["previewEmail"].tap()
        XCTAssertTrue(app.navigationBars["Email preview"].waitForExistence(timeout: 3))
    }
}
