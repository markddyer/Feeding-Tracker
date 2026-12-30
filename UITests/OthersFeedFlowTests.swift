import XCTest

/// Logging a feed for the other parent as for yourself (`docs/planning/27-the-other-parents-feed.md`):
/// their running feed has the same buttons, Finish asks the details here, and Start feed starts one
/// for them, on a made-up day (Feeding Dev, simulator only). Run with the FeedingDevAudit scheme:
/// `-only-testing:FeedingDevUITests/OthersFeedFlowTests`.
@MainActor
final class OthersFeedFlowTests: XCTestCase {
    /// These tests load made-up data: never on a real phone, where the data is a family's own.
    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only: this test replaces the app's data.")
        #endif
        continueAfterFailure = false
    }

    private func launch(style: String = "breastAndBottle", _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES", "-setup.disclaimerSeen", "YES",
                               "-setup.inviteOffered", "YES", "-setup.permissionsAsked", "YES",
                               "-setup.feedingStyle", style, "-look.setting", "alwaysDay", "-speechSilent", "YES"] + extra
        app.launch()
        return app
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Sam's feed on this phone: a side, a bottle with its made-up amount, then "Finish for Sam"
    /// asks what was left, and Save keeps it.
    func testTheOtherParentsFeedTakesTheSameButtons() {
        let app = launch(["-sampleFeedInProgress", "other"])
        let finish = app.buttons["Finish for Sam"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        for button in ["Left", "Right", "Bottle", "Pumping", "Stop and discard this feed"] {
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", button)).firstMatch.exists, button)
        }
        keep(app, "the other parent's feed, with its buttons")

        app.buttons["Bottle"].tap()
        let formula = app.buttons["Formula"]
        XCTAssertTrue(formula.waitForExistence(timeout: 3))
        formula.tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 3))
        wheel.adjust(toPickerWheelValue: "120 ml")
        app.buttons["startAmountConfirm"].tap()

        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        finish.tap()
        XCTAssertTrue(app.buttons["allGone"].waitForExistence(timeout: 5), "Finish asks here: any left in the bottle?")
        keep(app, "Finish for Sam asks what was left")
        app.buttons["someLeft"].tap()
                let left = app.pickerWheels.firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 3))
        left.adjust(toPickerWheelValue: "30 ml")
        let save = app.buttons["Save: 30 millilitres left, 90 taken"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 3), "saved, so not asked again")
        XCTAssertFalse(app.buttons["allGone"].exists)
    }

    /// The offer to add the details of a feed the other parent finished stays open after the first
    /// one, for the other side or a bottle, until Done.
    func testTheOfferStaysOpenAfterTheFirstSide() {
        let app = launch(["-sampleFeedInProgress", "finishedForMe"])
        let left = app.buttons["Add the left side"]
        XCTAssertTrue(left.waitForExistence(timeout: 10))
        left.tap()
        XCTAssertTrue(left.waitForNonExistence(timeout: 3))
        let right = app.buttons["Add the right side"]
        XCTAssertTrue(right.waitForExistence(timeout: 3), "the panel stays for the other side")
        keep(app, "the offer after its first side")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(right.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Start feed"].waitForExistence(timeout: 3))
    }

    /// Stop names whose feed it would remove, and Remove removes it.
    func testStopAsksAboutTheOtherParentsFeed() {
        let app = launch(["-sampleFeedInProgress", "other"])
        let stop = app.buttons["Stop and discard this feed"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        stop.tap()
        XCTAssertTrue(app.staticTexts["Remove Sam's feed?"].waitForExistence(timeout: 3))
        app.buttons["Remove feed"].tap()
        XCTAssertTrue(app.buttons["Start feed"].waitForExistence(timeout: 5))
    }

    /// Start feed, For Sam, Formula: the wheel says whose feed it is, and it then runs as Sam's.
    private func startsFormulaForSam(style: String) {
        let app = launch(style: style)
        let start = app.buttons["Start feed"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        let forSam = app.buttons["For Sam"]
        XCTAssertTrue(forSam.waitForExistence(timeout: 3))
        forSam.tap()
        XCTAssertTrue(app.buttons["Just finished"].waitForNonExistence(timeout: 3), "Sam's own list is open")
        // The suggested side's button also says "Next".
        let left = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Left breast'")).firstMatch
        XCTAssertTrue(left.exists, "Sam's sides, on any phone")
        keep(app, "Start feed for Sam, \(style)")
        // The list under "For Sam" is open over the first one, which has a Formula of its own.
        let formulas = app.buttons.matching(identifier: "Formula").allElementsBoundByIndex.filter(\.isHittable)
        XCTAssertFalse(formulas.isEmpty)
        formulas.last?.tap()
        XCTAssertTrue(app.staticTexts["Sam's feed"].waitForExistence(timeout: 3), "the wheel says whose feed it is")
        keep(app, "the made-up wheel for Sam's feed, \(style)")
        app.buttons["startAmountConfirm"].tap()
        XCTAssertTrue(app.buttons["Finish for Sam"].waitForExistence(timeout: 5), "it runs as Sam's feed")
        keep(app, "a feed started for Sam, \(style)")
    }

    func testStartAFeedForTheOtherParent() {
        startsFormulaForSam(style: "breastAndBottle")
    }

    /// The same from a bottle-only phone, which has no sides of its own.
    func testStartAFeedForTheOtherParentFromABottleOnlyPhone() {
        startsFormulaForSam(style: "bottleOnly")
    }
}
