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
        app.buttons["addOwnValue"].tap()
        let name = app.textFields["valueLabel"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Craftsmanship")
        snap(app, "01a-onboarding-own")
        app.buttons["saveValue"].tap()
        XCTAssertTrue(app.buttons["Craftsmanship"].waitForExistence(timeout: 5), "the custom value joins the picks")
        app.buttons["Craftsmanship"].tap()
        app.buttons["Continue with 3"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
        snap(app, "01b-week-empty")
    }

    /// The `-demo` launch used for live demos, which comes with an active sample coach.
    func testDemoCoach() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.staticTexts["Sam Rivera"].waitForExistence(timeout: 5), "demo data includes a coach")
        snap(app, "13-demo-coach")
        app.swipeUp()
        snap(app, "14-demo-coach-sees")
    }

    func testDemoWalkthrough() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting", "-noSampleCoach"]
        app.launch()
        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
        snap(app, "02-week")
        app.swipeUp()
        snap(app, "03-week-by-value")

        app.buttons["addHabit"].firstMatch.tap()
        snap(app, "04-habit-editor")
        app.buttons["Cancel"].tap()

        if app.tabBars.buttons["Tasks"].exists {
            app.tabBars.buttons["Tasks"].tap()
            snap(app, "05-tasks")
        }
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

    /// The Values list with the longest allowed why (140 characters) and a short one.
    func testValuesWhyLengths() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting"]
        app.launch()
        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Values"].tap()

        let long = "So I have the energy to keep up with my kids, sleep well, and still feel strong "
            + "enough to say yes to long hikes with my friends each summer."
        XCTAssertEqual(long.count, 140)
        setWhy(app, value: "Health", to: long)
        setWhy(app, value: "Learning", to: "Stay curious.")
        let mentions = NSPredicate(format: "label CONTAINS %@", long)
        XCTAssertTrue(app.descendants(matching: .any).matching(mentions).firstMatch.waitForExistence(timeout: 5))
        snap(app, "14-values-why")
    }

    private func setWhy(_ app: XCUIApplication, value: String, to text: String) {
        app.descendants(matching: .any)["valueRow-\(value)"].firstMatch.tap()
        let field = app.textViews["valueWhy"].exists ? app.textViews["valueWhy"] : app.textFields["valueWhy"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(text)
        app.buttons["saveValue"].tap()
        XCTAssertTrue(app.navigationBars["Your values"].waitForExistence(timeout: 5))
    }
}
