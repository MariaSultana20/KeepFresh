import XCTest

/// The screen shown when the data store can't open. -simulateStoreFailure
/// (DEBUG only) fakes the failure before the store is touched, so this
/// never reads or changes real data. It runs without -uiTesting because
/// that mode skips the store entirely.
final class StoreRecoveryUITests: XCTestCase {
    func testStoreFailureShowsRecoveryScreen() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-simulateStoreFailure"] + XCUIApplication.englishArguments
        app.launch()

        XCTAssertTrue(app.element(labeled: "KeepFresh Can't Open Your Data").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Try Again"].exists)
        XCTAssertTrue(app.buttons["Contact Support"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists, "The app shouldn't open over a broken store")
    }
}
