import XCTest

/// The Home tab: empty state, This Week, Calendar, the expired Review row
/// and the Overview | Progress switch.
final class HomeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testEmptyHomeOffersToAddAnItem() {
        app = XCUIApplication.launchKeepFresh(seed: .empty)

        app.staticTexts["No items yet"].waitToExist()
        app.buttons["Add an item"].waitAndTap()

        XCTAssertTrue(app.navigationBars["Add Item"].waitForExistence(timeout: 3), "Add an item should open the editor")
    }

    func testThisWeekListsItemsExpiringSoon() {
        app = XCUIApplication.launchKeepFresh(seed: .sample)

        app.element(labeled: SampleData.homeSummary).waitToExist()
        XCTAssertTrue(app.element(labeled: SampleData.milkSoonRow).exists, "Milk (2 days) should be in Up Next")
        XCTAssertTrue(app.element(labeled: SampleData.chickenRow).exists, "Chicken (3 days) should be in Up Next")
        XCTAssertFalse(app.element(labeled: SampleData.riceRow).exists, "Rice (200 days) shouldn't be in Up Next")
    }

    func testCalendarButtonOpensCalendar() {
        app = XCUIApplication.launchKeepFresh(seed: .sample)

        app.buttons["Calendar"].waitAndTap()

        XCTAssertTrue(app.navigationBars["Calendar"].waitForExistence(timeout: 3))
    }

    func testReviewExpiredShowsExpiredItems() {
        app = XCUIApplication.launchKeepFresh(seed: .sample)

        app.buttons["1 expired item"].waitAndTap()

        XCTAssertTrue(app.navigationBars["Items"].waitForExistence(timeout: 3), "Review should switch to Items")
        XCTAssertTrue(app.tabButton("Items").isSelected)
        XCTAssertTrue(app.buttons["Expired"].isSelected, "Items should be filtered to Expired")
        XCTAssertTrue(app.element(labeled: SampleData.yogurtRow).waitForExistence(timeout: 3))
        XCTAssertFalse(app.element(labeled: SampleData.chickenRow).exists, "Only expired items should show")
    }

    func testUpNextRowOpensDetails() {
        app = XCUIApplication.launchKeepFresh(seed: .sample)

        app.element(labeled: SampleData.chickenRow).waitAndTap()

        XCTAssertTrue(app.navigationBars["Chicken Breast"].waitForExistence(timeout: 3))
    }

    // MARK: Overview | Progress switch

    private var overviewSegment: XCUIElement { app.element(id: "home-switch-overview") }
    private var progressSegment: XCUIElement { app.element(id: "home-switch-progress") }
    func testEmptyHomeHidesTheSwitch() {
        app = XCUIApplication.launchKeepFresh(seed: .empty)

        app.staticTexts["No items yet"].waitToExist()
        XCTAssertFalse(progressSegment.exists, "With nothing to show, Home shouldn't offer Progress")
    }

    func testHomeOpensOnOverviewWithThisMonthsScore() {
        app = XCUIApplication.launchKeepFresh(seed: .sample)

        app.element(labeled: SampleData.homeSummary).waitToExist()
        XCTAssertTrue(overviewSegment.isSelected, "Home should open on Overview")
        XCTAssertEqual(progressSegment.label, SampleData.progressSegment, "3 used, 1 thrown away is 75%")
    }

    func testProgressShowsTheSummary() {
        app = XCUIApplication.launchKeepFresh(seed: .sample)

        progressSegment.waitAndTap()

        XCTAssertTrue(app.staticTexts["Summary"].waitForExistence(timeout: 3), "Progress should show the month's Summary")
        XCTAssertTrue(progressSegment.isSelected)
        XCTAssertFalse(app.element(labeled: SampleData.homeSummary).isHittable, "Overview should be out of view")
    }

    func testBackFromHistoryStaysOnProgress() {
        app = XCUIApplication.launchKeepFresh(seed: .sample)
        progressSegment.waitAndTap()

        let seeHistory = app.buttons["See History"]
        XCTAssertTrue(app.scrollUntilHittable(seeHistory), "See History should be reachable on Progress")
        seeHistory.tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 3))
        app.navigationBars["History"].buttons.firstMatch.tap()

        XCTAssertTrue(app.staticTexts["Summary"].waitForExistence(timeout: 3), "Back should return to Progress")
        XCTAssertTrue(progressSegment.isSelected)
    }

    func testLeavingTheHomeTabResetsToOverview() {
        app = XCUIApplication.launchKeepFresh(seed: .sample)
        progressSegment.waitAndTap()
        app.staticTexts["Summary"].waitToExist()

        app.openTab("Items")
        app.openTab("Home")

        XCTAssertTrue(overviewSegment.waitToExist().isSelected, "Coming back to Home should show Overview")
        XCTAssertTrue(app.element(labeled: SampleData.homeSummary).isHittable)
    }
}
