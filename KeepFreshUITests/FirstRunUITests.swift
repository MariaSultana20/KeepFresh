import XCTest

/// What a new install shows once: the welcome screen.
final class FirstRunUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testWelcomeShowsFirstAndContinueOpensHome() {
        app = .launchKeepFresh(seed: .empty, extraArguments: ["-uiTestFirstRun"])

        XCTAssertTrue(app.staticTexts["Welcome to KeepFresh"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.firstMatch.exists, "The tabs come after the welcome")
        app.buttons["welcome.continue"].tap()

        app.tabBars.firstMatch.waitToExist()
        XCTAssertTrue(app.tabButton("Home").isSelected)
        XCTAssertFalse(app.staticTexts["Welcome to KeepFresh"].exists)
    }

    func testWelcomeIsSkippedOnceSeen() {
        app = .launchKeepFresh(seed: .empty)

        app.tabBars.firstMatch.waitToExist()
        XCTAssertFalse(app.staticTexts["Welcome to KeepFresh"].exists)
    }
}
