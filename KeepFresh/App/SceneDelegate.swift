import SwiftData
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?
    private var appCoordinator: AppCoordinator?
    /// Only while the store can't be opened.
    private var storeRecoveryCoordinator: StoreRecoveryCoordinator?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        guard let appDelegate = UIApplication.shared.delegate as? AppDelegate else {
            fatalError("SceneDelegate requires AppDelegate to own the SwiftData store")
        }

        let window = UIWindow(windowScene: windowScene)
        self.window = window

        #if DEBUG
        // KeepFreshUITests: the real app on in-memory fakes (UITestSupport).
        if UITestSupport.isActive {
            let coordinator = UITestSupport.makeCoordinator(window: window)
            appCoordinator = coordinator
            coordinator.start()
            return
        }
        #endif

        // Automated screenshot capture (scripts/capture-screenshots.sh) runs
        // the app with -screenshotMode to render one seeded screen in
        // isolation, on in-memory fakes instead of SwiftData. This
        // branch is dead code in normal use — nothing else sets that flag.
        if ScreenshotSupport.isActive, ScreenshotSupport.requestedScreen == "demo" {
            // Full interactive app (real coordinators and navigation) on
            // in-memory fakes — used to record walkthrough videos.
            let coordinator = DemoSupport.makeCoordinator(window: window)
            appCoordinator = coordinator
            coordinator.start()
            DemoSupport.openRequestedScreen(in: window, coordinator: coordinator)
            openBackups(in: connectionOptions.urlContexts)
            return
        }
        if ScreenshotSupport.isActive {
            window.rootViewController = ScreenshotRouter.makeRoot()
            window.makeKeyAndVisible()
            return
        }

        // Tries again if launch couldn't open the store: a background launch
        // before the first unlock fails only until the iPhone is unlocked.
        switch appDelegate.openStore() {
        case .success(let container):
            startApp(in: window, container: container, appDelegate: appDelegate)
            // Launched by opening a backup from Files, Mail or AirDrop.
            openBackups(in: connectionOptions.urlContexts)
        case .failure(let error):
            let recovery = StoreRecoveryCoordinator(
                window: window, store: appDelegate, error: error, notificationService: LocalNotificationService()
            )
            recovery.onRecovered = { [weak self, weak window, unowned appDelegate] container in
                guard let self, let window else { return }
                self.storeRecoveryCoordinator = nil
                self.startApp(in: window, container: container, appDelegate: appDelegate)
            }
            storeRecoveryCoordinator = recovery
            recovery.start()
        }
    }

    private func startApp(in window: UIWindow, container: ModelContainer, appDelegate: AppDelegate) {
        let context = container.mainContext
        let coordinator = AppCoordinator(
            window: window,
            itemRepository: SwiftDataItemRepository(modelContext: context),
            eventRepository: SwiftDataItemEventRepository(modelContext: context),
            shoppingListRepository: SwiftDataShoppingListRepository(modelContext: context),
            notificationService: LocalNotificationService(),
            settingsStore: appDelegate.settingsStore,
            notificationResponses: appDelegate.notificationResponseHandler,
            ratingPromptStore: UserDefaultsRatingPromptStore()
        )
        appCoordinator = coordinator
        coordinator.start()
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        appCoordinator?.sceneWillEnterForeground()
    }

    /// A backup file opened from another app goes to the import preview;
    /// the app handles no other URLs.
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        openBackups(in: URLContexts)
    }

    private func openBackups(in contexts: Set<UIOpenURLContext>) {
        guard let url = contexts.first?.url, Self.isBackupFile(url) else { return }
        appCoordinator?.openBackup(at: url)
    }

    private static func isBackupFile(_ url: URL) -> Bool {
        url.isFileURL && url.pathExtension.lowercased() == BackupCoder.fileExtension
    }
}

// MARK: - Screenshot capture support

