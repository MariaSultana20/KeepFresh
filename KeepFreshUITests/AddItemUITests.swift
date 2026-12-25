import XCTest

/// The Add Item editor: validation, categories, quantity, reminders,
/// duplicate batches and Cancel.
final class AddItemUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = .launchKeepFresh(seed: .empty)
    }

    // MARK: Helpers

    private var editorBar: XCUIElement { app.navigationBars["Add Item"] }
    private var saveButton: XCUIElement { editorBar.buttons["Add Item"] }
    private var nameField: XCUIElement { app.textFields["item-name-field"] }

    private func openEditor(file: StaticString = #filePath, line: UInt = #line) {
        app.openTab("Add Item", file: file, line: line)
        editorBar.waitToExist(file: file, line: line)
    }

    private func pickCategory(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        app.element(id: "item-category-row").waitAndTap(file: file, line: line)
        app.cells["category-row-\(name)"].waitAndTap(file: file, line: line)
        editorBar.waitToExist(file: file, line: line)
    }

    /// Fills the form with a name and category and saves it.
    private func addItem(named name: String, category: String = "Pantry",
                         file: StaticString = #filePath, line: UInt = #line) {
        openEditor(file: file, line: line)
        nameField.clearAndType(name)
        pickCategory(category, file: file, line: line)
        saveButton.tap()
    }

    /// Saving opens the new item's Details, which hides the tabs.
    private func leaveDetails(of name: String, file: StaticString = #filePath, line: UInt = #line) {
        let details = app.navigationBars[name]
        details.waitToExist(file: file, line: line)
        details.buttons.element(boundBy: 0).tap()
    }

    // MARK: Tests

    func testSaveIsDisabledUntilNameAndCategoryAreSet() {
        openEditor()
        XCTAssertFalse(saveButton.isEnabled, "An empty form can't be saved")

        nameField.clearAndType("Tea")
        XCTAssertFalse(saveButton.isEnabled, "A name alone isn't enough")

        pickCategory("Pantry")
        XCTAssertTrue(saveButton.isEnabled, "Name and category make the form valid")
    }

    /// After saving, the app lands on the new item's Details (pushed onto
    /// the tab Add Item was opened from), then Home and Items both show it.
    func testAddedItemShowsInItemsAndOnHome() {
        addItem(named: "Tea")

        XCTAssertTrue(editorBar.waitToDisappear(), "Saving should close the editor")
        let details = app.navigationBars["Tea"]
        XCTAssertTrue(details.waitForExistence(timeout: 5), "Saving should open the new item's Details")
        details.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(app.staticTexts["1 item"].waitForExistence(timeout: 3), "Home should count the new item")
        app.openTab("Items")
        XCTAssertTrue(app.row(named: "Tea").waitForExistence(timeout: 3), "The new item should be listed")
    }

    func testCategorySearchNarrowsTheList() {
        openEditor()
        app.element(id: "item-category-row").waitAndTap()

        app.element(id: "category-search-field").waitAndTap()
        app.typeText("Froz")

        XCTAssertTrue(app.cells["category-row-Frozen"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.cells["category-row-Dairy"].exists, "Search should hide non-matching categories")
    }

    func testCreatingANewCategorySelectsIt() {
        openEditor()
        app.element(id: "item-category-row").waitAndTap()

        app.element(id: "category-search-field").waitAndTap()
        app.typeText("Spices")
        app.cells["category-create-row"].waitAndTap()

        editorBar.waitToExist()
        XCTAssertTrue(app.element(id: "item-category-row").waitForValue("Spices"), "The new category should be picked")
    }

    func testQuantityStepperChangesQuantity() {
        openEditor()
        let quantity = app.textFields["item-quantity-field"]
        XCTAssertEqual(quantity.value as? String, "1")

        // UIStepper is exposed as two buttons, not as a stepper element.
        let increment = app.buttons["Quantity, Increment"]
        XCTAssertTrue(app.scrollUntilHittable(increment))
        increment.tap()

        XCTAssertTrue(quantity.waitForValue("2"), "Increment should raise the quantity to 2")
    }

    /// Purchase and expiry both default to today, so a 10-day custom reminder
    /// would fire before the purchase date and must be refused.
    func testCustomReminderBeforePurchaseDateIsRefused() {
        openEditor()
        let custom = app.buttons["Custom"]
        XCTAssertTrue(app.scrollUntilHittable(custom))
        custom.tap()

        let alert = app.alerts["Custom Reminder"]
        alert.waitToExist()
        alert.textFields.firstMatch.clearAndType("10")
        alert.buttons["Set"].tap()

        let tooEarly = app.alerts["Reminder Too Early"]
        XCTAssertTrue(tooEarly.waitForExistence(timeout: 3), "A reminder before the purchase date should be refused")
        tooEarly.buttons["OK"].tap()
        XCTAssertFalse(app.staticTexts["10 days before expiry"].exists)
    }

    func testSameItemTwiceCanBeKeptAsSeparateBatches() {
        addItem(named: "Tea")
        XCTAssertTrue(editorBar.waitToDisappear())
        leaveDetails(of: "Tea")

        addItem(named: "Tea")
        let keepSeparate = app.alerts.buttons["Keep Separate"]
        XCTAssertTrue(keepSeparate.waitForExistence(timeout: 3), "A matching batch should offer to merge")
        keepSeparate.tap()
        XCTAssertTrue(editorBar.waitToDisappear())
        leaveDetails(of: "Tea")

        app.openTab("Items")
        let group = app.row(named: "Tea")
        group.waitToExist()
        XCTAssertTrue(group.label.contains("2 batches"), "Tea should be one group of 2 batches, got \(group.label)")
    }

    func testCancelDiscardsTheItem() {
        openEditor()
        nameField.clearAndType("Ghost")
        editorBar.buttons["Cancel"].tap()
        XCTAssertTrue(editorBar.waitToDisappear())

        app.openTab("Items")
        XCTAssertTrue(app.staticTexts["No items yet"].waitForExistence(timeout: 3), "Nothing should have been added")
        XCTAssertFalse(app.row(named: "Ghost").exists)
    }
}
