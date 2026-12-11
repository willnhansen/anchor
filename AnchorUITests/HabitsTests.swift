import XCTest

/// Habit depth: history, "N times a week" goals, archive/restore, and a value's "why".
final class HabitsTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launchWithSample() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting"]
        app.launch()
        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
        return app
    }

    func testWeeklyGoalHistoryAndArchive() {
        let app = launchWithSample()
        let habit = "Move for 30 min"

        // History opens from the habit name.
        app.buttons["habitTitle-\(habit)"].tap()
        XCTAssertTrue(app.staticTexts["statBest"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["statRecent"].exists)

        // Switch to "4 times a week".
        app.buttons["editHabit"].tap()
        app.segmentedControls["habitFrequency"].buttons["Per week"].tap()
        let stepper = app.steppers["weeklyTarget"]
        XCTAssertTrue(stepper.waitForExistence(timeout: 3))
        stepper.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["4 times a week"].exists)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Streak (weeks)"].waitForExistence(timeout: 5)
                      || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'weeks'")).firstMatch.exists)

        app.navigationBars.buttons.element(boundBy: 0).tap()
        let chip = app.staticTexts["weeklyProgress-\(habit)"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        XCTAssertTrue(chip.label.hasSuffix("/4 this week"), chip.label)

        // Archive hides it from the week; Manage brings it back.
        app.buttons["habitTitle-\(habit)"].press(forDuration: 1)
        app.buttons["Edit"].tap()
        app.buttons["archiveHabit"].tap()
        XCTAssertTrue(app.buttons["habitTitle-\(habit)"].waitForNonExistence(timeout: 5))

        let manage = app.buttons["manageHabits"]
        XCTAssertTrue(manage.waitForExistence(timeout: 5), "the editor sheet should have closed")
        manage.tap()
        let restore = app.buttons["restore-\(habit)"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        restore.tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["habitTitle-\(habit)"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["weeklyProgress-\(habit)"].exists, "goal survives archive and restore")
    }

    func testSwipeToDeleteInManage() {
        let app = launchWithSample()
        let habit = "Lift"
        XCTAssertTrue(app.buttons["habitTitle-\(habit)"].exists)

        app.buttons["manageHabits"].tap()
        let row = app.cells.containing(.staticText, identifier: habit).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        let deletes = app.buttons.matching(NSPredicate(format: "label == 'Delete'"))
        XCTAssertTrue(deletes.firstMatch.waitForExistence(timeout: 3), "swiping left shows Delete")
        deletes.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Delete this habit and its history?"].waitForExistence(timeout: 3), "delete asks first")
        deletes.element(boundBy: deletes.count - 1).tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["habitTitle-\(habit)"].waitForNonExistence(timeout: 5))
    }

    func testResetDemoLeavesNoSampleHabits() {
        let app = launchWithSample()
        app.tabBars.buttons["Values"].tap()
        app.buttons["More"].tap()
        app.buttons["Reset demo"].tap()
        app.buttons["Erase everything"].tap()
        XCTAssertTrue(app.buttons["Choose my values"].waitForExistence(timeout: 5), "back to onboarding")
        app.buttons["Choose my values"].tap()
        app.buttons["Health"].tap()
        app.buttons["Continue with 1"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No habits yet"].exists, "no sample habits survive the reset")
        XCTAssertFalse(app.buttons["habitTitle-Lift"].exists)
    }

    func testValueWhyShowsOnValues() {
        let app = launchWithSample()
        let why = "So I have energy for the people I love"

        app.tabBars.buttons["Values"].tap()
        let health = app.descendants(matching: .any)["valueRow-Health"].firstMatch
        XCTAssertTrue(health.waitForExistence(timeout: 5))
        health.tap()
        let field = app.textViews["valueWhy"].exists ? app.textViews["valueWhy"] : app.textFields["valueWhy"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(why)
        app.buttons["heart.fill"].firstMatch.tap()
        app.buttons["saveValue"].tap()
        let mentionsWhy = NSPredicate(format: "label CONTAINS %@", why)
        XCTAssertTrue(app.descendants(matching: .any).matching(mentionsWhy).firstMatch.waitForExistence(timeout: 5),
                      "why shows on the Values list")

        app.tabBars.buttons["Week"].tap()
        app.swipeUp()
        XCTAssertFalse(app.descendants(matching: .any).matching(mentionsWhy).firstMatch.exists,
                       "the why stays on the Values tab, not the week")
    }

    /// The plus button opens the editor for a new value; at five values it turns off.
    func testAddValueFromPlusButton() {
        let app = launchWithSample()
        app.tabBars.buttons["Values"].tap()
        let add = app.buttons["addValue"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertTrue(add.isEnabled, "sample data has four values")
        add.tap()
        XCTAssertTrue(app.navigationBars["New value"].waitForExistence(timeout: 5))
        let name = app.textFields["valueLabel"]
        name.tap()
        name.typeText("Craft")
        app.buttons["saveValue"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["valueRow-Craft"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(add.isEnabled, "five is the most")
    }
}