/// Deterministic, seeded entry point used only for automated screenshot
/// capture (see `scripts/capture-screenshots.sh`). Completely inert in
/// normal use: `SceneDelegate` only consults it when the process is launched
/// with `-screenshotMode`, so the shipping app never touches any of this. It
/// lets each screen be rendered in isolation against in-memory fakes — no
/// SwiftData, no notification permission prompt — so
/// captures are reliable and reproducible. Lives here rather than in its own
/// file so it needs no separate Xcode target-membership wiring.
enum ScreenshotSupport {

    /// True when launched with `-screenshotMode` (added by the capture
    /// script's `simctl launch`).
    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains("-screenshotMode")
    }

    /// The single screen to render, from `-screenshotScreen <name>`.
    /// Defaults to `home` if absent.
    static var requestedScreen: String {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flagIndex = arguments.firstIndex(of: "-screenshotScreen"),
              flagIndex + 1 < arguments.count
        else { return "home" }
        return arguments[flagIndex + 1]
    }
}

/// Builds a fully-wired root view controller for a single named screen,
/// backed by seeded in-memory fakes. Kept separate from `AppCoordinator` so
/// production navigation stays untouched.
@MainActor
enum ScreenshotRouter {

    static func makeRoot() -> UIViewController {
        // One seed array shared by the repository and the notification
        // service — regenerating it would mint fresh UUIDs, so preloaded
        // reminders would reference items the repository doesn't contain and
        // the Notifications screen couldn't resolve them.
        let seed = seedItems()
        let repository = InMemoryItemRepository(seedItems: seed)
        let notifications = InMemoryNotificationService()
        notifications.preload(seed)
        // Fake image service so screenshot/preview captures never hit the
        // network — the editor and details screens stay deterministic.
        let productImages = InMemoryProductImageService()

        switch ScreenshotSupport.requestedScreen {
        case "items":
            return tabBar(selectedIndex: 1, repository: repository, notifications: notifications)

        case "notifications":
            return tabBar(selectedIndex: 3, repository: repository, notifications: notifications)

        case "settings":
            return tabBar(selectedIndex: 4, repository: repository, notifications: notifications)

        case "addItem":
            // An item whose short purchase→expiry window disables the longer
            // reminder presets — showcases the reminder-window validation and
            // its explanatory caption.
            let sample = Item(
                name: "Whole Milk", category: "Dairy", quantity: 1, unit: .liter,
                purchaseDate: daysFromNow(0), expiryDate: daysFromNow(3), reminderDaysBefore: 1
            )
            let viewModel = ItemEditorViewModel(
                itemRepository: repository,
                productImageService: productImages, existingItem: sample
            )
            return wrappedInNavigation(ItemEditorViewController(viewModel: viewModel))

        case "newItem":
            // The real Add flow: a host screen that presents the editor via
            // AddItemCoordinator (so pushes like the category picker work),
            // in Add mode with the seeded items' categories available.
            return AddItemHostViewController(
                repository: repository, notifications: notifications, productImages: productImages
            )

        case "itemDetails":
            let details = ItemDetailsViewController(
                item: seed[1], itemRepository: repository,
                productImageService: productImages,
                consumptionActions: ItemConsumptionActions(
                    service: ItemConsumptionService(
                        itemRepository: repository, eventRepository: InMemoryItemEventRepository()
                    ),
                    toastPresenter: ToastPresenter()
                )
            )
            return wrappedInNavigation(details)

        case "home":
            fallthrough
        default:
            return tabBar(selectedIndex: 0, repository: repository, notifications: notifications)
        }
    }

