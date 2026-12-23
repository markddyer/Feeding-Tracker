import XCTest

/// Taps through the Time off tab (`docs/planning/26-time-off.md`) on made-up data: the other
/// parent's ask and its Undo, booking a day (which asks), giving the other parent time off, logging
/// a day gone by, and the two cards for a "Not then" and for time nobody answered. Simulator only.
/// Run with the FeedingDevAudit scheme: `-only-testing:FeedingDevUITests/TimeOffFlowTests`.
@MainActor
final class TimeOffFlowTests: XCTestCase {
    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only.")
        #endif
        continueAfterFailure = false
    }

    private func launch(_ sample: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES", "-sampleTimeOff", sample,
                               "-setup.disclaimerSeen", "YES", "-setup.inviteOffered", "YES",
                               "-setup.permissionsAsked", "YES", "-setup.feedingStyle", "breastAndBottle",
                               "-timeOff.range", "all"] + extra
        app.launch()
        return app
    }

    /// Any element whose label holds these words.
    private func item(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// The row in the day's list: "Alex, Full day, Waiting for Sam, 14h".
    private func row(_ app: XCUIApplication, _ words: String...) -> XCUIElement {
        let parts = words.map { NSPredicate(format: "label CONTAINS %@", $0) }
        return app.buttons.matching(NSCompoundPredicate(andPredicateWithSubpredicates: parts + [NSPredicate(format: "label ENDSWITH 'h'")])).firstMatch
    }

    private func reach(_ app: XCUIApplication, _ element: XCUIElement) {
        for _ in 0..<6 where !(element.exists && element.isHittable) { app.swipeUp() }
    }

    func testAnAskIsAnsweredAndTheAnswerTakenBack() {
        let app = launch("ask")
        // From Home: the tab carries a badge while an ask waits.
        let tab = app.tabBars.buttons["Time off"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        let card = item(app, "Sam asked for time off")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let yes = app.buttons["Yes"]
        XCTAssertGreaterThanOrEqual(yes.frame.height, 50)
        yes.tap()
        XCTAssertTrue(item(app, "You said yes").waitForExistence(timeout: 3))
        XCTAssertTrue(card.waitForNonExistence(timeout: 3))
        app.buttons["Undo"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 3), "Undo asks again")
        app.buttons["Not then"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 3))
        XCTAssertTrue(item(app, "You said not then").exists)
    }

    func testBookingADayAsksTheOtherParent() {
        let app = launch("none", ["-startTab", "timeOff", "-timeOffDay", "4"])
        let book = app.buttons["Book time off"]
        XCTAssertTrue(book.waitForExistence(timeout: 10))
        book.tap()
        XCTAssertTrue(item(app, "Sam is asked first.").waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Morning'")).firstMatch.tap()
        app.buttons["Ask"].tap()
        XCTAssertTrue(item(app, "Asked Sam").waitForExistence(timeout: 3))
        let entry = row(app, "Morning", "Waiting for Sam")
        reach(app, entry)
        XCTAssertTrue(entry.exists, "the day's list shows it waiting")
        app.buttons["Undo"].tap()
        XCTAssertTrue(entry.waitForNonExistence(timeout: 3))
    }

    func testGivingTheOtherParentTimeOffNeedsNoAnswer() {
        let app = launch("none", ["-startTab", "timeOff", "-timeOffDay", "4", "-timeOffForm", "new"])
        let sam = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Sam'")).firstMatch
        XCTAssertTrue(sam.waitForExistence(timeout: 10))
        sam.tap()
        XCTAssertTrue(item(app, "You give Sam this time off.").waitForExistence(timeout: 3))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hours'")).firstMatch.tap()
        XCTAssertTrue(item(app, "From").waitForExistence(timeout: 3), "Hours opens its two times")
        app.buttons["Save"].tap()
        let entry = row(app, "19:00 to 22:00", "Booked")
        XCTAssertTrue(entry.waitForExistence(timeout: 3))
        reach(app, entry)

        // A tap opens it again, and Remove takes it off the calendar.
        entry.tap()
        let remove = app.buttons["Remove"]
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        reach(app, remove)
        remove.tap()
        XCTAssertTrue(item(app, "Time off removed").waitForExistence(timeout: 3))
        XCTAssertTrue(entry.waitForNonExistence(timeout: 3))
        app.buttons["Undo"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 3))
    }

    /// Time off nobody planned, logged afterwards: it counts at once.
    func testADayGoneByIsLoggedAndCounts() {
        let app = launch("none", ["-startTab", "timeOff"])
        XCTAssertTrue(item(app, "Alex, 0 minutes").waitForExistence(timeout: 10))
        let before = app.buttons["Month before"]
        reach(app, before)
        before.tap()
        let day = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".* 15 .*No time off\\.")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 3))
        reach(app, day)
        day.tap()
        app.buttons["Log time off"].tap()
        XCTAssertTrue(item(app, "This is over, so it counts").waitForExistence(timeout: 5))
        app.buttons["Save"].tap()
        XCTAssertTrue(item(app, "Time off logged").waitForExistence(timeout: 3))
        for _ in 0..<4 where !item(app, "Alex, 14 hours").exists { app.swipeDown() }
        XCTAssertTrue(item(app, "Alex, 14 hours").exists, "the bar counts it")
    }

    func testANotThenCanBeChangedOrRemoved() {
        let app = launch("declined", ["-startTab", "timeOff"])
        let card = item(app, "Sam said not then")
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        app.buttons["Change it"].tap()
        // The same time is never asked for twice; a new one is.
        XCTAssertTrue(item(app, "To ask again, change the day or the time.").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Ask"].exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Afternoon'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Ask"].waitForExistence(timeout: 5), "a new time asks again")
        app.buttons["Cancel"].tap()
        let remove = app.buttons["Remove"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(app.buttons["Change it"].waitForNonExistence(timeout: 3))
    }

    func testTimeNobodyAnsweredIsConfirmedAfterwards() {
        let app = launch("passed", ["-startTab", "timeOff"])
        let card = item(app, "Did this happen?")
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        app.buttons["It happened"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 3))
        app.buttons["Undo"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        app.buttons["It didn't"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 3))
    }
}
