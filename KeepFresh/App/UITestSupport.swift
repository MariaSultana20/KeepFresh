#if DEBUG
import UIKit

/// Launch mode for the `KeepFreshUITests` target. Debug builds only.
///
/// A UI test launches the app with `-uiTesting` (and optionally
/// `-uiTestSeed sample`) to get the real coordinators and screens on
/// in-memory fakes: nothing touches the on-disk SwiftData store, settings
/// start from defaults on every launch, and the in-memory notification
/// service never shows the system permission alert. Each test therefore
/// starts from the same known state.
@MainActor
enum UITestSupport {

    enum Seed: String {
        /// No items, no history, an empty shopping list.
        case empty
        /// A small fixed set covering every expiry status.
        case sample
    }

    /// True when launched with `-uiTesting`.
    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTesting")
    }

    /// The data to start with, from `-uiTestSeed <empty|sample>`; `empty`
    /// when absent or unknown.
    static var seed: Seed {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flagIndex = arguments.firstIndex(of: "-uiTestSeed"), flagIndex + 1 < arguments.count else {
            return .empty
        }
        return Seed(rawValue: arguments[flagIndex + 1]) ?? .empty
    }

    /// `-uiTestFirstRun`: behave like a new install (welcome screen, reminder
    /// offer). Without it the introductions count as already shown.
    static var isFirstRun: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTestFirstRun")
    }

    /// `-uiTestTips`: TipKit tips on, none seen yet. Off otherwise, so they
    /// don't move the content other tests look at.
    static var showsTips: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTestTips")
    }

    static func makeCoordinator(window: UIWindow) -> AppCoordinator {
        // Animations add waiting and flakiness without testing anything.
        UIView.setAnimationsEnabled(false)
        let items = seed == .sample ? sampleItems() : []
        let shopping = seed == .sample ? sampleShoppingList() : []
        return AppCoordinator(
            window: window,
            itemRepository: InMemoryItemRepository(seedItems: items),
            eventRepository: InMemoryItemEventRepository(),
            shoppingListRepository: InMemoryShoppingListRepository(seedItems: shopping),
            notificationService: InMemoryNotificationService(),
            permissionProvider: isFirstRun
                ? FakeNotificationPermissionProvider(current: .notSetUp)
                : SystemNotificationPermissionProvider(),
            productImageService: InMemoryProductImageService(),
            settingsStore: InMemorySettingsStore(),
            firstRunStore: isFirstRun ? InMemoryFirstRunStore() : InMemoryFirstRunStore.completed()
        )
    }

    /// Names and dates the UI tests rely on: keep `KeepFreshUITests/Support/SampleData.swift` in step.
    private static func sampleItems() -> [Item] {
        [
            Item(name: "Yogurt", category: "Dairy", quantity: 1, unit: .piece,
                 purchaseDate: daysFromNow(-8), expiryDate: daysFromNow(-1), reminderDaysBefore: 1),
            // Two batches of the same product, so Items shows a group.
            Item(name: "Milk", category: "Dairy", quantity: 1, unit: .liter,
                 purchaseDate: daysFromNow(-2), expiryDate: daysFromNow(2), reminderDaysBefore: 1),
            Item(name: "Milk", category: "Dairy", quantity: 1, unit: .liter,
                 purchaseDate: daysFromNow(0), expiryDate: daysFromNow(12), reminderDaysBefore: 1),
            Item(name: "Chicken Breast", category: "Meat & Seafood", quantity: 500, unit: .gram,
                 purchaseDate: daysFromNow(-1), expiryDate: daysFromNow(3),
                 note: "For Friday dinner.", reminderDaysBefore: 1),
            Item(name: "Basmati Rice", category: "Pantry", quantity: 2, unit: .kilogram,
                 purchaseDate: daysFromNow(-10), expiryDate: daysFromNow(200), reminderDaysBefore: 30),
            Item(name: "Frozen Peas", category: "Frozen", quantity: 1, unit: .pack,
                 purchaseDate: daysFromNow(-5), expiryDate: daysFromNow(60), reminderDaysBefore: 7),
        ]
    }

    private static func sampleShoppingList() -> [ShoppingListItem] {
        [
            ShoppingListItem(name: "Eggs", quantity: 12, unit: .piece, createdAt: daysFromNow(-1)),
            ShoppingListItem(name: "Butter", category: "Dairy", isChecked: true,
                             createdAt: daysFromNow(-2), checkedAt: daysFromNow(0)),
        ]
    }

    private static func daysFromNow(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
    }
}
#endif
