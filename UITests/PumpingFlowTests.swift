import XCTest

/// Live pumping (`docs/planning/20-live-pumping.md`): Pumping asks Left, Right or Both and starts
/// the pump; the card changes side, finishes with each side's amount or discards it; "Earlier
/// pump…" opens the form ending now. Run with the FeedingDevAudit scheme:
/// `-only-testing:FeedingDevUITests/PumpingFlowTests`.
@MainActor
final class PumpingFlowTests: XCTestCase {
    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only: made-up data.")
        #endif
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES", "-setup.disclaimerSeen", "YES",
                               "-setup.inviteOffered", "YES", "-setup.permissionsAsked", "YES",
                               "-setup.feedingStyle", "breastAndBottle", "-look.setting", "alwaysDay", "-speechSilent", "YES"] + extra
        app.launch()
        return app
    }

    private func openPumping(_ app: XCUIApplication) {
        let pumping = app.buttons["Pumping"]
        XCTAssertTrue(pumping.waitForExistence(timeout: 10))
        pumping.tap()
    }

    /// Both: the card shows the pump running; Right changes the side; Finish asks the right side's
    /// amount only, and Save ends it.
    func testAPumpStartsChangesSideAndFinishes() {
        let app = launch()
        openPumping(app)
        let both = app.buttons["Both"]
        XCTAssertTrue(both.waitForExistence(timeout: 5))
        both.tap()

        let finish = app.buttons["Finish pumping"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "the card shows the running pump")
        XCTAssertTrue(app.buttons["Both"].isSelected)
        app.buttons["Right"].tap()
        XCTAssertTrue(app.buttons["Right"].waitForSelection(), "the side changes")

        finish.tap()
        XCTAssertTrue(app.staticTexts["How much did you pump?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.pickerWheels.count, 1, "only the side used is asked")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Save'")).firstMatch.tap()
        // The wheel starts at the last pump's right side (the made-up 40 ml).
        XCTAssertTrue(app.staticTexts["Pumped 40 ml"].waitForExistence(timeout: 5), "the Undo card says what was pumped")
        XCTAssertFalse(app.buttons["Finish pumping"].exists, "the card has gone")
    }

    /// Later: finished with no amounts.
    func testLaterFinishesWithoutAmounts() {
        let app = launch(["-samplePumpRunning", "both"])
        let finish = app.buttons["Finish pumping"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        finish.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.pickerWheels.count, 2, "both sides are asked")
        // Both sides together under the wheels (Parent A, 18 Dec 2026).
        let total = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Total '")).firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 5), "the total shows under the wheels")
        app.buttons["Later"].tap()
        XCTAssertTrue(app.staticTexts["Pumping finished"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Finish pumping"].exists)
    }

    /// An amount typed in the form of a pump still running ends it (30 Dec 2026): it stayed on Home
    /// before, where "Later" or Stop · discard took the amount away.
    func testAnAmountInTheFormEndsARunningPump() {
        let app = launch(["-samplePumpRunning", "both", "-home.open.recent", "YES"])
        XCTAssertTrue(app.buttons["Finish pumping"].waitForExistence(timeout: 10))
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'umping' AND label CONTAINS 'running'")).firstMatch
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.exists, "the running pump is in Recent")
        row.tap()
        let finished = app.switches["Finished"]
        XCTAssertTrue(finished.waitForExistence(timeout: 5))
        XCTAssertEqual(finished.value as? String, "0")
        let more = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Increment'")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        more.tap()
        XCTAssertEqual(finished.value as? String, "1", "an amount means the pump is over")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Finish pumping"].waitForNonExistence(timeout: 5), "the card has gone")
        let logged = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Pumped 20 ml'")).firstMatch
        XCTAssertTrue(logged.waitForExistence(timeout: 5), "its amount is in Recent")
    }

    /// The other phone finishes the pump with "Later" while this one's Finish is open (30 Dec 2026):
    /// the sheet stays, and Save still adds the amounts. It closed with its card before.
    func testFinishStaysOpenWhenThePumpEndsElsewhere() {
        let app = launch(["-samplePumpRunning", "both", "-sampleElsewhere", "pumpLater"])
        let finish = app.buttons["Finish pumping"]
        XCTAssertTrue(finish.waitForExistence(timeout: 6))
        finish.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 3))
        RunLoop.current.run(until: Date().addingTimeInterval(10))
        XCTAssertEqual(app.pickerWheels.count, 2, "still asking")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Save'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Pumped '")).firstMatch
            .waitForExistence(timeout: 5), "the amounts are saved")
        XCTAssertFalse(app.buttons["Finish pumping"].exists)
    }

    /// The other phone finishes it with a left amount only: the right wheel stays for this one's.
    func testFinishAsksTheSideTheOtherPhoneLeftOut() {
        let app = launch(["-samplePumpRunning", "both", "-sampleElsewhere", "pumpLeft"])
        let finish = app.buttons["Finish pumping"]
        XCTAssertTrue(finish.waitForExistence(timeout: 6))
        finish.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 3))
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "80 ml")
        XCTAssertTrue(app.staticTexts["Left is saved: 60 ml"].waitForExistence(timeout: 14))
        XCTAssertEqual(app.pickerWheels.count, 1)
        XCTAssertTrue(app.staticTexts["Total 140 ml"].exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Save'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Pumped 140 ml"].waitForExistence(timeout: 5))
    }

    /// Finished elsewhere with its amounts: they stay, and the sheet says so.
    func testFinishSaysWhatWasLoggedElsewhere() {
        let app = launch(["-samplePumpRunning", "both", "-sampleElsewhere", "pumpAmounts"])
        let finish = app.buttons["Finish pumping"]
        XCTAssertTrue(finish.waitForExistence(timeout: 6))
        finish.tap()
        XCTAssertTrue(app.staticTexts["This pump has already finished: 110 ml."].waitForExistence(timeout: 14))
    }

    /// A feed starts on the other phone while "Earlier pump…" is being filled in: the form stays. It
    /// closed with the Pumping button before, and the pump was never logged.
    func testEarlierPumpStaysOpenWhenAFeedStartsElsewhere() {
        let app = launch(["-sampleElsewhere", "feedStarts"])
        openPumping(app)
        let earlier = app.buttons["Earlier pump…"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 5))
        earlier.tap()
        XCTAssertTrue(app.switches["Finished"].waitForExistence(timeout: 5))
        RunLoop.current.run(until: Date().addingTimeInterval(10))
        XCTAssertTrue(app.switches["Finished"].exists, "the form is still open")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Feeding now"].waitForExistence(timeout: 5), "the feed did start meanwhile")
    }

    /// Stop · discard asks first, then removes the pump.
    func testStopDiscardRemovesThePump() {
        let app = launch(["-samplePumpRunning", "left"])
        let stop = app.buttons["Stop and discard this pump"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        stop.tap()
        let remove = app.buttons["Remove pump"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(app.buttons["Finish pumping"].waitForNonExistence(timeout: 5))
    }

    /// "Earlier pump…" opens the form for a pump already over, ending now.
    func testEarlierPumpOpensTheFormEndingNow() {
        let app = launch()
        openPumping(app)
        let earlier = app.buttons["Earlier pump…"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 5))
        earlier.tap()
        XCTAssertTrue(app.navigationBars["Earlier pump"].waitForExistence(timeout: 5) || app.staticTexts["Earlier pump"].exists)
        XCTAssertTrue(app.switches["Finished"].exists)
        XCTAssertEqual(app.switches["Finished"].value as? String, "1")
    }

    /// A pump starts during this parent's own feed (Parent A, 15 Dec 2026): Pumping sits beside
    /// Left, Right and Bottle, and the feed keeps running under the pump's card.
    func testAPumpStartsDuringMyOwnFeed() {
        let app = launch(["-sampleFeedInProgress", "YES"])
        XCTAssertTrue(app.staticTexts["Feeding now"].waitForExistence(timeout: 10))
        openPumping(app)
        let both = app.buttons["Both"]
        XCTAssertTrue(both.waitForExistence(timeout: 5))
        both.tap()

        XCTAssertTrue(app.buttons["Finish pumping"].waitForExistence(timeout: 5), "the pump's card shows")
        XCTAssertTrue(app.staticTexts["Feeding now"].exists, "the feed still runs")
        XCTAssertTrue(app.buttons["Finish"].exists, "the feed can still be finished")
        XCTAssertTrue(app.buttons["Pumping"].exists, "Pumping stays, to finish the pump from its menu")
    }

    /// The other parent's pump shows on this phone, and Pumping sits beside "Finish for Sam".
    func testTheOtherParentsPumpShowsHere() {
        let app = launch(["-samplePumpRunning", "other", "-sampleFeedInProgress", "other"])
        XCTAssertTrue(app.staticTexts["Sam is pumping"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Finish pumping for Sam"].exists)
        XCTAssertTrue(app.buttons["Pumping"].exists, "a pump can start while the other parent feeds")
    }
}

private extension XCUIElement {
    /// Waits for the element to be selected.
    func waitForSelection(timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if isSelected { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return isSelected
    }
}
