import XCTest

/// "For the health visitor" (`docs/planning/16-health-visitor-summary.md`, Parent A's choices C, A, A
/// and A of 28 Nov 2026): the Graphs tab's tile opens the summary; 7 days and 14 days change the span;
/// From a date shows the date picker; the share button offers the PDF (Feeding Dev, simulator only).
/// Run with the FeedingDevAudit scheme: `-only-testing:FeedingDevUITests/VisitSummaryFlowTests`.
@MainActor
final class VisitSummaryFlowTests: XCTestCase {
    /// These tests load made-up data: never on a real phone, where the data is a family's own.
    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only: this test replaces the app's data.")
        #endif
        continueAfterFailure = false
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES", "-sampleWeek", "30", "-speechSilent", "YES",
                               "-setup.disclaimerSeen", "YES", "-setup.inviteOffered", "YES",
                               "-setup.permissionsAsked", "YES", "-setup.feedingStyle", "breastAndBottle"] + extra
        app.launch()
        return app
    }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTheTileOpensTheSummaryAndTheSwitchChangesTheSpan() {
        let app = launch(["-startTab", "graphs"])
        let open = any(app, "visitTileOpen")
        XCTAssertTrue(open.waitForExistence(timeout: 8), "the tile is on the Graphs tab")
        for _ in 0..<4 where !open.isHittable { app.swipeUp() }
        keep(app, "Graphs with the tile")
        open.tap()

        let span = any(app, "visitSpan")
        XCTAssertTrue(span.waitForExistence(timeout: 3), "the tile opens the summary")
        XCTAssertTrue(span.label.hasSuffix(" · 7 days"), span.label)
        XCTAssertTrue(any(app, "visitBlock-feeds").exists, "the feeds' averages")
        XCTAssertTrue(any(app, "visitBlock-nappies").exists, "the nappies' averages")
        keep(app, "The summary, 7 days")

        app.buttons["14 days"].tap()
        XCTAssertTrue(span.label.hasSuffix(" · 14 days"), span.label)
        for _ in 0..<3 { app.swipeUp() }
        XCTAssertTrue(any(app, "visitTable").exists, "the day-by-day table")
        keep(app, "The summary, 14 days, the table")
        for _ in 0..<6 { app.swipeDown() }

        app.buttons["From a date"].tap()
        XCTAssertTrue(any(app, "visitFirstDay").waitForExistence(timeout: 3), "From a date shows the date picker")
        keep(app, "From a date")
        app.buttons["7 days"].tap()
        XCTAssertFalse(any(app, "visitFirstDay").exists)
    }

    /// A first day picked 10 days ago: the summary runs from it to yesterday, 10 days (Codex review, 9).
    func testAPickedFirstDayStartsTheSpan() throws {
        let london = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = london
        let tenBack = try XCTUnwrap(calendar.date(byAdding: .day, value: -10, to: Date()))
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = london
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let app = launch(["-openScreen", "visit", "-visit.range", "fromDate", "-visit.from", formatter.string(from: tenBack)])
        let span = any(app, "visitSpan")
        XCTAssertTrue(span.waitForExistence(timeout: 8))
        XCTAssertTrue(span.label.hasSuffix(" · 10 days"), span.label)
        XCTAssertTrue(any(app, "visitFirstDay").exists, "the date picker shows the day")
        keep(app, "From a picked day")
    }

    func testTheShareButtonOffersThePDF() {
        let app = launch(["-openScreen", "visit"])
        let share = any(app, "visitShare")
        XCTAssertTrue(share.waitForExistence(timeout: 8), "the share button is at the top")
        share.tap()
        // The share sheet names the file: "Baby, 21 to 27 Nov 2026.pdf" or its type.
        // (Not the button itself, whose label is "Share as a PDF".)
        let sheet = app.descendants(matching: .any)
            .matching(NSPredicate(format: "(label CONTAINS[c] '.pdf' OR label CONTAINS[c] 'PDF Document') AND identifier != 'visitShare'"))
            .firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "the share sheet offers the PDF")
        keep(app, "The share sheet")
    }
}
