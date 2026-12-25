import XCTest

/// The app shell: launch, the five tabs, and no sign-in in 1.0.
final class LaunchUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = .launchKeepFresh(seed: .sample)
    }

    func testLaunchLandsOnHome() {
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5), "Tab bar not shown at launch")
        XCTAssertTrue(app.tabButton("Home").isSelected, "Launch should open on Home")
        XCTAssertTrue(app.element(labeled: SampleData.homeSummary).exists, "Home should show the status summary")
    }

    func testEachTabShowsItsScreen() {
        for tab in ["Items", "Shopping", "Settings"] {
            app.openTab(tab)
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 3), "\(tab) tab should show its title")
            XCTAssertTrue(app.tabButton(tab).isSelected)
        }
    }

    func testAddItemTabPresentsEditorAndCancelKeepsPreviousTab() {
        app.openTab("Items")
        app.openTab("Add Item")

        XCTAssertTrue(app.navigationBars["Add Item"].waitForExistence(timeout: 3), "Add Item should open the editor")
        app.navigationBars["Add Item"].buttons["Cancel"].tap()

        XCTAssertTrue(app.navigationBars["Add Item"].waitToDisappear(), "Cancel should close the editor")
        XCTAssertTrue(app.tabButton("Items").isSelected, "The tab before Add Item should stay selected")
    }

    func testLaunchShowsNoSystemAlert() {
        app.tabBars.firstMatch.waitToExist()
        XCTAssertEqual(XCUIApplication.springboard.alerts.count, 0, "No permission prompt should appear in test mode")
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testSettingsHasNoAccountRow() {
        app.openTab("Settings")

        XCTAssertTrue(app.staticTexts["Erase All Data"].waitForExistence(timeout: 3)
            || app.swipeUpUntil(app.staticTexts["Erase All Data"]))
        XCTAssertFalse(app.staticTexts["Sign Out"].exists)
        XCTAssertFalse(app.staticTexts["Delete Account"].exists)
    }
}
