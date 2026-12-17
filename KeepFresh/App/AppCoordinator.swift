import os
import UIKit

/// Root coordinator. Owns the window and decides whether the user sees the
/// auth flow or the signed-in app shell — nothing else should touch
/// `window.rootViewController` directly.
///
/// Signed in, the app shell is the five-tab `UITabBarController` from the
/// design spec: Home, Items, Add Item, Shopping, Settings. Add Item has
/// no screen of its own — `UITabBarControllerDelegate` intercepts its
/// selection below and presents `AddItemCoordinator` modally instead,
/// returning to whichever tab was active before (App Store/Music's "+" tab
/// pattern), rather than becoming the active tab itself. Home and Items also
/// each have their own "Add an item" empty-state button, which routes here
/// through the same `presentAddItem()` rather than duplicating the modal
/// presentation logic at each call site.
@MainActor
final class AppCoordinator: NSObject {

    private let window: UIWindow
    private let authService: AuthServiceProtocol
    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    private let shoppingListRepository: ShoppingListRepository
    private let shoppingListService: ShoppingListService
    private let notificationService: NotificationServiceProtocol
    private let productImageService: ProductImageServiceProtocol
    private let settingsStore: SettingsStore
    /// Re-plans every pending reminder. Requested after each item write
    /// (through the repository wrapper), each settings change and each
    /// return to the foreground, while signed in.
    private let reminderSync: ReminderSyncService
    private var isSignedIn = false
    /// Turns reminder taps into navigation; nil in demo/screenshot runs.
    private let notificationResponses: NotificationResponseHandler?
    private static let logger = Logger(subsystem: "com.maria.keepfresh", category: "Reminders")

    private var authCoordinator: AuthCoordinator?
    private var homeCoordinator: HomeCoordinator?
    private var itemsCoordinator: ItemsCoordinator?
    private var shoppingCoordinator: ShoppingCoordinator?
    private var settingsCoordinator: SettingsCoordinator?
    /// Retained only while the Add Item modal is on screen — released via
    /// `onFinished` once it dismisses. Without this the coordinator
    /// deallocates before the user can ever tap Save (see
    /// `AddItemCoordinator.onFinished`).
    private var addItemCoordinator: AddItemCoordinator?

    /// Held so `presentAddItem()` can present over it from any call site
    /// (the tab intercept below, or Home's/Items' "Add an item" buttons),
    /// not just from the `UITabBarControllerDelegate` callback.
    private weak var tabBarController: UITabBarController?

    /// Inert stand-in that occupies the Add Item tab slot. `UITabBarController`
    /// requires a real view controller per tab, but this one is never shown —
    /// `tabBarController(_:shouldSelect:)` intercepts the tap and presents
    /// `AddItemCoordinator` instead, then returns `false` so the tab bar's
    /// selection never actually moves onto it.
    private let addItemTabPlaceholder = UIViewController()

    /// Applies app-wide settings (appearance) as they change; lives as long
    /// as the coordinator.
    private var settingsObservation: Task<Void, Never>?

    /// Shows Used / Thrown Away confirmations (with Undo) above the tab
    /// bar, on the window, so they outlive the screen that triggered them.
    private let toastPresenter = ToastPresenter()

    private lazy var consumptionActions = ItemConsumptionActions(
        service: ItemConsumptionService(
            itemRepository: itemRepository, eventRepository: eventRepository, expiryPolicy: expiryPolicy
        ),
        toastPresenter: toastPresenter,
        shoppingList: shoppingListService,
        stock: itemRepository
    )

    /// Mark as Opened / Undo Opened on Item Details. Suggestions come from
    /// what the user picked before, then the bundled catalog.
    private lazy var openingActions = ItemOpeningActions(
        service: ItemOpeningService(
            itemRepository: itemRepository, settingsStore: settingsStore,
            catalog: BundledProductImageService.loadBundledCatalog()
        ),
        toastPresenter: toastPresenter
    )

    /// Every screen that shows a status reads the window from Settings
    /// through this when it renders.
    private var expiryPolicy: ExpiryPolicyProvider {
        { [settingsStore] in settingsStore.settings.expiryPolicy }
    }