    /// Mirrors `AppCoordinator`'s tab shell (Home, Items, Add,
    /// Shopping, Settings) so tabbed screens capture with authentic
    /// chrome, then selects the requested tab.
    private static func tabBar(
        selectedIndex: Int, repository: ItemRepository, notifications: NotificationServiceProtocol
    ) -> UITabBarController {
        let home = TabRootNavigationController(rootViewController: HomeViewController(itemRepository: repository))
        home.tabBarItem = UITabBarItem(title: "Home", image: UIImage(systemName: "house.fill"), tag: 0)

        let items = TabRootNavigationController(rootViewController: ItemsViewController(itemRepository: repository))
        items.tabBarItem = UITabBarItem(title: "Items", image: UIImage(systemName: "list.bullet"), tag: 1)

        let addPlaceholder = UIViewController()
        addPlaceholder.tabBarItem = UITabBarItem(title: "Add Item", image: UIImage(systemName: "plus.circle.fill"), tag: 2)

        let shopping = TabRootNavigationController()
        let shoppingCoordinator = ShoppingCoordinator(
            navigationController: shopping,
            service: ShoppingListService(repository: InMemoryShoppingListRepository()),
            itemRepository: repository, productImageService: BundledProductImageService(),
            settingsStore: InMemorySettingsStore()
        )
        shoppingCoordinator.start()

        let settings = TabRootNavigationController()
        let settingsCoordinator = SettingsCoordinator(
            navigationController: settings,
            itemRepository: repository, eventRepository: InMemoryItemEventRepository(),
            notificationService: notifications, settingsStore: InMemorySettingsStore()
        )
        settingsCoordinator.start()

        let tabBarController = UITabBarController()
        tabBarController.viewControllers = [home, items, addPlaceholder, shopping, settings]
        tabBarController.tabBar.tintColor = AppTheme.Color.primary
        tabBarController.selectedIndex = selectedIndex
        return tabBarController
    }

    private static func wrappedInNavigation(_ viewController: UIViewController) -> UINavigationController {
        let navigationController = UINavigationController(rootViewController: viewController)
        navigationController.navigationBar.prefersLargeTitles = false
        return navigationController
    }

    /// A representative inventory spanning every expiry status and several
    /// categories, with dates anchored to "now" so statuses stay correct
    /// whenever the capture runs. Pictures come from the bundled catalog,
    /// as they would after a real save.
    private static func seedItems() -> [Item] {
        let catalog = BundledProductImageService.loadBundledCatalog()
        return [
            Item(name: "Greek Yogurt", category: "Dairy", quantity: 2, unit: .piece,
                 purchaseDate: daysFromNow(-10), expiryDate: daysFromNow(-2), reminderDaysBefore: 1),
            Item(name: "Whole Milk", category: "Dairy", quantity: 1, unit: .liter,
                 purchaseDate: daysFromNow(-1), expiryDate: daysFromNow(2), reminderDaysBefore: 1),
            // A second batch, so Items shows a same-name group.
            Item(name: "Whole Milk", category: "Dairy", quantity: 2, unit: .liter,
                 purchaseDate: daysFromNow(0), expiryDate: daysFromNow(9), reminderDaysBefore: 1),
            Item(name: "Orange Juice", category: "Beverages", quantity: 1, unit: .liter,
                 purchaseDate: daysFromNow(-2), expiryDate: daysFromNow(4), reminderDaysBefore: 2),
            Item(name: "Sourdough Bread", category: "Bakery", quantity: 1, unit: .piece,
                 purchaseDate: daysFromNow(-1), expiryDate: daysFromNow(20), reminderDaysBefore: 7),
            Item(name: "Pork Sausages", category: "Meat & Seafood", quantity: 6, unit: .piece,
                 purchaseDate: daysFromNow(-1), expiryDate: daysFromNow(6), reminderDaysBefore: 2),
            Item(name: "Shampoo", category: "Personal Care", quantity: 1, unit: .piece,
                 purchaseDate: daysFromNow(-30), expiryDate: daysFromNow(120), reminderDaysBefore: 14),
            Item(name: "Ibuprofen", category: "Medicine", quantity: 1, unit: .box,
                 purchaseDate: daysFromNow(-30), expiryDate: daysFromNow(300), reminderDaysBefore: 30),
        ].map { item in
            var item = item
            item.imageData = catalog.match(item.name)?.image.flatMap { UIImage(named: $0)?.pngData() }
            return item
        }
    }

    private static func daysFromNow(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
    }
}

