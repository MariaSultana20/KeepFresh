import XCTest
@testable import KeepFresh

/// The tab bar belongs to each tab's first screen only.
@MainActor
final class TabRootNavigationControllerTests: XCTestCase {

    private let root = UIViewController()
    private let details = UIViewController()

    func test_root_keepsTheTabBar() {
        let stack = TabRootNavigationController(rootViewController: root)
        XCTAssertEqual(stack.viewControllers, [root])
        XCTAssertFalse(root.hidesBottomBarWhenPushed)
    }

    func test_rootSetByACoordinator_keepsTheTabBar() {
        let stack = TabRootNavigationController()
        stack.setViewControllers([root], animated: false)
        XCTAssertFalse(root.hidesBottomBarWhenPushed)
    }

    func test_pushedScreens_hideTheTabBar() {
        let stack = TabRootNavigationController(rootViewController: root)
        let deeper = UIViewController()
        stack.pushViewController(details, animated: false)
        stack.pushViewController(deeper, animated: false)

        XCTAssertTrue(details.hidesBottomBarWhenPushed)
        XCTAssertTrue(deeper.hidesBottomBarWhenPushed)
        XCTAssertFalse(root.hidesBottomBarWhenPushed)
    }

    func test_replacingTheTopScreen_stillHidesTheTabBar() {
        let stack = TabRootNavigationController(rootViewController: root)
        stack.pushViewController(details, animated: false)
        let otherBatch = UIViewController()
        stack.setViewControllers([root, otherBatch], animated: false)

        XCTAssertTrue(otherBatch.hidesBottomBarWhenPushed)
        XCTAssertFalse(root.hidesBottomBarWhenPushed)
    }
}