    init(
        window: UIWindow,
        itemRepository: ItemRepository,
        eventRepository: ItemEventRepository,
        shoppingListRepository: ShoppingListRepository,
        authService: AuthServiceProtocol = FirebaseAuthService(),
        notificationService: NotificationServiceProtocol = LocalNotificationService(),
        productImageService: ProductImageServiceProtocol = BundledProductImageService(),
        settingsStore: SettingsStore,
        notificationResponses: NotificationResponseHandler? = nil
    ) {
        self.window = window
        self.notificationResponses = notificationResponses
        let reminderSync = ReminderSyncService(
            itemRepository: itemRepository, notificationService: notificationService, settingsStore: settingsStore
        )
        reminderSync.onError = { error in
            // Nothing for the user to do: the next sync tries again.
            Self.logger.error("Reminder sync failed: \(error.localizedDescription, privacy: .public)")
        }
        self.reminderSync = reminderSync
        self.itemRepository = ReminderSyncingItemRepository(wrapping: itemRepository) { [weak reminderSync] in
            reminderSync?.requestSync()
        }
        self.eventRepository = eventRepository
        self.shoppingListRepository = shoppingListRepository
        self.shoppingListService = ShoppingListService(repository: shoppingListRepository)
        self.authService = authService
        self.notificationService = notificationService
        self.productImageService = productImageService
        self.settingsStore = settingsStore
        super.init()
        toastPresenter.hostView = window
        toastPresenter.anchorView = { [weak self] in self?.tabBarController?.tabBar }
    }

    func start() {
        // A persisted session skips Sign In entirely rather than making
        // the user log in again every launch — see
        // AuthServiceProtocol.restoreSession() for why this has to be
        // awaited rather than read synchronously. The placeholder covers
        // the (normally near-instant, no network involved) gap while
        // that's in flight, so there's no flash of Sign In before
        // snapping to Home when a session does exist.
        applyAppearance(settingsStore.settings.appearance)
        observeSettings()
        notificationResponses?.router = self
        window.rootViewController = launchPlaceholder()
        window.makeKeyAndVisible()
        Task {
            if let user = await authService.restoreSession() {
                showSignedInInterface(for: user, animated: false)
            } else {
                showAuthFlow()
            }
        }
    }

    private func observeSettings() {
        settingsObservation = Task { [weak self] in
            guard let stream = self?.settingsStore.changes() else { return }
            for await settings in stream {
                self?.applyAppearance(settings.appearance)
                self?.requestReminderSync()
            }
        }
    }

