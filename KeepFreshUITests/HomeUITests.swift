import XCTest

/// The Home tab: empty state, This Week, Calendar and the expired Review row.
final class HomeUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testEmptyHomeOffersToAddAnItem() {
        let app = XCUIApplication.launchKeepFresh(seed: .empty)

        app.staticTexts["No items yet"].waitToExist()
        app.buttons["Add an item"].waitAndTap()

        XCTAssertTrue(app.navigationBars["Add Item"].waitForExistence(timeout: 3), "Add an item should open the editor")
    }

    func testThisWeekListsItemsExpiringSoon() {
        let app = XCUIApplication.launchKeepFresh(seed: .sample)

        app.element(labeled: SampleData.homeSummary).waitToExist()
        XCTAssertTrue(app.element(labeled: SampleData.milkSoonRow).exists, "Milk (2 days) should be in Up Next")
        XCTAssertTrue(app.element(labeled: SampleData.chickenRow).exists, "Chicken (3 days) should be in Up Next")
        XCTAssertFalse(app.element(labeled: SampleData.riceRow).exists, "Rice (200 days) shouldn't be in Up Next")
    }

    func testCalendarButtonOpensCalendar() {
        let app = XCUIApplication.launchKeepFresh(seed: .sample)

        app.buttons["Calendar"].waitAndTap()

        XCTAssertTrue(app.navigationBars["Calendar"].waitForExistence(timeout: 3))
    }

    func testReviewExpiredShowsExpiredItems() {
        let app = XCUIApplication.launchKeepFresh(seed: .sample)

        app.buttons["1 expired item"].waitAndTap()

        XCTAssertTrue(app.navigationBars["Items"].waitForExistence(timeout: 3), "Review should switch to Items")
        XCTAssertTrue(app.tabButton("Items").isSelected)
        XCTAssertTrue(app.buttons["Expired"].isSelected, "Items should be filtered to Expired")
        XCTAssertTrue(app.element(labeled: SampleData.yogurtRow).waitForExistence(timeout: 3))
        XCTAssertFalse(app.element(labeled: SampleData.chickenRow).exists, "Only expired items should show")
    }

    func testUpNextRowOpensDetails() {
        let app = XCUIApplication.launchKeepFresh(seed: .sample)

        app.element(labeled: SampleData.chickenRow).waitAndTap()

        XCTAssertTrue(app.navigationBars["Chicken Breast"].waitForExistence(timeout: 3))
    }
}
