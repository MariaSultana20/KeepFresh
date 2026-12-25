import XCTest

/// Item Details on the sample data: fields, Edit, Used / Thrown Away,
/// Opened, Delete and Add to Shopping List.
final class ItemDetailsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = .launchKeepFresh(seed: .sample)
    }

    private func button(_ id: String) -> XCUIElement { app.buttons[id] }

    /// Taps Back on Details to return to the Items list.
    private func backToItems(from title: String) {
        app.navigationBars[title].buttons["Items"].waitAndTap()
        app.navigationBars["Items"].waitToExist()
    }

    func testDetailsShowTheItemsFields() {
        app.openDetails(fromItemsRow: SampleData.chickenRow)
        app.navigationBars["Chicken Breast"].waitToExist()

        XCTAssertEqual(app.staticTexts["Quantity"].value as? String, "500 g")
        XCTAssertEqual(app.staticTexts["Category"].value as? String, "Meat & Seafood")
        let notes = app.staticTexts["Notes"]
        XCTAssertTrue(app.scrollUntilHittable(notes))
        XCTAssertEqual(notes.value as? String, "For Friday dinner.")
    }

    func testEditRenamesTheItem() {
        app.openDetails(fromItemsRow: SampleData.chickenRow)
        button("details.edit").waitAndTap()

        let editor = app.navigationBars["Edit Item"]
        editor.waitToExist()
        app.textFields["item-name-field"].clearAndType("Chicken Thighs")
        editor.buttons["Save Changes"].tap()

        XCTAssertTrue(app.navigationBars["Chicken Thighs"].waitForExistence(timeout: 5), "Details should show the new name")
    }

    func testMarkAsUsedRemovesTheItemAndRecordsItInHistory() {
        app.openDetails(fromItemsRow: SampleData.chickenRow)
        button("details.used").waitAndTap()

        // 500 g asks how much was used.
        button("consumption.shortcut.All").waitAndTap()
        button("consumption.done").tap()

        XCTAssertTrue(app.navigationBars["Chicken Breast"].waitToDisappear(), "Using all of it should close Details")
        XCTAssertFalse(app.element(labeled: SampleData.chickenRow).exists, "The item should leave Items")

        app.openTab("Settings")
        app.openSettingsRow("history")
        XCTAssertTrue(app.element(containing: "Chicken Breast").waitForExistence(timeout: 3), "History should record it")
    }

    func testThrownAwayRemovesTheItem() {
        app.openDetails(fromItemsRow: SampleData.yogurtRow)
        // A single piece is thrown away straight away, with no amount sheet.
        button("details.thrownAway").waitAndTap()

        XCTAssertTrue(app.navigationBars["Yogurt"].waitToDisappear(), "Details should close")
        XCTAssertTrue(app.element(labeled: SampleData.yogurtRow).waitToDisappear())
    }

    func testMarkOpenedThenUndoOpened() {
        app.openDetails(fromItemsRow: SampleData.riceRow)
        let markOpened = button("details.markOpened")
        markOpened.waitAndTap()
        button("opened.done").waitAndTap()

        XCTAssertTrue(markOpened.waitToDisappear(), "An opened item hides Mark as Opened")

        button("details.more").tap()
        app.buttons["Undo Opened"].waitAndTap()
        XCTAssertTrue(markOpened.waitForExistence(timeout: 3), "Undo Opened should bring the button back")
    }

    func testDeleteFromMoreMenu() {
        app.openDetails(fromItemsRow: SampleData.chickenRow)
        button("details.more").waitAndTap()
        app.buttons["Delete Item"].waitAndTap()

        let alert = app.alerts["Delete Chicken Breast?"]
        alert.waitToExist()
        alert.buttons["Delete"].tap()

        XCTAssertTrue(app.navigationBars["Chicken Breast"].waitToDisappear(), "Deleting should close Details")
        XCTAssertFalse(app.element(labeled: SampleData.chickenRow).exists)
    }

    func testAddToShoppingListAddsALine() {
        app.openDetails(fromItemsRow: SampleData.riceRow)
        button("details.more").waitAndTap()
        app.buttons["Add to Shopping List"].waitAndTap()

        backToItems(from: "Basmati Rice")
        app.openTab("Shopping")
        XCTAssertTrue(app.row(named: "Basmati Rice").waitForExistence(timeout: 3), "The Shopping tab should list it")
    }
}
