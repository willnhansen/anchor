import XCTest

/// Walks the demo and attaches a screenshot at each step. Export them with:
///   xcrun xcresulttool export attachments --path <bundle>.xcresult --output-path <dir>
final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func snap(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testOnboarding() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting"]
        app.launch()
        snap(app, "00-welcome")
        app.buttons["Choose my values"].tap()
        for value in ["Health", "Learning", "Rest"] { app.buttons[value].tap() }
        snap(app, "01-onboarding-values")
    }

    func testDemoWalkthrough() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting"]
        app.launch()
        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
        snap(app, "02-week")
        app.swipeUp()
        snap(app, "03-week-by-value")

        app.buttons["addHabit"].firstMatch.tap()
        snap(app, "04-habit-editor")
        app.buttons["Cancel"].tap()

        app.tabBars.buttons["Tasks"].tap()
        snap(app, "05-tasks")
        app.tabBars.buttons["Values"].tap()
        snap(app, "06-values")

        app.tabBars.buttons["Coach"].tap()
        snap(app, "07-coach-empty")
        app.buttons["inviteCoach"].tap()
        app.textFields["Your first name"].tap()
        app.textFields["Your first name"].typeText("Will")
        app.textFields["Name"].tap()
        app.textFields["Name"].typeText("Sam Rivera")
        app.textFields["Email"].tap()
        app.textFields["Email"].typeText("sam@example.com")
        snap(app, "08-coach-invite")
        app.buttons["Create invite"].tap()
        XCTAssertTrue(app.buttons["simulateAccept"].waitForExistence(timeout: 3))
        snap(app, "09-coach-pending")
        app.buttons["simulateAccept"].tap()
        XCTAssertTrue(app.staticTexts["Active"].waitForExistence(timeout: 3))
        snap(app, "10-coach-active")
        app.swipeUp()
        app.buttons["Stops checking in"].tap()
        snap(app, "11-coach-lapse")
        app.buttons["previewEmail"].tap()
        XCTAssertTrue(app.navigationBars["Email preview"].waitForExistence(timeout: 3))
        snap(app, "12-lapse-email")
    }
}
