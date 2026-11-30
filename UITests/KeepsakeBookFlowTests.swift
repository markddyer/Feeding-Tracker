import XCTest

/// The keepsake book end to end on made-up firsts (`docs/planning/19-keepsake-book.md`): from the
/// Journal's "…" menu, a theme chosen, then the book made. The sample "First trip out" has a photo
/// that isn't on this phone and can't be fetched (no iCloud in the simulator): it is named, then
/// "Make it without this one" makes the rest. Run with the FeedingDevAudit scheme:
/// `-only-testing:FeedingDevUITests/KeepsakeBookFlowTests`.
@MainActor
final class KeepsakeBookFlowTests: XCTestCase {
    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only: made-up firsts.")
        #endif
    }

    func testTheBookIsMadeInTheChosenTheme() {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData", "YES", "-sampleDataFresh", "YES", "-sampleFirsts", "YES",
                               "-setup.disclaimerSeen", "YES", "-setup.inviteOffered", "YES",
                               "-setup.permissionsAsked", "YES", "-setup.feedingStyle", "breastAndBottle",
                               "-journal.bookTheme", "plain", "-startTab", "journal"]
        app.launch()
        let more = app.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        let menuItem = app.buttons["Make a keepsake book"]
        XCTAssertTrue(menuItem.waitForExistence(timeout: 5))
        menuItem.tap()

        XCTAssertTrue(app.staticTexts["One page for each first"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.otherElements["The front page, in Plain"].exists || app.images["The front page, in Plain"].exists
                      || app.descendants(matching: .any)["The front page, in Plain"].exists)
        let garden = app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Garden'")).firstMatch
        XCTAssertTrue(garden.waitForExistence(timeout: 5))
        garden.tap()
        XCTAssertTrue(app.descendants(matching: .any)["The front page, in Garden"].waitForExistence(timeout: 5))
        XCTAssertTrue(garden.isSelected)

        let make = app.buttons["Make the book"]
        make.tap()
        XCTAssertTrue(app.staticTexts["A photo couldn't be fetched"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["· First trip out"].exists)
        app.buttons["Make it without this one"].tap()
        XCTAssertTrue(app.buttons["Save the file"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["The book is ready"].exists)

        // Another theme: the book made in the old one goes, so the file always matches.
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'By the sea'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Make the book"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save the file"].exists)
    }
}
