import os
import UserNotifications

/// Where tapping a reminder takes the user.
enum ReminderRoute: Equatable, Sendable {
    /// A per-item reminder (or a snooze): that item's Details page.
    case item(UUID)
    /// A daily summary: Items filtered to Expiring Soon.
    case expiringSoon
}

/// Whatever can show a `ReminderRoute` — `AppCoordinator` in the app, a fake
/// in tests.
@MainActor
protocol ReminderRouting: AnyObject {
    /// False until the signed-in tabs exist (launch, Sign In).
    var isReadyForReminderRoutes: Bool { get }
    func open(_ route: ReminderRoute)
}

/// The notification center's delegate: shows reminders while the app is in
/// front, and turns a tap into a `ReminderRoute`.
///
/// Set as the delegate in `application(_:didFinishLaunchingWithOptions:)`,
/// before launch finishes, so a tap that cold-launches the app is still
/// delivered. That tap can arrive before the UI (or sign-in) is ready, so
/// the latest route is held until the router says it is ready.
@MainActor
final class NotificationResponseHandler: NSObject, UNUserNotificationCenterDelegate {

    weak var router: ReminderRouting? {
        didSet { routerBecameReady() }
    }

    /// Runs Used It / Remind Tomorrow. Set at launch, since those actions
    /// run in the background without any UI.
    var actionPerformer: ReminderActionPerforming?

    private static let logger = Logger(subsystem: "com.maria.keepfresh", category: "Reminders")

    /// The reminder kinds and their buttons. A per-item reminder offers
    /// Used It and Remind Tomorrow; a summary covers several items, so it
    /// has no buttons (a tap opens Expiring Soon instead).
    nonisolated static var categories: Set<UNNotificationCategory> {
        let usedIt = UNNotificationAction(
            identifier: ReminderAction.usedIt.rawValue, title: "Used It",
            options: [], icon: UNNotificationActionIcon(systemImageName: "checkmark.circle")
        )
        let remindTomorrow = UNNotificationAction(
            identifier: ReminderAction.remindTomorrow.rawValue, title: "Remind Tomorrow",
            options: [], icon: UNNotificationActionIcon(systemImageName: "clock.arrow.circlepath")
        )
        return [
            UNNotificationCategory(identifier: ReminderCategory.item, actions: [usedIt, remindTomorrow], intentIdentifiers: []),
            UNNotificationCategory(identifier: ReminderCategory.summary, actions: [], intentIdentifiers: []),
        ]
    }

    /// A tap that arrived before the router could show it. Only the latest
    /// one counts: it is the one the user just made.
    private(set) var pendingRoute: ReminderRoute?

    /// The route for a reminder the user tapped, or nil when the response
    /// isn't a plain tap or the reminder names no item.
    nonisolated static func route(actionID: String, categoryID: String, itemIDs: [UUID]) -> ReminderRoute? {
        guard actionID == UNNotificationDefaultActionIdentifier else { return nil }
        if categoryID == ReminderCategory.summary { return .expiringSoon }
        guard let itemID = itemIDs.first else { return nil }
        return .item(itemID)
    }

    /// Shows `route` now, or holds it until the router is ready.
    func receive(_ route: ReminderRoute) {
        if let router, router.isReadyForReminderRoutes {
            pendingRoute = nil
            router.open(route)
        } else {
            pendingRoute = route
        }
    }

    /// Runs a reminder button's action. Failures are logged: the app is in
    /// the background, so there's no one to show them to, and the
    /// reminder stays as it was.
    func perform(_ action: ReminderAction, itemIDs: [UUID]) async {
        guard let actionPerformer else { return }
        do {
            try await actionPerformer.perform(action, itemIDs: itemIDs)
        } catch {
            Self.logger.error("Reminder action \(action.rawValue, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Called by the router once it can show routes (after sign-in).
    func routerBecameReady() {
        guard let route = pendingRoute else { return }
        receive(route)
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let content = response.notification.request.content
        let itemIDs = LocalNotificationService.itemIDs(in: content.userInfo)
        if let action = ReminderAction(rawValue: response.actionIdentifier) {
            await perform(action, itemIDs: itemIDs)
            return
        }
        guard let route = Self.route(
            actionID: response.actionIdentifier,
            categoryID: content.categoryIdentifier,
            itemIDs: itemIDs
        ) else { return }
        await receive(route)
    }

    /// Reminders still show as a banner (with sound) while the app is open:
    /// the user may be on a screen that doesn't show the item.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
