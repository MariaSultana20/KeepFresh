import Foundation

/// Puts a decoded `Backup` into the app's stores.
///
/// - Merge (the default) keeps everything on this phone and adds what the
///   backup has: an item present in both takes whichever copy was edited
///   last (`updatedAt`); history and shopping lines are added when missing.
///   Settings stay as they are.
/// - Replace makes this phone match the backup, settings included.
///
/// Replace writes the backup first and removes the leftovers after, so a
/// failure halfway leaves extra data behind, never less.
@MainActor
struct BackupImporter {

    enum Mode {
        case merge
        case replace
    }

    struct Result: Equatable {
        var itemsImported = 0
        var eventsImported = 0
        var shoppingImported = 0
        var replacedAll = false
        var itemsTotal = 0

        /// "Imported 42 items"; "Already up to date" when nothing changed;
        /// after Replace All, how many items this iPhone now has.
        var summary: String {
            if replacedAll {
                return "Restored backup · \(itemsTotal == 1 ? "1 item" : "\(itemsTotal) items")"
            }
            return switch itemsImported {
            case 0 where eventsImported + shoppingImported == 0: "Already up to date"
            case 0: "Imported history and shopping list"
            case 1: "Imported 1 item"
            default: "Imported \(itemsImported) items"
            }
        }
    }

    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    private let shoppingListRepository: ShoppingListRepository?
    private let settingsStore: SettingsStore
    private let productImageService: ProductImageServiceProtocol?
    private let notificationCenter: NotificationCenter

    init(
        itemRepository: ItemRepository,
        eventRepository: ItemEventRepository,
        shoppingListRepository: ShoppingListRepository?,
        settingsStore: SettingsStore,
        productImageService: ProductImageServiceProtocol? = nil,
        notificationCenter: NotificationCenter = .default
    ) {
        self.itemRepository = itemRepository
        self.eventRepository = eventRepository
        self.shoppingListRepository = shoppingListRepository
        self.settingsStore = settingsStore
        self.productImageService = productImageService
        self.notificationCenter = notificationCenter
    }

    func importBackup(_ backup: Backup, mode: Mode) async throws -> Result {
        var result = Result()

        // Items
        let localItems = Dictionary(try await itemRepository.fetchAll().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for var item in backup.items {
            if mode == .merge, let local = localItems[item.id], local.updatedAt >= item.updatedAt { continue }
            if item.imageData == nil, !item.hasUserPhoto {
                item.imageData = await productImageService?.imageData(forProductNamed: item.name)
            }
            try await itemRepository.save(item)
            result.itemsImported += 1
        }

        // History. A record never changes once written, so one already
        // here (same id) is the same record.
        let localEvents = Set(try await eventRepository.allEvents().map(\.id))
        for event in backup.events where !localEvents.contains(event.id) {
            try await eventRepository.record(event)
            result.eventsImported += 1
        }

        // Shopping list
        let localLines = Set(try await shoppingListRepository?.allItems().map(\.id) ?? [])
        if let shoppingListRepository {
            for line in backup.shoppingList where mode == .replace || !localLines.contains(line.id) {
                try await shoppingListRepository.save(line)
                if !localLines.contains(line.id) { result.shoppingImported += 1 }
            }
        }

        if mode == .replace {
            let itemIDs = Set(backup.items.map(\.id))
            for id in localItems.keys where !itemIDs.contains(id) {
                try await itemRepository.delete(id: id)
            }
            let eventIDs = Set(backup.events.map(\.id))
            for id in localEvents where !eventIDs.contains(id) {
                try await eventRepository.delete(id: id)
            }
            let lineIDs = Set(backup.shoppingList.map(\.id))
            try await shoppingListRepository?.delete(ids: Array(localLines.subtracting(lineIDs)))
            settingsStore.update { $0 = backup.settings }
            result.replacedAll = true
            result.itemsTotal = backup.items.count
        }

        notificationCenter.post(name: .itemsDidChange, object: nil)
        notificationCenter.post(name: .shoppingListDidChange, object: nil)
        return result
    }
}
