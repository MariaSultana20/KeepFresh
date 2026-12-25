import XCTest

/// The Items tab on the sample data: listing, filter, search, sort, swipe
/// actions, multi-select delete and grouped batches.
final class ItemsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = .launchKeepFresh(seed: .sample)
        app.openTab("Items")
        app.navigationBars["Items"].waitToExist()
    }

    private var yogurt: XCUIElement { app.element(labeled: SampleData.yogurtRow) }
    private var chicken: XCUIElement { app.element(labeled: SampleData.chickenRow) }
    private var rice: XCUIElement { app.element(labeled: SampleData.riceRow) }
    private var peas: XCUIElement { app.element(labeled: SampleData.peasRow) }
    /// The collapsed group row for the two Milk batches.
    private var milkGroup: XCUIElement { app.row(named: "Milk") }

    func testSampleItemsAreAllListed() {
        for row in [yogurt, chicken, rice, peas] {
            XCTAssertTrue(row.waitForExistence(timeout: 3), "Missing row: \(row)")
        }
        XCTAssertTrue(milkGroup.exists, "The two Milk batches should share one group row")
        XCTAssertTrue(milkGroup.label.contains("2 batches"), "Group label was: \(milkGroup.label)")
    }

    func testExpiredFilterShowsOnlyExpiredItems() {
        app.buttons["Expired"].waitAndTap()

        XCTAssertTrue(yogurt.waitForExistence(timeout: 3))
        XCTAssertTrue(chicken.waitToDisappear(), "Expiring-soon items should be filtered out")
        XCTAssertFalse(rice.exists, "Good items should be filtered out")

        app.buttons["All"].tap()
        XCTAssertTrue(chicken.waitForExistence(timeout: 3), "All should bring every item back")
    }

    func testSearchNarrowsByNameAndShowsNoMatches() {
        let search = app.searchFields.firstMatch
        search.waitAndTap()
        search.typeText("Rice")

        XCTAssertTrue(rice.waitForExistence(timeout: 3))
        XCTAssertTrue(yogurt.waitToDisappear(), "Search should hide rows that don't match")

        search.clearAndType("zzzz")
        XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 3))
    }

    func testSortByNameReordersRows() {
        // Default order is soonest expiry first, so Yogurt sits above Rice.
        XCTAssertTrue(rice.waitForExistence(timeout: 3))
        XCTAssertLessThan(yogurt.frame.minY, rice.frame.minY)

        app.buttons["Filter and sort"].waitAndTap()
        app.buttons["Sort By"].waitAndTap()
        app.buttons["Name (A–Z)"].waitAndTap()

        // Basmati Rice, Chicken Breast, Frozen Peas, Milk, Yogurt.
        let deadline = Date().addingTimeInterval(3)
        while rice.frame.minY > yogurt.frame.minY, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertLessThan(rice.frame.minY, chicken.frame.minY)
        XCTAssertLessThan(chicken.frame.minY, peas.frame.minY)
        XCTAssertLessThan(peas.frame.minY, yogurt.frame.minY)
    }

    func testSwipeDeleteRemovesTheRow() {
        peas.waitToExist()
        peas.swipeLeft()
        app.buttons["Delete"].waitAndTap()

        XCTAssertTrue(peas.waitToDisappear(), "Deleted row should leave the list")
    }

    func testSwipeUsedThenUndoBringsTheItemBack() {
        yogurt.waitToExist()
        yogurt.swipeRight()
        app.buttons["Used"].waitAndTap()

        XCTAssertTrue(yogurt.waitToDisappear(), "A used item should leave the list")
        app.element(id: "toast.action").waitAndTap()
        XCTAssertTrue(yogurt.waitForExistence(timeout: 3), "Undo should restore the item")
    }

    func testSelectAllThenDeleteEmptiesTheList() {
        yogurt.waitToExist()
        yogurt.press(forDuration: 1.0)
        app.buttons["Select All"].waitAndTap()
        app.buttons["Delete selected items"].waitAndTap()

        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete ' AND label ENDSWITH ' Items'")).firstMatch
        confirm.waitAndTap()

        XCTAssertTrue(app.staticTexts["No items yet"].waitForExistence(timeout: 5), "Every item should be gone")
    }

    func testMilkGroupExpandsAndOpensDetailsWithOtherBatches() {
        milkGroup.waitAndTap()
        let soonest = app.element(labeled: SampleData.milkSoonRow)
        XCTAssertTrue(soonest.waitForExistence(timeout: 3), "Tapping the group should show its batches")
        XCTAssertTrue(app.element(labeled: SampleData.milkGoodRow).exists)

        soonest.tap()
        app.navigationBars["Milk"].waitToExist()
        let otherBatches = app.staticTexts["Other Batches"]
        XCTAssertTrue(app.scrollUntilHittable(otherBatches), "Details of a batch should list the other batches")
    }
}
