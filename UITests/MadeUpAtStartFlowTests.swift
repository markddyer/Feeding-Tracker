import XCTest

/// The made-up amount asked before a bottle feed starts, and only "Any left in the bottle?" at
/// Finish (`docs/planning/21-made-up-at-start.md`, MU1 B and MU2 A), on a made-up day (Feeding Dev,
/// simulator only). Run with the FeedingDevAudit scheme:
/// `-only-testing:FeedingDevUITests/MadeUpAtStartFlowTests`.
@MainActor
final class MadeUpAtStartFlowTests: XCTestCase {
    /// These tests load made-up data: never on a real phone, where the data is a family's own.
    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only: this test replaces the app's data.")
        #endif
    }

    private func launch(style: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES",
                               "-setup.disclaimerSeen", "YES", "-setup.inviteOffered", "YES",
                               "-setup.permissionsAsked", "YES", "-setup.feedingStyle", style,
                               "-look.setting", "alwaysDay"] + extra
        app.launch()
        return app
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func startFormula(_ app: XCUIApplication) {
        let start = app.buttons["Start feed"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let formula = app.buttons["Formula"]
        XCTAssertTrue(formula.waitForExistence(timeout: 3))
        formula.tap()
    }

    /// Formula, the wheel, Start: the feed runs with its amount; Finish asks only "Any left?", and
    /// All gone saves it all as taken.
    func testTheAmountComesFirstAndFinishAsksWhatIsLeft() {
        let app = launch(style: "bottleOnly")
        startFormula(app)
        XCTAssertTrue(app.staticTexts["How much formula made up?"].waitForExistence(timeout: 3))
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 3))
        wheel.adjust(toPickerWheelValue: "120 ml")
        keep(app, "the made-up wheel before the start")
        let start = app.buttons["Start, 120 millilitres made up"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        let finish = app.buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 3), "the feed runs")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '120 ml made up'")).firstMatch
            .waitForExistence(timeout: 3), "the running feed shows its amount")
        finish.tap()
        let allGone = app.buttons["All gone: 120 millilitres taken"]
        XCTAssertTrue(allGone.waitForExistence(timeout: 3), "Finish starts at Any left")
        XCTAssertFalse(app.buttons["madeUpNext"].exists, "the made-up amount isn't asked again")
        keep(app, "Finish asks only what is left")
        allGone.tap()
        XCTAssertTrue(app.buttons["Start feed"].waitForExistence(timeout: 3), "the panel closes once both are in")
    }

    /// Cancel starts nothing.
    func testCancelStartsNothing() {
        let app = launch(style: "bottleOnly")
        startFormula(app)
        let cancel = app.buttons["startAmountCancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        cancel.tap()
        XCTAssertTrue(app.buttons["Start feed"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Finish"].exists, "no feed started")
    }

    /// Some left: the wheel opens, and Save stores what was taken.
    func testSomeLeftAfterAStartWithTheAmount() {
        let app = launch(style: "bottleOnly")
        startFormula(app)
        let start = app.buttons["startAmountConfirm"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        let finish = app.buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        finish.tap()
        let someLeft = app.buttons["someLeft"]
        XCTAssertTrue(someLeft.waitForExistence(timeout: 3))
        someLeft.tap()
        let save = app.buttons["leftSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        save.tap()
        XCTAssertTrue(app.buttons["Start feed"].waitForExistence(timeout: 3))
    }

    /// A bottle during a breastfeed: the milk, then its made-up wheel, then Add.
    func testABottleDuringAFeedAsksItsAmountFirst() {
        let app = launch(style: "breastAndBottle")
        let start = app.buttons["Start feed"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let left = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Left breast'")).firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 3))
        left.tap()
        let bottle = app.buttons["Bottle"]
        XCTAssertTrue(bottle.waitForExistence(timeout: 3))
        bottle.tap()
        let expressed = app.buttons["Expressed milk"]
        XCTAssertTrue(expressed.waitForExistence(timeout: 3))
        expressed.tap()
        XCTAssertTrue(app.staticTexts["How much expressed milk made up?"].waitForExistence(timeout: 3))
        keep(app, "a bottle during a feed asks its amount")
        let add = app.buttons["startAmountConfirm"]
        XCTAssertTrue(add.exists)
        add.tap()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Bottle"].exists, "one bottle while it runs")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'made up'")).firstMatch
            .waitForExistence(timeout: 3))
    }
}
