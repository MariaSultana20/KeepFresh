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

    /// Tabs belong to each tab's main screen: nested screens hide them, and
    /// Back brings them back.
    func testNestedScreensHideTheTabs() {
        app.buttons["Calendar"].waitAndTap()
        assertTabsHidden(on: "Calendar")
        goBack(from: "Calendar")
        assertTabsShown()

        app.openDetails(fromItemsRow: SampleData.chickenRow)
        assertTabsHidden(on: "Chicken Breast")
        goBack(from: "Chicken Breast")
        assertTabsShown()

        app.openTab("Settings")
        app.openSettingsRow("history")
        assertTabsHidden(on: "History")
        goBack(from: "History")
        assertTabsShown()
    }

    /// The Undo toast is shown while Details still hides the tabs; once
    /// Details closes it must sit above them, not over them.
    func testToastFromDetailsEndsUpAboveTheTabs() {
        app.openDetails(fromItemsRow: SampleData.yogurtRow)
        app.buttons["details.thrownAway"].waitAndTap()
        XCTAssertTrue(app.navigationBars["Yogurt"].waitToDisappear(), "Details should close")

        let undo = app.buttons["Undo"]
        undo.waitToExist()
        assertTabsShown()
        XCTAssertLessThanOrEqual(undo.frame.maxY, app.tabBars.firstMatch.frame.minY, "The toast covers the tabs")
    }

    private func assertTabsHidden(on title: String, file: StaticString = #filePath, line: UInt = #line) {
        app.navigationBars[title].waitToExist(file: file, line: line)
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in !self.app.tabButton("Home").exists || !self.app.tabButton("Home").isHittable },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 3), .completed, "\(title) should hide the tabs", file: file, line: line)
    }

    private func assertTabsShown(file: StaticString = #filePath, line: UInt = #line) {
        let home = app.tabButton("Home")
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: home)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 3), .completed, "The tabs should be back", file: file, line: line)
    }

    private func goBack(from title: String) {
        app.navigationBars[title].buttons.element(boundBy: 0).tap()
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
