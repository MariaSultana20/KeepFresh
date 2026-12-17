import UserNotifications
import XCTest
@testable import KeepFresh

@MainActor
final class NotificationResponseHandlerTests: XCTestCase {

    private final class FakeRouter: ReminderRouting {
        var isReadyForReminderRoutes = false
        private(set) var opened: [ReminderRoute] = []
        func open(_ route: ReminderRoute) { opened.append(route) }
    }

    private let tap = UNNotificationDefaultActionIdentifier

    // MARK: Route

    func test_route_itemReminder_opensTheItem() {
        let id = UUID()
        XCTAssertEqual(
            NotificationResponseHandler.route(actionID: tap, categoryID: ReminderCategory.item, itemIDs: [id]),
            .item(id)
        )
    }

    func test_route_summary_opensExpiringSoon() {
        XCTAssertEqual(
            NotificationResponseHandler.route(actionID: tap, categoryID: ReminderCategory.summary, itemIDs: [UUID(), UUID()]),
            .expiringSoon
        )
    }

    func test_route_legacyReminderWithoutCategory_stillOpensItsItem() {
        let id = UUID()
        XCTAssertEqual(NotificationResponseHandler.route(actionID: tap, categoryID: "", itemIDs: [id]), .item(id))
    }

    func test_route_noItem_orDismiss_isIgnored() {
        XCTAssertNil(NotificationResponseHandler.route(actionID: tap, categoryID: ReminderCategory.item, itemIDs: []))
        XCTAssertNil(NotificationResponseHandler.route(
            actionID: UNNotificationDismissActionIdentifier, categoryID: ReminderCategory.item, itemIDs: [UUID()]
        ))
    }

    // MARK: Delivery

    func test_readyRouter_opensAtOnce() {
        let handler = NotificationResponseHandler()
        let router = FakeRouter()
        router.isReadyForReminderRoutes = true
        handler.router = router

        handler.receive(.expiringSoon)

        XCTAssertEqual(router.opened, [.expiringSoon])
        XCTAssertNil(handler.pendingRoute)
    }

    func test_tapBeforeRouterExists_isHeldUntilReady() {
        let handler = NotificationResponseHandler()
        let id = UUID()
        handler.receive(.item(id)) // cold launch: no coordinator yet

        let router = FakeRouter()
        handler.router = router // still on Sign In
        XCTAssertEqual(router.opened, [])

        router.isReadyForReminderRoutes = true
        handler.routerBecameReady()
        XCTAssertEqual(router.opened, [.item(id)])

        handler.routerBecameReady() // signing in again doesn't replay it
        XCTAssertEqual(router.opened, [.item(id)])
    }

    func test_heldTaps_keepOnlyTheLatest() {
        let handler = NotificationResponseHandler()
        handler.receive(.item(UUID()))
        handler.receive(.expiringSoon)

        let router = FakeRouter()
        router.isReadyForReminderRoutes = true
        handler.router = router

        XCTAssertEqual(router.opened, [.expiringSoon])
    }
}
