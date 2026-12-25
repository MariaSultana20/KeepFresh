import XCTest

/// The Shopping tab: empty state, quick add, checking lines off, the More
/// menu and restocking checked lines into KeepFresh.
final class ShoppingUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ seed: UITestSeed) {
        app = .launchKeepFresh(seed: seed)
        app.openTab("Shopping")
        app.navigationBars["Shopping"].waitToExist()
    }

    private var eggs: XCUIElement { app.row(named: SampleData.toBuyLine) }
    private var butter: XCUIElement { app.row(named: SampleData.inCartLine) }

    /// Taps a line's check circle. It's a leading accessory hidden from
    /// accessibility (VoiceOver uses a custom action), so tap by position.
    private func toggleCheck(_ line: XCUIElement) {
        line.waitToExist()
        line.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: 36, dy: 0))
            .tap()
    }

    private func openMore() {
        app.navigationBars["Shopping"].buttons["More"].waitAndTap()
    }

    func testEmptyListShowsEmptyState() {
        launch(.empty)
        XCTAssertTrue(app.staticTexts["Your list is empty"].waitForExistence(timeout: 3))
    }

    func testQuickAddCreatesALine() {
        launch(.empty)
        let field = app.textFields["shopping.quickAdd"]
        field.waitAndTap()
        field.typeText("Bread\n")

        XCTAssertTrue(app.element(labeled: "Bread").waitForExistence(timeout: 3), "Return should add the line")
        XCTAssertFalse(app.staticTexts["Your list is empty"].exists)
    }

    func testCheckingALineMovesItToTheCartAndBack() {
        launch(.sample)
        XCTAssertFalse(eggs.label.hasSuffix("in cart"))

        toggleCheck(eggs)
        XCTAssertTrue(app.element(labeled: "Eggs, 12 pcs, in cart").waitForExistence(timeout: 3), "Checked line goes in the cart")

        toggleCheck(eggs)
        XCTAssertTrue(app.element(labeled: "Eggs, 12 pcs").waitForExistence(timeout: 3), "Unchecking moves it back to To Buy")
    }

    func testClearCheckedRemovesOnlyCheckedLines() {
        launch(.sample)
        butter.waitToExist()
        openMore()
        app.buttons["Clear Checked"].waitAndTap()

        XCTAssertTrue(butter.waitToDisappear(), "Checked lines should be cleared")
        XCTAssertTrue(eggs.exists, "Unchecked lines should stay")
    }

    func testDeleteAllEmptiesTheList() {
        launch(.sample)
        openMore()
        app.buttons["Delete All"].waitAndTap()

        let alert = app.alerts["Delete the Whole List?"]
        alert.waitToExist()
        alert.buttons["Delete All"].tap()

        XCTAssertTrue(app.staticTexts["Your list is empty"].waitForExistence(timeout: 3))
    }

    func testAddCheckedItemsOpensThePrefilledEditor() {
        launch(.sample)
        app.cells["shopping.addToKeepFresh"].waitAndTap()

        let editor = app.navigationBars["Add Item"]
        editor.waitToExist()
        XCTAssertTrue(app.textFields["item-name-field"].waitForValue(SampleData.inCartLine), "The form should be filled from the line")

        // Butter has a category, so it can be saved as is; saving takes the line off the list.
        editor.buttons["Add Item"].tap()
        XCTAssertTrue(editor.waitToDisappear())
        XCTAssertTrue(butter.waitToDisappear(), "A restocked line leaves the list")
    }
}
