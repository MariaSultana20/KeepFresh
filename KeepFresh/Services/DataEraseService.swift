import Foundation

/// Settings › Erase All Data: removes everything KeepFresh stored on this
/// iPhone. That is items (with their photos), Used / Thrown Away history,
/// the shopping list, scheduled reminders and preferences, so the app is
/// back to a fresh install.
///
/// Every step runs even if an earlier one fails: the user asked for
/// everything to go, so as much goes as can. Reminders are always
/// cancelled and settings always reset. The first error is rethrown so
/// the screen can say something didn't go.
@MainActor
final class DataEraseService {

    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    private let shoppingListRepository: ShoppingListRepository
    private let notificationService: NotificationServiceProtocol
    private let settingsStore: SettingsStore

    init(
        itemRepository: ItemRepository,
        eventRepository: ItemEventRepository,
        shoppingListRepository: ShoppingListRepository,
        notificationService: NotificationServiceProtocol,
        settingsStore: SettingsStore
    ) {
        self.itemRepository = itemRepository
        self.eventRepository = eventRepository
        self.shoppingListRepository = shoppingListRepository
        self.notificationService = notificationService
        self.settingsStore = settingsStore
    }

    func eraseAll() async throws {
        var firstError: Error?
        func attempt(_ step: () async throws -> Void) async {
            do { try await step() } catch { firstError = firstError ?? error }
        }
        await attempt { try await itemRepository.deleteAll() }
        await attempt { try await eventRepository.deleteAll() }
        await attempt { try await shoppingListRepository.deleteAll() }
        notificationService.cancelAll()
        settingsStore.reset()
        if let firstError { throw firstError }
    }
}