    /// Sets the whole window's light/dark style, sheets and alerts included.
    private func applyAppearance(_ appearance: AppSettings.Appearance) {
        let style: UIUserInterfaceStyle = switch appearance {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        guard window.overrideUserInterfaceStyle != style else { return }
        window.overrideUserInterfaceStyle = style
    }

    /// Shown only for the brief window `restoreSession()` takes to check
    /// for a locally-cached session. Matches the plain background of
    /// `UILaunchScreen` in Info.plist so it reads as a continuation of
    /// the system launch screen rather than a distinct extra screen.
    private func launchPlaceholder() -> UIViewController {
        let viewController = UIViewController()
        viewController.view.backgroundColor = AppTheme.Color.background
        return viewController
    }

    /// The app came back to the foreground: days may have passed, so
    /// reminders that fired are topped up and the plan is redone.
    func sceneWillEnterForeground() {
        requestReminderSync()
    }

    /// Only while signed in, so the permission prompt never shows over
    /// Sign In.
    private func requestReminderSync() {
        guard isSignedIn else { return }
        reminderSync.requestSync()
    }

    private func showAuthFlow() {
        isSignedIn = false
        toastPresenter.dismissCurrent(animated: false)
        homeCoordinator = nil
        itemsCoordinator = nil
        shoppingCoordinator = nil
        settingsCoordinator = nil
        tabBarController = nil

        let navigationController = UINavigationController()
        navigationController.setNavigationBarHidden(true, animated: false)

        let coordinator = AuthCoordinator(
            navigationController: navigationController,
            authService: authService
        )
        coordinator.onAuthenticated = { [weak self] user in
            self?.showSignedInInterface(for: user)
        }
        authCoordinator = coordinator
        coordinator.start()

        window.rootViewController = navigationController
    }

    /// A backup opened from Files, Mail or AirDrop, waiting for sign-in.
    private var pendingBackupURL: URL?

    /// Shows the import preview for a backup file opened from another app,
    /// on the Settings tab. Before sign-in it waits; the file stays where
    /// iOS copied it until then.
    func openBackup(at url: URL) {
        guard isSignedIn, let tabBarController, let settingsCoordinator else {
            pendingBackupURL = url
            return
        }
        tabBarController.selectedIndex = 4
        settingsCoordinator.importBackup(from: url)
    }

    private func showSignedInInterface(for user: AuthUser, animated: Bool = true) {
        authCoordinator = nil
        isSignedIn = true
        requestReminderSync()

        let homeNavigationController = UINavigationController()
        let homeCoordinator = HomeCoordinator(
            navigationController: homeNavigationController, user: user,
            itemRepository: itemRepository, eventRepository: eventRepository,
            settingsStore: settingsStore,
            productImageService: productImageService, consumptionActions: consumptionActions,
            openingActions: openingActions, expiryPolicy: expiryPolicy
        )
        homeCoordinator.onAddItemTapped = { [weak self] in self?.presentAddItem() }
        // Home's shortcuts jump to the Items tab (index 1 in the tab order
        // below). AppCoordinator owns the tab bar, so the switch lives here.
        homeCoordinator.onShowItems = { [weak self] filter in self?.showItems(filter: filter) }
        homeCoordinator.onChangeReminder = { [weak self] in self?.showDefaultReminderSetting() }
        homeCoordinator.start()
        self.homeCoordinator = homeCoordinator

        let itemsNavigationController = UINavigationController()
        let itemsCoordinator = ItemsCoordinator(
            navigationController: itemsNavigationController,
            itemRepository: itemRepository,
            productImageService: productImageService, consumptionActions: consumptionActions,
            openingActions: openingActions, expiryPolicy: expiryPolicy
        )
        itemsCoordinator.onAddItemTapped = { [weak self] in self?.presentAddItem() }
        itemsCoordinator.start()
        self.itemsCoordinator = itemsCoordinator

        addItemTabPlaceholder.tabBarItem = UITabBarItem(
            title: "Add Item", image: UIImage(systemName: "plus.circle.fill"), tag: 2
        )

        let shoppingNavigationController = UINavigationController()
        let shoppingCoordinator = ShoppingCoordinator(
            navigationController: shoppingNavigationController, service: shoppingListService,
            itemRepository: itemRepository, productImageService: productImageService,
            settingsStore: settingsStore, toastPresenter: toastPresenter
        )
        shoppingCoordinator.start()
        self.shoppingCoordinator = shoppingCoordinator

        let settingsNavigationController = UINavigationController()
        let settingsCoordinator = SettingsCoordinator(
            navigationController: settingsNavigationController,
            user: user,
            authService: authService,
            itemRepository: itemRepository,
            eventRepository: eventRepository,
            notificationService: notificationService,
            settingsStore: settingsStore,
            shoppingListRepository: shoppingListRepository,
            productImageService: productImageService,
            toastPresenter: toastPresenter
        )
        settingsCoordinator.onDataImported = { [weak self] in
            self?.requestReminderSync()
        }
        settingsCoordinator.onSignOut = { [weak self] in
            self?.signOut()
        }
        settingsCoordinator.onAccountDeleted = { [weak self] in
            // The provider already ended the session; go straight to
            // sign-in without another signOut() round trip.
            self?.showAuthFlow()
        }
        settingsCoordinator.makeItemDetails = { [weak self] item in self?.makeItemDetails(for: item) }
        settingsCoordinator.onUserUpdated = { [weak self] updatedUser in
            self?.homeCoordinator?.update(user: updatedUser)
        }
        settingsCoordinator.start()
        self.settingsCoordinator = settingsCoordinator

        let tabBarController = UITabBarController()
        tabBarController.viewControllers = [
            homeNavigationController,
            itemsNavigationController,
            addItemTabPlaceholder,
            shoppingNavigationController,
            settingsNavigationController,
        ]
        tabBarController.tabBar.tintColor = AppTheme.Color.primary
        tabBarController.delegate = self
        self.tabBarController = tabBarController

        window.setRootViewController(tabBarController, animated: animated)
        // A reminder tapped at launch (or during Sign In) opens now.
        notificationResponses?.routerBecameReady()
        if let url = pendingBackupURL {
            pendingBackupURL = nil
            openBackup(at: url)
        }
    }

    /// Presents the Add Item modal over the current tab bar shell. Shared by
    /// the Add Item tab intercept and by Home's/Items' own "Add an item"
    /// buttons so there's exactly one place that knows how that modal gets
    /// presented.
    /// Switches to the Items tab narrowed to `filter` (from Home).
    private func showItems(filter: ItemsFilter) {
        tabBarController?.selectedIndex = 1
        itemsCoordinator?.show(filter: filter)
    }

    /// Switches to the Settings tab on the Default Reminder list (from Insights).
    private func showDefaultReminderSetting() {
        tabBarController?.selectedIndex = 4
        settingsCoordinator?.showDefaultReminder()
    }

    private func presentAddItem() {
        guard let tabBarController else { return }
        let coordinator = AddItemCoordinator(
            presentingViewController: tabBarController,
            itemRepository: itemRepository,
            productImageService: productImageService,
            settings: settingsStore.settings
        ) { [weak self] item in
            self?.showItemDetails(for: item)
        }
        coordinator.onFinished = { [weak self] in self?.addItemCoordinator = nil }
        addItemCoordinator = coordinator
        coordinator.start()
    }

    /// Pushes the newly added item's Details page onto whichever tab was
    /// active when Add Item was tapped, once the modal has finished
    /// dismissing — the App Store/Music "add it, then land on the thing
    /// you just added" pattern, matching Home's/Items' own row-tap
    /// navigation to the same screen.
    private func showItemDetails(for item: Item) {
        guard let navigationController = tabBarController?.selectedViewController as? UINavigationController else { return }
        navigationController.pushViewController(makeItemDetails(for: item), animated: true)
    }

    private func makeItemDetails(for item: Item) -> ItemDetailsViewController {
        ItemDetailsViewController(
            item: item, itemRepository: itemRepository,
            productImageService: productImageService, consumptionActions: consumptionActions,
            openingActions: openingActions, expiryPolicy: expiryPolicy
        )
    }

    private func signOut() {
        Task {
            do {
                try await authService.signOut()
                showAuthFlow()
            } catch {
                presentSignOutError(error)
            }
        }
    }

    /// A failed sign-out leaves the signed-in UI on screen rather than
    /// navigating to the auth flow as if it had succeeded — against
    /// `MockAuthService` this path was unreachable (`signOut()` never
    /// threw), but a real backend can genuinely fail here, and silently
    /// treating that as success would leave the user believing they're
    /// signed out while the app is still in a signed-in state.
    private func presentSignOutError(_ error: Error) {
        let message = (error as? AuthError)?.errorDescription ?? error.localizedDescription
        let alert = UIAlertController(
            title: "Couldn't Sign Out",
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        window.rootViewController?.present(alert, animated: true)
    }

}

extension AppCoordinator: UITabBarControllerDelegate {
    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        guard viewController === addItemTabPlaceholder else { return true }
        presentAddItem()
        return false
    }
}

extension UIWindow {
    /// Cross-fades to a new root view controller instead of an abrupt swap.
    func setRootViewController(_ viewController: UIViewController, animated: Bool) {
        guard animated else {
            rootViewController = viewController
            return
        }
        UIView.transition(with: self, duration: 0.3, options: .transitionCrossDissolve) {
            self.rootViewController = viewController
        }
    }
}

// MARK: - Reminder taps

extension AppCoordinator: ReminderRouting {

