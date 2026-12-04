import XCTest

/// Settings › Night rota's "Night starts" and "Night ends" (`23-night-hours-and-night-jobs.md`, NH1 A,
/// NH2 A): a tap opens the wheel under the row, the wheel offers only the limits, a turn changes the
/// shared night hours (the look line follows), and a second tap closes it. Simulator only. Run with
/// the FeedingDevAudit scheme: `-only-testing:FeedingDevUITests/NightHoursFlowTests`.
@MainActor
final class NightHoursFlowTests: XCTestCase {
    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only.")
        #endif
        continueAfterFailure = false
    }

    func testTheNightHoursChangeFromSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES",
                               "-setup.disclaimerSeen", "YES", "-setup.inviteOffered", "YES",
                               "-setup.permissionsAsked", "YES", "-setup.feedingStyle", "breastAndBottle",
                               "-openScreen", "settings"]
        app.launch()

        let starts = row(app, "Night starts")
        for _ in 0..<8 where !starts.isHittable { app.swipeUp() }
        XCTAssertEqual(starts.label, "Night starts, 21:00")
        XCTAssertEqual(row(app, "Night ends").label, "Night ends, 07:00")
        let footer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Both phones use these hours'")).firstMatch
        XCTAssertTrue(footer.exists, "the footer says both phones use the hours")

        starts.tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5), "a tap opens the wheel")
        wheel.adjust(toPickerWheelValue: "21:30")
        XCTAssertTrue(waitForLabel(starts, "Night starts, 21:30"), "the wheel changes the night's start")
        starts.tap()
        XCTAssertTrue(waitForGone(wheel), "a second tap closes it")

        let ends = row(app, "Night ends")
        ends.tap()
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        // The latest end on offer (NH2 A; the limits themselves are checked in `NightJobsTests`).
        wheel.adjust(toPickerWheelValue: "10:00")
        XCTAssertTrue(waitForLabel(ends, "Night ends, 10:00"), "the wheel changes the night's end")
        ends.tap()
        XCTAssertTrue(waitForGone(wheel))

        // The look follows the shared hours.
        for _ in 0..<8 {
            if app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'night look from 21:30 to 10:00'")).firstMatch.exists { break }
            app.swipeDown()
        }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'night look from 21:30 to 10:00'")).firstMatch.exists,
                      "the look line reads the new hours")
    }

    private func row(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title + ",")).firstMatch
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: 5) == .completed
    }

    private func waitForGone(_ element: XCUIElement) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: 5) == .completed
    }
}
