import XCTest

/// A tap on a button beside a bottle or pump wheel presses that button and leaves the wheel as it
/// was. On 2 Dec 2026 Change time's wheel, cut to a smaller frame, still took touches over its
/// full height: a tap on "10 min earlier" turned its hidden hours and moved a nappy 4 hours
/// (`TODOS.md`, build 21). Each test taps the edge of a button nearest a wheel, where a hidden
/// part of the wheel would be (Feeding Dev, simulator only). Run with the FeedingDevAudit scheme:
/// `-only-testing:FeedingDevUITests/WheelTapFlowTests`.
@MainActor
final class WheelTapFlowTests: XCTestCase {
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
                               "-look.setting", "alwaysDay", "-speechSilent", "YES"] + extra
        app.launch()
        return app
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Taps a point a few points inside an element's edge: `top` for the edge nearest a wheel
    /// above it, else the bottom edge (a wheel below it).
    private func tapNear(_ element: XCUIElement, top: Bool, inset: CGFloat = 6) {
        let height = element.frame.height
        let dy = top ? inset / height : 1 - inset / height
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy)).tap()
    }

    /// Formula, a wheel at 120 ml, and Start, tapped at its top edge: the feed starts with 120 ml.
    private func startFormula(_ app: XCUIApplication, at amount: String) {
        let start = app.buttons["Start feed"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let formula = app.buttons["Formula"]
        XCTAssertTrue(formula.waitForExistence(timeout: 3))
        formula.tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 3))
        wheel.adjust(toPickerWheelValue: amount)
        sleep(1)
    }

    func testStartAtItsTopEdgeStartsWithTheWheelsAmount() {
        let app = launch(style: "bottleOnly")
        startFormula(app, at: "120 ml")
        let confirm = app.buttons["startAmountConfirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        XCTAssertEqual(confirm.label, "Start, 120 millilitres made up")
        keep(app, "the made-up wheel above Start")
        tapNear(confirm, top: true)
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 3), "the tap pressed Start")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '120 ml made up'")).firstMatch
            .waitForExistence(timeout: 3), "the wheel stayed at 120 ml")
    }

    /// Cancel, tapped at its top edge, starts nothing.
    func testCancelAtItsTopEdgeStartsNothing() {
        let app = launch(style: "bottleOnly")
        startFormula(app, at: "120 ml")
        let cancel = app.buttons["startAmountCancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        tapNear(cancel, top: true)
        XCTAssertTrue(app.buttons["Start feed"].waitForExistence(timeout: 3), "the tap pressed Cancel")
        XCTAssertFalse(app.buttons["Finish"].exists, "no feed started")
    }

    /// After Finish: Some left opens "How much left?"; Save at its top edge saves what the wheel
    /// shows, and the "Made up" row at its foot (above the wheel) goes back.
    func testSomeLeftsButtonsBesideTheWheel() {
        let app = launch(style: "bottleOnly")
        startFormula(app, at: "120 ml")
        app.buttons["startAmountConfirm"].tap()
        let finish = app.buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        finish.tap()
        let someLeft = app.buttons["someLeft"]
        XCTAssertTrue(someLeft.waitForExistence(timeout: 3))
        someLeft.tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 3))
        wheel.adjust(toPickerWheelValue: "30 ml")
        sleep(1)

        // The "Made up" row sits above the wheel: its foot goes back to the made-up wheel.
        let madeUp = app.buttons["Made up, 120 millilitres"]
        XCTAssertTrue(madeUp.exists)
        keep(app, "the left wheel between Made up and Save")
        tapNear(madeUp, top: false)
        XCTAssertTrue(app.buttons["madeUpNext"].waitForExistence(timeout: 3), "the tap pressed the Made up row")
        app.buttons["madeUpNext"].tap()
        XCTAssertTrue(someLeft.waitForExistence(timeout: 3))
        someLeft.tap()
        XCTAssertTrue(wheel.waitForExistence(timeout: 3))
        wheel.adjust(toPickerWheelValue: "30 ml")
        sleep(1)

        let save = app.buttons["leftSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        XCTAssertEqual(save.label, "Save: 30 millilitres left, 90 taken")
        tapNear(save, top: true)
        XCTAssertTrue(app.buttons["Start feed"].waitForExistence(timeout: 3), "the tap pressed Save")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '90 of 120 ml'")).firstMatch
            .waitForExistence(timeout: 3), "90 of 120 ml, as the wheel showed")
    }

    /// The feed's form: the bottle's row above its wheel and "Add how much was made up" under it
    /// each take their own taps at the edge nearest the wheel.
    func testTheFormsButtonsBesideTheWheel() {
        let app = launch(style: "breastAndBottle", ["-openScreen", "editLastFeed"])
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Formula' OR label BEGINSWITH 'Expressed'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the last feed has a bottle")
        row.tap()
        let wheels = app.pickerWheels
        XCTAssertTrue(wheels.firstMatch.waitForExistence(timeout: 3))
        XCTAssertEqual(wheels.count, 1, "one wheel: the amount taken")
        let before = wheels.firstMatch.value as? String
        let addMadeUp = app.buttons["addMadeUp"]
        XCTAssertTrue(addMadeUp.waitForExistence(timeout: 3))
        for _ in 0..<3 where !addMadeUp.isHittable { app.swipeUp() }
        keep(app, "the form's wheel between its row and Add how much was made up")
        tapNear(addMadeUp, top: true)
        XCTAssertTrue(app.pickerWheels.element(boundBy: 1).waitForExistence(timeout: 3), "the tap pressed Add: Made up and Left")
        XCTAssertNotNil(before)

        // The row's foot, just above the wheels, closes them.
        tapNear(row, top: false)
        XCTAssertTrue(wheels.firstMatch.waitForNonExistence(timeout: 3), "the tap pressed the row")
    }

    /// Pump: two wheels side by side, each keeps its own amount, and Save at its top edge saves both.
    func testPumpWheelsAndSave() {
        let app = launch(style: "breastAndBottle", ["-samplePumpRunning", "both"])
        let finish = app.buttons["Finish pumping"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        finish.tap()
        let wheels = app.pickerWheels
        XCTAssertTrue(wheels.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(wheels.count, 2)
        let byX = wheels.allElementsBoundByIndex.sorted { $0.frame.minX < $1.frame.minX }
        byX[0].adjust(toPickerWheelValue: "60 ml")
        byX[1].adjust(toPickerWheelValue: "80 ml")
        sleep(1)
        let save = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Save'")).firstMatch
        XCTAssertEqual(save.label, "Save: left 60 millilitres, right 80 millilitres, 140 millilitres in all", "each wheel kept its own amount")
        keep(app, "the pump wheels above Save")
        tapNear(save, top: true)
        XCTAssertTrue(app.staticTexts["Pumped 140 ml"].waitForExistence(timeout: 5), "the tap pressed Save, with both amounts")
    }
}
