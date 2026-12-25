import XCTest
@testable import KeepFresh

final class AppTipsTests: XCTestCase {

    private func isUseful(
        items: Int = 3, isSelecting: Bool = false, isVoiceOverRunning: Bool = false, isLargeText: Bool = false
    ) -> Bool {
        SwipeItemTip.isUseful(
            itemCount: items, isSelecting: isSelecting,
            isVoiceOverRunning: isVoiceOverRunning, isLargeText: isLargeText
        )
    }

    func test_swipeTip_waitsForAFewItems() {
        XCTAssertFalse(isUseful(items: 0))
        XCTAssertFalse(isUseful(items: 2))
        XCTAssertTrue(isUseful(items: 3))
    }

    func test_swipeTip_staysAwayWhenSwipingIsNotTheWay() {
        XCTAssertFalse(isUseful(isSelecting: true))
        XCTAssertFalse(isUseful(isVoiceOverRunning: true))
        XCTAssertFalse(isUseful(isLargeText: true))
    }
}
