import XCTest

/// Start feed asks when first: Now, Just finished or Earlier, and Pumping sits beside it (the
/// user's choice, 24 Nov 2026); "Now" is the side or the milk (`22-milk-type-at-start.md`, 3 Dec
/// 2026). A tap outside the list starts nothing (Feeding Dev, simulator
/// only). Run with the FeedingDevAudit scheme:
/// `-only-testing:FeedingDevUITests/StartFeedMenuFlowTests`.
@MainActor
final class StartFeedMenuFlowTests: XCTestCase {
    /// These tests load made-up data: never on a real phone, where the data is a family's own.
    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only: this test replaces the app's data.")
        #endif
    }

    private func launch(style: String = "breastAndBottle", look: String = "alwaysDay") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES",
                               "-setup.disclaimerSeen", "YES", "-setup.inviteOffered", "YES",
                               "-setup.permissionsAsked", "YES", "-setup.feedingStyle", style,
                               "-look.setting", look]
        app.launch()
        return app
    }

    private func openStart(_ app: XCUIApplication) {
        let start = app.buttons["Start feed"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The list asks what the feed is (`22-milk-type-at-start.md`, MT1 A): Left breast and Right
    /// breast, "next" on one of them, then the milks; a side starts the feed on that side.
    func testASideStartsTheFeedOnThatSide() {
        let app = launch()
        keep(app, "home")
        openStart(app)
        let left = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Left breast'")).firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 3), "the list asks what the feed is")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Right breast'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["Expressed milk"].exists)
        XCTAssertTrue(app.buttons["Formula"].exists)
        XCTAssertTrue(app.buttons["Just finished"].exists)
        XCTAssertTrue(app.buttons["Earlier"].exists)
        XCTAssertFalse(app.buttons["Now"].exists, "no start with nothing chosen")
        let sides = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Left breast' OR label BEGINSWITH 'Right breast'"))
        let labels = sides.allElementsBoundByIndex.map { "\($0.label)|\($0.value as? String ?? "")" }
        XCTAssertEqual(labels.filter { $0.localizedCaseInsensitiveContains("next") }.count, 1,
                       "one side is marked next: \(labels)")
        keep(app, "list")
        left.tap()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 3), "a feed runs")
        let leftSide = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Left'")).firstMatch
        XCTAssertTrue(leftSide.waitForExistence(timeout: 3))
        XCTAssertTrue(leftSide.isSelected, "on the left from the start")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Right'")).firstMatch.isSelected)
    }

    /// A milk on a breast-and-bottle phone asks the made-up amount first, as on a bottle-only phone.
    func testAMilkAsksItsAmountFirst() {
        let app = launch()
        openStart(app)
        let formula = app.buttons["Formula"]
        XCTAssertTrue(formula.waitForExistence(timeout: 3))
        formula.tap()
        XCTAssertTrue(app.staticTexts["How much formula made up?"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Finish"].exists, "nothing runs before the amount")
        app.buttons["startAmountConfirm"].tap()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 3), "a bottle feed runs")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'made up'")).firstMatch
            .waitForExistence(timeout: 3), "with its amount")
    }

    func testATapOutsideStartsNothing() {
        let app = launch()
        openStart(app)
        XCTAssertTrue(app.buttons["Formula"].waitForExistence(timeout: 3))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertTrue(app.buttons["Formula"].waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Finish"].exists, "no feed started")
        XCTAssertTrue(app.buttons["Start feed"].exists)
    }

    func testJustFinishedLogsAPastFeed() {
        let app = launch()
        openStart(app)
        let justFinished = app.buttons["Just finished"]
        XCTAssertTrue(justFinished.waitForExistence(timeout: 3))
        justFinished.tap()
        let twenty = app.buttons["Started about 20 min ago"]
        XCTAssertTrue(twenty.waitForExistence(timeout: 3))
        keep(app, "just finished")
        twenty.tap()
        // The details panel, and no feed left running.
        XCTAssertTrue(app.staticTexts["Add to this feed"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Feed logged"].exists, "the Undo bar")
        XCTAssertFalse(app.buttons["Finish"].exists)
    }

    func testEarlierOpensTheForm() {
        let app = launch()
        openStart(app)
        let earlier = app.buttons["Earlier"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 3))
        earlier.tap()
        XCTAssertTrue(app.staticTexts["Earlier feed"].waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Start feed"].waitForExistence(timeout: 3))
    }

    /// Pumping is a menu now (`20-live-pumping.md`): "Earlier pump…" opens the form.
    func testPumpingOpensItsForm() {
        let app = launch()
        let pumping = app.buttons["Pumping"]
        XCTAssertTrue(pumping.waitForExistence(timeout: 8))
        pumping.tap()
        let earlier = app.buttons["Earlier pump…"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 3))
        earlier.tap()
        XCTAssertTrue(app.staticTexts["Earlier pump"].waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()
    }

    /// On a bottle-only phone the milks are the "Now" answers; the made-up wheel follows, and the
    /// bottle starts at its Start (`21-made-up-at-start.md`, MU1 B).
    func testABottleOnlyPhoneStartsABottleAfterItsAmount() {
        let app = launch(style: "bottleOnly", look: "alwaysNight")
        openStart(app)
        let formula = app.buttons["Formula"]
        XCTAssertTrue(formula.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Expressed milk"].exists)
        XCTAssertTrue(app.buttons["Just finished"].exists)
        XCTAssertTrue(app.buttons["Earlier"].exists)
        keep(app, "bottle-only list at night")
        formula.tap()
        let start = app.buttons["startAmountConfirm"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Finish"].exists, "nothing runs before the amount")
        start.tap()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 3), "a bottle feed runs")
    }
}