    var isReadyForReminderRoutes: Bool {
        isSignedIn && tabBarController != nil
    }

    func open(_ route: ReminderRoute) {
        guard let tabBarController else { return }
        // The tap is a deliberate "show me this", so it wins over a sheet
        // (Add Item, an editor) left open when the app went to the background.
        if tabBarController.presentedViewController != nil {
            tabBarController.dismiss(animated: false)
            addItemCoordinator = nil
        }
        switch route {
        case .expiringSoon:
            showItems(filter: .status(.expiringSoon))
        case .item(let id):
            Task { await openItem(id: id) }
        }
    }

    /// Home tab, back to its root, then the item's Details: the same place
    /// a tap on Home's row would land.
    private func openItem(id: UUID) async {
        let item: Item?
        do {
            item = try await itemRepository.item(id: id)
        } catch {
            Self.logger.error("Couldn't open reminder item: \(error.localizedDescription, privacy: .public)")
            toastPresenter.show(message: "Couldn't open this item")
            return
        }
        guard let item else {
            // Used up or deleted after the reminder was scheduled.
            toastPresenter.show(message: "This item was removed")
            return
        }
        tabBarController?.selectedIndex = 0
        (tabBarController?.selectedViewController as? UINavigationController)?.popToRootViewController(animated: false)
        showItemDetails(for: item)
    }
}
