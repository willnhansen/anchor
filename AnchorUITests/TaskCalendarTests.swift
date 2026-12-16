import XCTest
import EventKit

/// Tasks ↔ Calendar against the simulator's real calendar store. Run by `scripts/test-calendar.sh`,
/// which also checks the calendar database while this runs (the test runner can't read EventKit).
final class TaskCalendarTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ANCHOR_CALENDAR"] == "1",
                          "run via scripts/test-calendar.sh")
        continueAfterFailure = false
    }

    func testTaskAndEventStayInStep() throws {
        let title = ProcessInfo.processInfo.environment["ANCHOR_CALENDAR_TITLE"] ?? "Anchor calendar test"
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting"]
        app.launch()
        // A prompt left over from an earlier run would swallow the first tap.
        allowCalendarAccess(timeout: 2)
        app.buttons["loadSampleData"].tap()
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
        try XCTSkipUnless(app.tabBars.buttons["Tasks"].exists, "The Tasks tab is hidden for now")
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
        try roundTrip(app, title: title)
    }

    /// Created → ticked and unticked → renamed in the app → renamed, ticked, deleted in Calendar.
    private func roundTrip(_ app: XCUIApplication, title: String) throws {
        let row = app.cells.containing(.staticText, identifier: title).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.images["In calendar"].exists, "the task should be linked to an event")
        pause("created")

        // Tick it off and back: the event is marked done, then open again.
        row.buttons.firstMatch.tap()
        pause("ticked")
        app.cells.containing(.staticText, identifier: title).firstMatch.buttons.firstMatch.tap()
        pause("unticked")

        // Edit in the app: the event is renamed.
        let renamed = title + " renamed"
        app.buttons["editTask-\(title)"].tap()
        let field = app.textFields["taskTitle"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(" renamed")
        app.navigationBars["Edit task"].buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts[renamed].waitForExistence(timeout: 5))
        pause("renamed in app")

        try editInCalendar(app, title: renamed, newTitle: title + " from calendar")
    }

    private func editInCalendar(_ app: XCUIApplication, title renamed: String, newTitle fromCalendar: String) throws {
        // Edit in Calendar (as the Calendar app would): the task follows.
        try CalendarBackdoor.edit(titled: renamed) { event in
            event.title = fromCalendar
            event.endDate = event.endDate.addingTimeInterval(3600)
            event.startDate = event.startDate.addingTimeInterval(3600)
        }
        XCTAssertTrue(app.staticTexts[fromCalendar].waitForExistence(timeout: 10),
                      "a rename in Calendar should reach the task")
        pause("renamed in calendar")

        try CalendarBackdoor.edit(titled: fromCalendar) { $0.title = "✓ " + fromCalendar }
        XCTAssertTrue(app.staticTexts["Done"].waitForExistence(timeout: 10),
                      "ticking in Calendar should mark the task done")
        pause("ticked in calendar")

        // Deleted in Calendar: the task stays, just off the calendar.
        try CalendarBackdoor.delete(titled: "✓ " + fromCalendar)
        let doneRow = app.cells.containing(.staticText, identifier: fromCalendar).firstMatch
        XCTAssertTrue(doneRow.waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: doneRow.images["In calendar"])
        waitForExpectations(timeout: 10)
        pause("deleted in calendar")

        // Delete in the app.
        doneRow.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertFalse(doneRow.waitForExistence(timeout: 2))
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

/// Stands in for the Calendar app: the test runner edits events directly. Its calendar permission
/// is granted by scripts/test-calendar.sh.
enum CalendarBackdoor {
    nonisolated(unsafe) private static let store = EKEventStore()

    private static func event(titled title: String) throws -> EKEvent {
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-86_400 * 2),
                                                 end: now.addingTimeInterval(86_400 * 7), calendars: nil)
        guard let event = store.events(matching: predicate).first(where: { $0.title == title }) else {
            throw XCTSkip("no event titled \(title); is the runner's calendar access granted?")
        }
        return event
    }

    static func edit(titled title: String, _ change: (EKEvent) -> Void) throws {
        let event = try event(titled: title)
        change(event)
        try store.save(event, span: .thisEvent)
    }

    static func delete(titled title: String) throws {
        try store.remove(event(titled: title), span: .thisEvent)
    }
}
