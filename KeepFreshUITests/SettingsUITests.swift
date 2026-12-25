import XCTest

/// Settings: option pickers that change other screens, the screens Settings
/// opens, and the two destructive resets. Settings live in memory under
/// -uiTesting, so every launch starts from the defaults.
final class SettingsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = .launchKeepFresh(seed: .sample)
        app.openTab("Settings")
        app.navigationBars["Settings"].waitToExist()
    }

    private func row(_ id: String) -> XCUIElement { app.cells["settings-row-\(id)"] }

    /// A value cell exposes its title and value as two texts, not one label.
    private func row(_ id: String, shows value: String) -> Bool {
        row(id).staticTexts[value].waitForExistence(timeout: 3)
    }

    /// Opens a picker row, picks option `index`, then goes back to Settings.
    private func choose(option index: Int, inRow id: String, file: StaticString = #filePath, line: UInt = #line) {
        app.openSettingsRow(id, file: file, line: line)
        app.tables["settings-option-list"].waitToExist(file: file, line: line)
        app.cells["settings-option-\(index)"].waitAndTap(file: file, line: line)
        app.navigationBars.buttons["Settings"].waitAndTap(file: file, line: line)
        app.navigationBars["Settings"].waitToExist(file: file, line: line)
    }

    func testExpiringSoonWindowChangesHomeSummary() {
        XCTAssertTrue(row("expiringSoon", shows: "7 Days"))
        choose(option: 3, inRow: "expiringSoon")   // 3, 5, 7, 14
        XCTAssertTrue(row("expiringSoon", shows: "14 Days"))

        // With a 14-day window the second Milk (12 days) counts as expiring soon.
        app.openTab("Home")
        XCTAssertTrue(app.element(labeled: "1 expired, 3 expiring soon, 2 good").waitForExistence(timeout: 3))
    }

    func testAppearanceCanBeSetToDark() {
        choose(option: 2, inRow: "appearance")     // Automatic, Light, Dark
        XCTAssertTrue(row("appearance", shows: "Dark"))
    }

    func testDefaultUnitIsUsedByNewItems() {
        choose(option: 1, inRow: "defaultUnit")    // Pieces, Grams, ...
        XCTAssertTrue(row("defaultUnit", shows: "Grams (g)"))

        app.openTab("Add Item")
        app.navigationBars["Add Item"].waitToExist()
        XCTAssertTrue(app.buttons["Unit"].waitForValue("g"), "A new item should start in grams")
    }

    func testUpcomingRemindersOpens() {
        app.openSettingsRow("upcomingReminders")
        XCTAssertTrue(app.navigationBars["Upcoming Reminders"].waitForExistence(timeout: 3))
    }

    func testHistoryOpens() {
        app.openSettingsRow("history")
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 3))
    }

    func testDeleteAllItemsEmptiesItems() {
        app.openSettingsRow("deleteAllItems")
        app.alerts.buttons["Delete All"].waitAndTap()

        app.openTab("Items")
        XCTAssertTrue(app.staticTexts["No items yet"].waitForExistence(timeout: 5))
    }

    func testEraseAllDataEmptiesHomeAndShopping() {
        app.openSettingsRow("eraseAllData")
        // The action sheet's button; the Settings row shares its title but is a cell.
        app.buttons.matching(NSPredicate(format: "label == 'Erase All Data'")).firstMatch.waitAndTap()

        // Starts over like a new install, welcome screen included.
        app.buttons["welcome.continue"].waitAndTap()
        app.openTab("Home")
        XCTAssertTrue(app.staticTexts["No items yet"].waitForExistence(timeout: 5), "Every item should be gone")
        app.openTab("Shopping")
        XCTAssertTrue(app.staticTexts["Your list is empty"].waitForExistence(timeout: 3), "The shopping list should be gone")
    }
}
