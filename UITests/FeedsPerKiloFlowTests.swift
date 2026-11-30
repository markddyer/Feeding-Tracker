import XCTest

/// Feeds per kilo, finished bottles and the growth chart (`docs/planning/18-feeds-per-kilo.md`) on a
/// made-up day (Feeding Dev, simulator only). Run with the FeedingDevAudit scheme:
/// `-only-testing:FeedingDevUITests/FeedsPerKiloFlowTests`.
@MainActor
final class FeedsPerKiloFlowTests: XCTestCase {
    /// These tests load made-up data: never on a real phone, where the data is a family's own.
    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only: this test replaces the app's data.")
        #endif
        continueAfterFailure = false
    }

    private func launch(_ extra: [String], style: String = "breastAndBottle") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES", "-speechSilent", "YES",
                               "-setup.disclaimerSeen", "YES", "-setup.inviteOffered", "YES",
                               "-setup.permissionsAsked", "YES", "-setup.feedingStyle", style] + extra
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// FP5: made up, then "Some left" and how much: the amount taken is the difference, and History
    /// shows "taken of made up".
    func testSomeLeftSavesTheDifference() {
        let app = launch(["-sampleFeedInProgress", "finishedForMe"], style: "bottleOnly")
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        wheel.adjust(toPickerWheelValue: "120 ml")
        app.buttons["120 millilitres made up. Next"].tap()
        let someLeft = app.buttons["someLeft"]
        XCTAssertTrue(someLeft.waitForExistence(timeout: 3))
        shot(app, "Any left in the bottle?")
        someLeft.tap()
        let left = app.pickerWheels.firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 3))
        left.adjust(toPickerWheelValue: "30 ml")
        let save = app.buttons["Save: 30 millilitres left, 90 taken"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        shot(app, "How much left?")
        save.tap()
        XCTAssertTrue(app.buttons["Start feed"].waitForExistence(timeout: 5))
        app.buttons["History"].firstMatch.tap()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '90 ml taken of 120 made up'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "History reads the bottle as taken of made up")
    }

    /// The form: "Add how much was made up", then the Made up and Left wheels; the row shows taken of made up.
    func testTheFormTakesAMadeUpAmount() {
        let app = launch(["-openScreen", "editLastFeed"])
        let row = app.buttons["Formula, 30 ml"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let add = app.buttons["addMadeUp"]
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        add.tap()
        XCTAssertTrue(app.buttons["Formula, 30 of 30 ml"].waitForExistence(timeout: 3))
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "60 ml")
        XCTAssertTrue(app.buttons["Formula, 60 of 60 ml"].waitForExistence(timeout: 3))
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "20 ml")
        XCTAssertTrue(app.buttons["Formula, 40 of 60 ml"].waitForExistence(timeout: 3))
        shot(app, "The form's two wheels")
    }

    /// FP6 B: yesterday per kilo on "Bottles through the day", with the table and the ticked guides.
    func testTheBottlesPageShowsYesterdayPerKilo() {
        let app = launch(["-sampleWeek", "YES", "-sampleMadeUp", "YES", "-sampleBabyAge", "50", "-samplePassagesTicked", "YES",
                          "-openScreen", "bottles"])
        let part = app.descendants(matching: .any)["perKilo"]
        for _ in 0..<6 where !part.isHittable { app.swipeUp() }
        XCTAssertTrue(part.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["ml per kg"].exists)
        shot(app, "Yesterday, per kilo")
        for _ in 0..<4 { app.swipeUp() }
        let finished = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Finished '")).firstMatch
        XCTAssertTrue(finished.exists, "the finished bottles")
        shot(app, "The table and the guides")
    }

    /// FP1 C, FP7 A: asked once, then the lines on the weight tile and page.
    func testTheGrowthChartIsAskedOnceThenDrawn() throws {
        let app = launch(["-sampleBabyAge", "50", "-openScreen", "graphPage", "-graphPage", "weight"])
        let girls = app.buttons["growthChart-girls"]
        // A build without the WHO data (no `Private/`, as on CI) has no lines to ask about.
        guard girls.waitForExistence(timeout: 5) else { throw XCTSkip("This build has no WHO data.") }
        XCTAssertTrue(app.buttons["growthChart-off"].exists, "and no lines")
        girls.tap()
        XCTAssertTrue(app.descendants(matching: .any)["growthLines"].waitForExistence(timeout: 5))
        XCTAssertFalse(girls.exists, "not asked again")
        // FP11: where the latest weight sits, the red book's way.
        let latest = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Latest weight: '")).firstMatch
        XCTAssertTrue(latest.exists, "the latest weight's place between the lines")
        shot(app, "The weight page with the lines")
    }
}
