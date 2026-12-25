import XCTest

/// Starting data for a UI test run. Matches `UITestSupport.Seed` in the app.
enum UITestSeed: String {
    /// No items, no shopping list.
    case empty
    /// The fixed set in `SampleData`.
    case sample
}

extension XCUIApplication {
    /// Launches KeepFresh on in-memory data (`-uiTesting`), so a test never
    /// touches the real store and never sees the notification prompt.
    /// Language and region are fixed so labels and dates read the same on
    /// every simulator.
    static func launchKeepFresh(seed: UITestSeed = .sample, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-uiTestSeed", seed.rawValue] + englishArguments + extraArguments
        app.launch()
        return app
    }

    /// English, United States.
    static let englishArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]

    // MARK: Tabs

    func tabButton(_ name: String) -> XCUIElement {
        tabBars.buttons[name]
    }

    /// Switches to a tab: Home, Items, Add Item, Shopping or Settings.
    func openTab(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        tabButton(name).waitAndTap(file: file, line: line)
    }

    // MARK: Finding rows

    /// The element whose accessibility label is exactly `label`, of any type.
    func element(labeled label: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// The row whose label starts with `name` and a comma: item rows read
    /// "Milk, Dairy, Expiring Soon", shopping lines "Eggs, 12 pcs".
    func row(named name: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "\(name), ")).firstMatch
    }

    /// Any element whose label contains `text`.
    func element(containing text: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// The element with this accessibility identifier, of any type.
    func element(id identifier: String) -> XCUIElement {
        descendants(matching: .any)[identifier].firstMatch
    }

    // MARK: Screens

    /// Opens Item Details for the row with this exact label, from the Items tab.
    func openDetails(fromItemsRow label: String, file: StaticString = #filePath, line: UInt = #line) {
        openTab("Items", file: file, line: line)
        element(labeled: label).waitAndTap(file: file, line: line)
    }

    /// Taps a Settings row, scrolling down to it first.
    func openSettingsRow(_ rowID: String, file: StaticString = #filePath, line: UInt = #line) {
        let table = tables["settings-table"]
        table.waitToExist(file: file, line: line)
        let row = cells["settings-row-\(rowID)"]
        XCTAssertTrue(scrollUntilHittable(row, in: table), "Settings row \(rowID) not found", file: file, line: line)
        row.tap()
    }

    /// The system alerts shown over the app by iOS itself (permission prompts).
    static var springboard: XCUIApplication {
        XCUIApplication(bundleIdentifier: "com.apple.springboard")
    }
}
