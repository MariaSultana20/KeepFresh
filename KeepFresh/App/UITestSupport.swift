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

    static func makeCoordinator(window: UIWindow) -> AppCoordinator {
        // Animations add waiting and flakiness without testing anything.
        UIView.setAnimationsEnabled(false)
        let items = seed == .sample ? sampleItems() : []
        let shopping = seed == .sample ? sampleShoppingList() : []
        let events = seed == .sample ? sampleEvents() : []
        return AppCoordinator(
            window: window,
            itemRepository: InMemoryItemRepository(seedItems: items),
            eventRepository: InMemoryItemEventRepository(seedEvents: events),
            shoppingListRepository: InMemoryShoppingListRepository(seedItems: shopping),
            notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(),
            settingsStore: InMemorySettingsStore()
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

    /// This month's history: 3 used, 1 thrown away, so Home's Progress
    /// chip reads 75%. Dated now rather than days ago so every event stays
    /// in the current month, even on the 1st. The names don't match any
    /// sample item, so tests that look an item up in History aren't fooled.
    private static func sampleEvents() -> [ItemEvent] {
        let now = Date()
        func event(_ name: String, _ category: String, _ kind: ItemEvent.Kind,
                   _ status: ExpiryStatus, daysFromExpiry: Int) -> ItemEvent {
            ItemEvent(itemID: UUID(), itemName: name, category: category, quantity: 1, unit: .piece,
                      kind: kind, date: now, statusAtEvent: status, daysFromExpiry: daysFromExpiry)
        }
        return [
            event("Bananas", "Produce", .used, .expiringSoon, daysFromExpiry: 1),
            event("Sourdough", "Bakery", .used, .good, daysFromExpiry: 4),
            event("Spinach", "Produce", .used, .expiringSoon, daysFromExpiry: 0),
            event("Cheddar", "Dairy", .discarded, .expired, daysFromExpiry: -2),
        ]
    }

    private static func daysFromNow(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
    }
}
#endif
