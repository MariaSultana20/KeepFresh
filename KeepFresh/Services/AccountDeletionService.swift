import Foundation

/// Deletes the user's account and everything KeepFresh stored for it on
/// this device: items (with their photos), Used / Thrown Away history,
/// the shopping list, scheduled reminders and preferences, so the next person to sign in starts from the defaults.
///
/// Order matters. The provider account goes first, because that's the
/// step that can be refused (an old sign-in needs re-authentication). If it
/// fails, nothing local has been touched and the user can try again. Only
/// once the account is gone is local data wiped.
@MainActor
final class AccountDeletionService {

    private let authService: AuthServiceProtocol
    private let itemRepository: ItemRepository
    private let notificationService: NotificationServiceProtocol
    private let settingsStore: SettingsStore?
    private let eventRepository: ItemEventRepository?
    private let shoppingListRepository: ShoppingListRepository?

    init(
        authService: AuthServiceProtocol,
        itemRepository: ItemRepository,
        notificationService: NotificationServiceProtocol,
        settingsStore: SettingsStore? = nil,
        eventRepository: ItemEventRepository? = nil,
        shoppingListRepository: ShoppingListRepository? = nil
    ) {
        self.shoppingListRepository = shoppingListRepository
        self.eventRepository = eventRepository
        self.settingsStore = settingsStore
        self.authService = authService
        self.itemRepository = itemRepository
        self.notificationService = notificationService
    }

    func deleteAccount() async throws {
        try await authService.deleteAccount()
        // Reminders are cancelled even if wiping items fails: the account
        // is already gone, so none of them should fire.
        defer {
            notificationService.cancelAll()
            settingsStore?.reset()
        }
        try await itemRepository.deleteAll()
        try await eventRepository?.deleteAll()
        try await shoppingListRepository?.deleteAll()
    }
}
