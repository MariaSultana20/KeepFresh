import XCTest

/// Golden-path UI tests for KeepFresh.
///
/// 1.0 has no sign-in: every launch opens straight onto the tab bar. These
/// tests launch the app with `-uiTesting` (in-memory data, see
/// `UITestSupport`) and check that shell.
final class KeepFreshUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
    }

    func testLaunchLandsOnHome() {
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5), "Tab bar not shown at launch")
        XCTAssertTrue(tabBar.buttons["Home"].isSelected, "Launch should open on Home")
    }

    func testSettingsHasNoAccountRow() {
        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 5))
        settingsTab.tap()

        XCTAssertTrue(app.staticTexts["Erase All Data"].waitForExistence(timeout: 3)
            || app.swipeUpUntil(app.staticTexts["Erase All Data"]))
        XCTAssertFalse(app.staticTexts["Sign Out"].exists)
        XCTAssertFalse(app.staticTexts["Delete Account"].exists)
    }
}

private extension XCUIApplication {
    /// Scrolls the frontmost table until `element` appears (max 5 swipes).
    func swipeUpUntil(_ element: XCUIElement) -> Bool {
        for _ in 0..<5 where !element.exists {
            tables.firstMatch.swipeUp()
        }
        return element.exists
    }
}
