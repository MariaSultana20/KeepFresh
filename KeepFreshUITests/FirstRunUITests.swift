import XCTest

/// What a new install shows once: the welcome screen, and the reminder offer
/// when the first reminder is planned (the sample items plan some at launch).
final class FirstRunUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testWelcomeShowsFirstAndContinueOpensHome() {
        app = .launchKeepFresh(seed: .empty, extraArguments: ["-uiTestFirstRun"])

        XCTAssertTrue(app.staticTexts["Welcome to KeepFresh"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.firstMatch.exists, "The tabs come after the welcome")
        app.buttons["welcome.continue"].tap()

        app.tabBars.firstMatch.waitToExist()
        XCTAssertTrue(app.tabButton("Home").isSelected)
        XCTAssertFalse(app.staticTexts["Welcome to KeepFresh"].exists)
    }

    func testWelcomeIsSkippedOnceSeen() {
        app = .launchKeepFresh(seed: .empty)

        app.tabBars.firstMatch.waitToExist()
        XCTAssertFalse(app.staticTexts["Welcome to KeepFresh"].exists)
    }

    func testReminderOfferTurnsRemindersOn() {
        launchToReminderOffer()

        app.buttons["reminderOffer.turnOn"].tap()

        XCTAssertTrue(app.buttons["reminderOffer.turnOn"].waitToDisappear())
        assertNotificationsRow(shows: "On")
    }

    func testReminderOfferNotNowLeavesItToSettings() {
        launchToReminderOffer()

        app.buttons["reminderOffer.notNow"].tap()

        XCTAssertTrue(app.buttons["reminderOffer.notNow"].waitToDisappear())
        assertNotificationsRow(shows: "Turn On")
    }

    // MARK: Helpers

    private func launchToReminderOffer(file: StaticString = #filePath, line: UInt = #line) {
        app = .launchKeepFresh(seed: .sample, extraArguments: ["-uiTestFirstRun"])
        app.buttons["welcome.continue"].waitAndTap(file: file, line: line)
        app.tabBars.firstMatch.waitToExist(file: file, line: line)
        // The soonest reminder among the sample items.
        let title = app.staticTexts["Get a reminder before Milk expires?"]
        XCTAssertTrue(
            title.waitForExistence(timeout: 10), "No reminder offer. On screen:\n\(app.debugDescription)",
            file: file, line: line
        )
    }

    private func assertNotificationsRow(shows value: String, file: StaticString = #filePath, line: UInt = #line) {
        app.openTab("Settings", file: file, line: line)
        // By id, not as a cell: the row is a link once iOS has been asked,
        // because it then opens the Settings app.
        let row = app.element(id: "settings-row-notifications").waitToExist(file: file, line: line)
        XCTAssertTrue(
            row.staticTexts[value].waitForExistence(timeout: 3),
            "Notifications should read \(value). Row:\n\(row.debugDescription)", file: file, line: line
        )
    }
}
