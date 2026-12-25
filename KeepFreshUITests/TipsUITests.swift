import XCTest

/// The two TipKit hints: when they appear, and that using the feature
/// makes them go away.
final class TipsUITests: XCTestCase {
    private var app: XCUIApplication!

    private var swipeTip: XCUIElement { app.element(containing: "Finish an item with a swipe") }
    private var openedTip: XCUIElement { app.element(containing: "Opened it?") }

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = .launchKeepFresh(seed: .sample, extraArguments: ["-uiTestTips"])
    }

    func testSwipeTipGoesAwayOnceAnItemIsSwiped() {
        app.openTab("Items")
        swipeTip.waitToExist()

        app.row(named: "Yogurt").swipeRight()
        app.buttons["Used"].waitAndTap()

        XCTAssertTrue(swipeTip.waitToDisappear(), "Swiping an item should retire the tip")
        // Still gone after coming back to the tab.
        app.openTab("Home")
        app.openTab("Items")
        XCTAssertFalse(swipeTip.waitForExistence(timeout: 2))
    }

    func testOpenedTipWaitsForTheSecondItemPage() {
        app.openTab("Items")
        app.row(named: "Frozen Peas").waitAndTap()
        app.buttons["details.markOpened"].waitToExist()
        XCTAssertFalse(openedTip.waitForExistence(timeout: 2), "Not on the first item page")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.row(named: "Basmati Rice").waitAndTap()
        openedTip.waitToExist()

        app.buttons["details.markOpened"].tap()
        app.buttons["opened.done"].waitAndTap()
        XCTAssertTrue(openedTip.waitToDisappear(), "Marking an item as opened should retire the tip")
    }
}