/// Seeded demo of the full app for recording walkthrough videos
/// (`-screenshotMode -screenshotScreen demo`). Inert in normal use.
@MainActor
enum DemoSupport {

    /// The items the demo started with; `openRequestedScreen` opens one.
    private static var seed: [Item] = []

    static func makeCoordinator(window: UIWindow) -> AppCoordinator {
        let seed = seedItems()
        Self.seed = seed
        if ProcessInfo.processInfo.arguments.contains("-demoScreen") {
            // Store screenshots show 9:41 in the status bar; greet to match.
            HomeGreeting.now = {
                Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: Date()) ?? Date()
            }
        }
        let notifications = InMemoryNotificationService()
        notifications.preload(seed)
        return AppCoordinator(
            window: window,
            itemRepository: InMemoryItemRepository(seedItems: seed),
            eventRepository: InMemoryItemEventRepository(seedEvents: seedEvents()),
            shoppingListRepository: InMemoryShoppingListRepository(seedItems: seedShoppingList()),
            notificationService: notifications,
            productImageService: BundledProductImageService(),
            settingsStore: InMemorySettingsStore()
        )
    }

    /// Opens the screen named by `-demoScreen <name>` the way a user would
    /// reach it, for App Store screenshots (`capture-screenshots.sh`, store
    /// mode): home (default), items, details, calendar, insights, shopping.
    static func openRequestedScreen(in window: UIWindow, coordinator: AppCoordinator) {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flagIndex = arguments.firstIndex(of: "-demoScreen"), flagIndex + 1 < arguments.count else { return }
        let screen = arguments[flagIndex + 1]
        // After the first layout pass, so pushes land on a visible stack.
        DispatchQueue.main.async {
            guard let tabBarController = window.rootViewController as? UITabBarController else { return }
            let home = (tabBarController.viewControllers?.first as? UINavigationController)?
                .viewControllers.first as? HomeViewController
            switch screen {
            case "items":
                tabBarController.selectedIndex = 1
            case "shopping":
                tabBarController.selectedIndex = 3
            case "calendar":
                home?.onCalendarTapped?()
            case "insights":
                // Insights is Home's Progress side.
                home?.select(.progress, animated: false)
            case "details":
                // Has a photo, a note and expires this week.
                if let item = seed.first(where: { $0.name == "Fresh Milk" }) {
                    coordinator.open(.item(item.id))
                }
            default:
                break
            }
        }
    }

    /// A few things to buy, one already in the cart.
    private static func seedShoppingList() -> [ShoppingListItem] {
        [
            ShoppingListItem(name: "Eggs", quantity: 12, unit: .piece, createdAt: daysFromNow(-1)),
            ShoppingListItem(name: "Dates (Medjool)", category: "Pantry", createdAt: daysFromNow(-1)),
            ShoppingListItem(name: "Fresh Coriander", createdAt: daysFromNow(0)),
            ShoppingListItem(name: "Plain Yogurt (Dahi)", category: "Dairy", quantity: 1, unit: .piece,
                             isChecked: true, createdAt: daysFromNow(-2), checkedAt: daysFromNow(0)),
        ]
    }

    /// A Muslim household's kitchen: halal meat, iftar staples, and South
    /// Asian / Middle Eastern pantry items, spread across every status.
    private static func seedItems() -> [Item] {
        let catalog = BundledProductImageService.loadBundledCatalog()
        return [
            Item(name: "Plain Yogurt (Dahi)", category: "Dairy", quantity: 1, unit: .piece,
                 purchaseDate: daysFromNow(-9), expiryDate: daysFromNow(-1), reminderDaysBefore: 1),
            Item(name: "Halal Chicken Breast", category: "Meat & Seafood", quantity: 1, unit: .kilogram,
                 purchaseDate: daysFromNow(-1), expiryDate: daysFromNow(1),
                 note: "From the halal butcher. Marinate for chicken biryani.", reminderDaysBefore: 1),
            Item(name: "Hummus", category: "Pantry", quantity: 1, unit: .piece,
                 purchaseDate: daysFromNow(-3), expiryDate: daysFromNow(2), reminderDaysBefore: 1),
            Item(name: "Fresh Milk", category: "Dairy", quantity: 2, unit: .liter,
                 purchaseDate: daysFromNow(-1), expiryDate: daysFromNow(3),
                 note: "For chai after Fajr.", reminderDaysBefore: 1),
            // More batches of the same product, so Items shows groups.
            Item(name: "Fresh Milk", category: "Dairy", quantity: 1, unit: .liter,
                 purchaseDate: daysFromNow(0), expiryDate: daysFromNow(10), reminderDaysBefore: 1),
            Item(name: "Fresh Milk", category: "Dairy", quantity: 1, unit: .liter,
                 purchaseDate: daysFromNow(0), expiryDate: daysFromNow(17), reminderDaysBefore: 2),
            Item(name: "Halal Chicken Breast", category: "Meat & Seafood", quantity: 500, unit: .gram,
                 purchaseDate: daysFromNow(0), expiryDate: daysFromNow(6), reminderDaysBefore: 1),
            Item(name: "Basmati Rice", category: "Pantry", quantity: 2, unit: .kilogram,
                 purchaseDate: daysFromNow(-2), expiryDate: daysFromNow(300), reminderDaysBefore: 30),
            // One item today and three on day 2, so the week strip has busy
            // and quiet days.
            Item(name: "Orange Juice", category: "Beverages", quantity: 1, unit: .liter,
                 purchaseDate: daysFromNow(-6), expiryDate: daysFromNow(0), reminderDaysBefore: 1),
            Item(name: "Paneer", category: "Dairy", quantity: 250, unit: .gram,
                 purchaseDate: daysFromNow(-4), expiryDate: daysFromNow(2), reminderDaysBefore: 1),
            Item(name: "Pita Bread", category: "Bakery", quantity: 1, unit: .pack,
                 purchaseDate: daysFromNow(-2), expiryDate: daysFromNow(2), reminderDaysBefore: 1),
            // Calendar dots beyond this week.
            Item(name: "Cheddar Cheese", category: "Dairy", quantity: 400, unit: .gram,
                 purchaseDate: daysFromNow(-3), expiryDate: daysFromNow(22), reminderDaysBefore: 3),
            Item(name: "Eggs", category: "Dairy", quantity: 12, unit: .piece,
                 purchaseDate: daysFromNow(-1), expiryDate: daysFromNow(27), reminderDaysBefore: 3),
            Item(name: "Naan Bread", category: "Bakery", quantity: 4, unit: .piece,
                 purchaseDate: daysFromNow(0), expiryDate: daysFromNow(4), reminderDaysBefore: 1),
            Item(name: "Halal Lamb Chops", category: "Meat & Seafood", quantity: 800, unit: .gram,
                 purchaseDate: daysFromNow(-1), expiryDate: daysFromNow(5),
                 note: "Jumu'ah family dinner.", reminderDaysBefore: 2),
            Item(name: "Mango Juice", category: "Beverages", quantity: 1, unit: .liter,
                 purchaseDate: daysFromNow(-2), expiryDate: daysFromNow(14), reminderDaysBefore: 3),
            Item(name: "Samosas", category: "Frozen", quantity: 24, unit: .piece,
                 purchaseDate: daysFromNow(-5), expiryDate: daysFromNow(40),
                 note: "Stocking up for iftar.", reminderDaysBefore: 7),
            Item(name: "Medjool Dates", category: "Pantry", quantity: 1, unit: .kilogram,
                 purchaseDate: daysFromNow(-4), expiryDate: daysFromNow(60),
                 note: "To open the fast in Ramadan.", reminderDaysBefore: 14),
            Item(name: "Frozen Paratha", category: "Frozen", quantity: 2, unit: .pack,
                 purchaseDate: daysFromNow(-6), expiryDate: daysFromNow(75), reminderDaysBefore: 7),
            Item(name: "Basmati Rice", category: "Pantry", quantity: 5, unit: .kilogram,
                 purchaseDate: daysFromNow(-20), expiryDate: daysFromNow(210), reminderDaysBefore: 30),
            Item(name: "Red Lentils (Masoor Dal)", category: "Pantry", quantity: 2, unit: .kilogram,
                 purchaseDate: daysFromNow(-15), expiryDate: daysFromNow(240), reminderDaysBefore: 30),
            Item(name: "Honey", category: "Pantry", quantity: 1, unit: .piece,
                 purchaseDate: daysFromNow(-30), expiryDate: daysFromNow(365), reminderDaysBefore: 30),
        ].map { item in
            var item = item
            item.imageData = catalog.match(item.name)?.image.flatMap { UIImage(named: $0)?.pngData() }
            return item
        }
    }

    private static func daysFromNow(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
    }

    /// About four months of Used / Thrown Away history so Home's Progress
    /// card and Insights have something to show. Deterministic: the same
    /// pattern repeats every 30 days, slightly better each month.
    private static func seedEvents() -> [ItemEvent] {
        // (name, category, days ago within the cycle, used?, days from expiry)
        let pattern: [(String, String, Int, Bool, Int)] = [
            ("Fresh Milk", "Dairy", 1, true, 2),
            ("Naan Bread", "Bakery", 2, true, 0),
            ("Halal Chicken Breast", "Meat & Seafood", 4, true, 1),
            ("Bread", "Bakery", 5, false, -2),
            ("Hummus", "Pantry", 7, true, 3),
            ("Plain Yogurt (Dahi)", "Dairy", 9, false, -1),
            ("Spinach", "Produce", 11, false, -4),
            ("Mango Juice", "Beverages", 13, true, 6),
            ("Fresh Milk", "Dairy", 15, true, 1),
            ("Bread", "Bakery", 18, false, 0),
            ("Halal Lamb Chops", "Meat & Seafood", 20, true, 2),
            ("Coriander", "Produce", 23, false, -3),
            ("Samosas", "Frozen", 26, true, 12),
        ]
        var events: [ItemEvent] = []
        for cycle in 0..<4 {
            for (index, entry) in pattern.enumerated() {
                let (name, category, daysAgo, used, daysFromExpiry) = entry
                // Older months throw away a little more.
                let isUsed = used && !(cycle >= 2 && index % 4 == 0)
                let event = ItemEvent(
                    itemID: UUID(), itemName: name, category: category, quantity: 1, unit: .piece,
                    kind: isUsed ? .used : .discarded, date: daysFromNow(-(daysAgo + cycle * 30)),
                    statusAtEvent: daysFromExpiry < 0 ? .expired : (daysFromExpiry <= 3 ? .expiringSoon : .good),
                    daysFromExpiry: daysFromExpiry
                )
                events.append(event)
            }
        }
        return events.filter { $0.date <= Date() }.sorted { $0.date > $1.date }
    }
}

/// Screenshot-mode-only host that presents the Add Item sheet through its
/// real coordinator once on screen. Tapping the background re-presents it
/// after a Save/Cancel, so the flow can be exercised repeatedly.
@MainActor
private final class AddItemHostViewController: UIViewController {

    private let repository: ItemRepository
    private let notifications: NotificationServiceProtocol
    private let productImages: ProductImageServiceProtocol
    private var coordinator: AddItemCoordinator?
    private var hasPresented = false

    init(repository: ItemRepository, notifications: NotificationServiceProtocol, productImages: ProductImageServiceProtocol) {
        self.repository = repository
        self.notifications = notifications
        self.productImages = productImages
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.Color.background
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(presentEditor)))
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasPresented else { return }
        hasPresented = true
        presentEditor()
    }

    @objc private func presentEditor() {
        guard coordinator == nil else { return }
        let coordinator = AddItemCoordinator(
            presentingViewController: self, itemRepository: repository,
            productImageService: productImages
        )
        coordinator.onFinished = { [weak self] in self?.coordinator = nil }
        self.coordinator = coordinator
        coordinator.start()
    }
}
