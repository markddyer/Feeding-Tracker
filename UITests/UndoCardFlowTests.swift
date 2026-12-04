import XCTest

/// The Undo card ("who does what", design DD5 and DD7; task DT2): after a quick log on Home the
/// card shows at the top with who did it; one tap swaps it to the other parent; × closes it at
/// once; a poo's details panel carries the same swap, and the poo's card comes only once the
/// panel closes (Feeding Dev, simulator only). Run with the FeedingDevAudit scheme:
/// `-only-testing:FeedingDevUITests/UndoCardFlowTests`.
@MainActor
final class UndoCardFlowTests: XCTestCase {
    /// These tests change the app's data: never on a real phone, where it is a family's own.
    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only: this test logs entries.")
        #endif
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES",
                               "-setup.disclaimerSeen", "YES", "-setup.inviteOffered", "YES",
                               "-setup.permissionsAsked", "YES", "-setup.feedingStyle", "breastAndBottle"]
        app.launch()
        return app
    }

    func testAWeeShowsTheCardTheSwapChangesWhoDidItAndCloseShutsIt() {
        let app = launch()
        let wee = app.buttons["Log wee"]
        XCTAssertTrue(wee.waitForExistence(timeout: 5))
        wee.tap()

        XCTAssertTrue(app.staticTexts["Wee logged"].waitForExistence(timeout: 3))
        let swap = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Done by'")).firstMatch
        XCTAssertTrue(swap.waitForExistence(timeout: 3))
        let before = swap.label
        XCTAssertTrue(before.contains("Double-tap to change to"), "two parents, so the swap is offered: \(before)")
        swap.tap()
        let changed = NSPredicate(format: "label BEGINSWITH 'Done by' AND label != %@", before)
        XCTAssertTrue(app.buttons.matching(changed).firstMatch.waitForExistence(timeout: 3), "the swap gave it to the other parent")

        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["Wee logged"].waitForNonExistence(timeout: 2), "× closes the card at once")
    }

    /// A poo's Undo card waits for its details panel to close, so its 10 seconds start once the
    /// nappy is fully logged, and it says the details (the user's ask, 24 Nov 2026).
    func testAPoosCardComesOnceItsDetailsAreIn() {
        let app = launch()
        let poo = app.buttons["Log poo"]
        XCTAssertTrue(poo.waitForExistence(timeout: 5))
        poo.tap()
        XCTAssertTrue(app.buttons["Undo: remove this nappy"].waitForExistence(timeout: 3), "the details panel opened")
        let card = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Poo logged'")).firstMatch
        XCTAssertFalse(card.exists, "no card counting down behind the panel")

        // Longer than the card's 10 seconds: the card must still come, with its full time.
        sleep(11)
        app.buttons["Brown"].tap()
        app.buttons["Loose"].tap()
        XCTAssertTrue(app.buttons["Undo: remove this nappy"].waitForNonExistence(timeout: 3), "the panel closes by itself")
        XCTAssertTrue(card.waitForExistence(timeout: 3), "the card comes now")
        XCTAssertEqual(card.label, "Poo logged · brown, loose")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Done by'")).firstMatch.exists)
    }

    /// Undo in the panel removes the nappy, and no card follows.
    func testUndoInThePanelLeavesNoCard() {
        let app = launch()
        let both = app.buttons["Log wee and poo"]
        XCTAssertTrue(both.waitForExistence(timeout: 5))
        both.tap()
        let undo = app.buttons["Undo: remove this nappy"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 3))
        sleep(1)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Wee and poo logged'")).firstMatch.exists)
    }

    /// Change time's "10 min earlier" moves the nappy 10 minutes before the time logged, and no
    /// more (Parent A, 2 Dec 2026: a wee and poo logged at about 17:25 was found at 13:25, beside
    /// the other parent's 13:20 and hidden as one nappy logged on both phones).
    func testChangeTimeTenMinutesEarlierMovesItTenMinutes() throws {
        let app = launch()
        let both = app.buttons["Log wee and poo"]
        XCTAssertTrue(both.waitForExistence(timeout: 5))
        both.tap()
        XCTAssertTrue(app.buttons["Undo: remove this nappy"].waitForExistence(timeout: 3), "the details panel opened")
        app.buttons["Brown"].tap()
        app.buttons["Loose"].tap()
        let change = app.buttons["Change time"]
        XCTAssertTrue(change.waitForExistence(timeout: 4), "the card comes with Change time")
        sleep(1) // a tap while the card slides in can be lost (1 run in 6, 2 Dec 2026)
        change.tap()

        let logged = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Logged at '")).firstMatch
        XCTAssertTrue(logged.waitForExistence(timeout: 3), "the Change time panel opened")
        let style = Date.FormatStyle(date: .omitted, time: .shortened)
        let at = try style.parseStrategy.parse(String(logged.label.dropFirst("Logged at ".count)))
        let expected = at.addingTimeInterval(-600).formatted(style)
        app.buttons["10 minutes earlier"].tap()
        XCTAssertTrue(logged.waitForNonExistence(timeout: 3), "the panel closes")

        app.tabBars.buttons["History"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", expected + ":")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the nappy is at \(expected) in History")
        XCTAssertTrue(row.label.lowercased().contains("wee and poo"), "the entry at \(expected) is the nappy: \(row.label)")
    }

    /// The wheel's hours turned back 2 hours: Save names the new time, and it asks "Move it to …?"
    /// before saving; Cancel keeps the panel, "Move it" saves (Parent A's choice C, 2 Dec 2026).
    func testAnHourOrMoreOnTheWheelAsksFirst() throws {
        let app = XCUIApplication()
        // A 24-hour clock, so the hour wheel reads 0 to 23 on any simulator.
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES",
                               "-setup.disclaimerSeen", "YES", "-setup.inviteOffered", "YES",
                               "-setup.permissionsAsked", "YES", "-setup.feedingStyle", "breastAndBottle",
                               "-AppleLocale", "en_GB", "-AppleLanguages", "(en-GB)"]
        app.launch()
        let wee = app.buttons["Log wee"]
        XCTAssertTrue(wee.waitForExistence(timeout: 5))
        wee.tap()
        let change = app.buttons["Change time"]
        XCTAssertTrue(change.waitForExistence(timeout: 4))
        change.tap()

        let hours = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(hours.waitForExistence(timeout: 3), "the wheel is there")
        let hourText = (hours.value as? String ?? "").prefix { $0.isNumber }
        let hour = try XCTUnwrap(Int(hourText), "the hour wheel reads \(String(describing: hours.value))")
        // Two hours back, across midnight too: before 02:00 it is yesterday's clock (3 Dec 2026).
        hours.adjust(toPickerWheelValue: String(format: "%02d", (hour + 22) % 24))

        let save = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Save · '")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        // Once the wheel has stopped, Save names how far it moves.
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '2h 00m earlier'"), object: save)
        XCTAssertEqual(XCTWaiter().wait(for: [settled], timeout: 5), .completed, "Save says how far: \(save.label)")
        sleep(2)
        XCTAssertTrue(save.label.contains("2h 00m earlier"),
                      "the wheel stays where it was left: Save read \(save.label), the wheel \(String(describing: hours.value))")
        save.tap()

        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 3),
                      "a move of 2 hours asks first; Save read \(save.label), the wheel \(String(describing: hours.value))")
        XCTAssertTrue(alert.label.hasPrefix("Move it to "), alert.label)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(save.waitForExistence(timeout: 2), "Cancel keeps the panel open")

        save.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["Move it"].tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 3), "Move it saves and closes the panel")
    }

    /// A clock later than now is yesterday's, at any hour: just after midnight, 23:50 can be
    /// chosen (the wheel used to snap back to now, 3 Dec 2026).
    func testALaterClockOnTheWheelIsYesterdays() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES",
                               "-setup.disclaimerSeen", "YES", "-setup.inviteOffered", "YES",
                               "-setup.permissionsAsked", "YES", "-setup.feedingStyle", "breastAndBottle",
                               "-AppleLocale", "en_GB", "-AppleLanguages", "(en-GB)"]
        app.launch()
        let wee = app.buttons["Log wee"]
        XCTAssertTrue(wee.waitForExistence(timeout: 5))
        wee.tap()
        let change = app.buttons["Change time"]
        XCTAssertTrue(change.waitForExistence(timeout: 4))
        change.tap()

        let hours = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(hours.waitForExistence(timeout: 3), "the wheel is there")
        let hourText = (hours.value as? String ?? "").prefix { $0.isNumber }
        let hour = try XCTUnwrap(Int(hourText), "the hour wheel reads \(String(describing: hours.value))")
        hours.adjust(toPickerWheelValue: String(format: "%02d", (hour + 1) % 24))

        let save = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Save · '")).firstMatch
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '23h 00m earlier'"), object: save)
        XCTAssertEqual(XCTWaiter().wait(for: [settled], timeout: 5), .completed,
                       "an hour later on the clock is 23 hours earlier: Save read \(save.label), the wheel \(String(describing: hours.value))")
    }

    /// The panel carries the same swap as the card (Codex 8).
    func testThePooPanelCarriesTheSwap() {
        let app = launch()
        let poo = app.buttons["Log poo"]
        XCTAssertTrue(poo.waitForExistence(timeout: 5))
        poo.tap()

        XCTAssertTrue(app.buttons["Undo: remove this nappy"].waitForExistence(timeout: 3), "the details panel opened")
        let swaps = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Done by'"))
        XCTAssertTrue(swaps.firstMatch.waitForExistence(timeout: 3))
        guard let swap = swaps.allElementsBoundByIndex.first(where: \.isHittable) else {
            return XCTFail("no swap in the panel")
        }
        let before = swap.label
        swap.tap()
        let changed = NSPredicate(format: "label BEGINSWITH 'Done by' AND label != %@", before)
        XCTAssertTrue(app.buttons.matching(changed).firstMatch.waitForExistence(timeout: 3), "the swap works in the panel")
    }
}
