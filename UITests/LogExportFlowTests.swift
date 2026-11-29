import XCTest

/// The whole log as a spreadsheet (`docs/planning/17-whole-log-export.md`, Parent A's choices A, A
/// and A of 28 Nov 2026): History's share button offers the CSV file (Feeding Dev, simulator only).
/// Run with the FeedingDevAudit scheme: `-only-testing:FeedingDevUITests/LogExportFlowTests`.
@MainActor
final class LogExportFlowTests: XCTestCase {
    /// These tests load made-up data: never on a real phone, where the data is a family's own.
    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only: this test replaces the app's data.")
        #endif
        continueAfterFailure = false
    }

    func testHistorysShareButtonOffersTheSpreadsheet() {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES", "-speechSilent", "YES",
                               "-setup.disclaimerSeen", "YES", "-setup.inviteOffered", "YES",
                               "-setup.permissionsAsked", "YES", "-setup.feedingStyle", "breastAndBottle", "-startTab", "history"]
        app.launch()
        let share = app.descendants(matching: .any)["logExport"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 8), "History has the share button")
        XCTAssertEqual(share.label, "Export the whole log as a spreadsheet")
        share.tap()
        // The share sheet shows the file's title (the file itself is made when an app takes it).
        let sheet = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'The whole log, as a spreadsheet' AND identifier != 'logExport'"))
            .firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "the share sheet offers the spreadsheet")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "The share sheet"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
