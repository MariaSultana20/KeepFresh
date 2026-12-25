import Foundation

extension Notification.Name {
    /// Posted after items are used, thrown away or restored by Undo, so a
    /// list that's already on screen reloads (others reload on appear).
    static let itemsDidChange = Notification.Name("KeepFresh.itemsDidChange")
}

/// The UI side of Used / Thrown Away, shared by Details, Items and Home:
/// runs `ItemConsumptionService`, shows the toast with Undo, and tells
/// on-screen lists to reload. Errors from the action itself are thrown to
/// the caller, which shows them on its own screen; an Undo that fails
/// shows in a toast, because the screen that started it may be gone.
///
/// With a shopping list, using up the last batch of something offers
/// "Add to List" next to Undo, and Item Details can add to the list too.
/// Both live here so every screen with Used gets them without new wiring.
///
/// Once a Used toast has gone by itself, `ratingPrompt` may ask for a rating.
@MainActor
final class ItemConsumptionActions {

    private let service: ItemConsumptionService
    private let toastPresenter: ToastPresenter
    private let notificationCenter: NotificationCenter
    private let shoppingList: ShoppingListService?
    /// Read after a use to tell whether another batch is still in stock.
    private let stock: ItemRepository?
    /// Nil in demo, screenshot and test runs, which never ask.
    private let ratingPrompt: RatingPromptService?

    init(
        service: ItemConsumptionService,
        toastPresenter: ToastPresenter,
        shoppingList: ShoppingListService? = nil,
        stock: ItemRepository? = nil,
        ratingPrompt: RatingPromptService? = nil,
        notificationCenter: NotificationCenter = .default
    ) {
        self.service = service
        self.toastPresenter = toastPresenter
        self.shoppingList = shoppingList
        self.stock = stock
        self.ratingPrompt = ratingPrompt
        self.notificationCenter = notificationCenter
    }

    var canAddToShoppingList: Bool { shoppingList != nil }

    @discardableResult
    func consume(_ item: Item, amount: Double? = nil, kind: ItemEvent.Kind) async throws -> ConsumptionReceipt {
        let receipt = try await service.consume(item, amount: amount, kind: kind)
        await didConsume(receipt)
        return receipt
    }

    @discardableResult
    func consume(_ items: [Item], kind: ItemEvent.Kind) async throws -> ConsumptionReceipt {
        let receipt = try await service.consume(items, kind: kind)
        await didConsume(receipt)
        return receipt
    }

    private func didConsume(_ receipt: ConsumptionReceipt) async {
        notificationCenter.post(name: .itemsDidChange, object: self)
        let undo = ToastAction(title: "Undo") { [weak self] in
            Task { await self?.undo(receipt) }
        }
        var actions = [undo]
        if let restock = await itemToRestock(after: receipt) {
            actions.insert(ToastAction(title: "Add to List") { [weak self] in
                Task { await self?.addToShoppingList(restock) }
            }, at: 0)
        }
        // Never after Thrown Away: that's no moment to ask for praise.
        let onTimeout: (() -> Void)? = receipt.kind == .used
            ? { [ratingPrompt] in Task { await ratingPrompt?.askIfDue() } }
            : nil
        toastPresenter.show(message: receipt.confirmationMessage, actions: actions, onTimeout: onTimeout)
    }

    /// The used-up item to offer for the list, if any. A failed stock read
    /// only means no offer: the use itself already succeeded.
    private func itemToRestock(after receipt: ConsumptionReceipt) async -> Item? {
        guard shoppingList != nil, let stock, receipt.itemToRestock(remaining: []) != nil else { return nil }
        guard let remaining = try? await stock.fetchAll() else { return nil }
        return receipt.itemToRestock(remaining: remaining)
    }

    /// Adds `item` (name, category, amount) to the shopping list and says
    /// so in a toast; an existing line with the same name is reused.
    func addToShoppingList(_ item: Item) async {
        guard let shoppingList else { return }
        do {
            let result = try await shoppingList.add(item)
            switch result {
            case .added, .merged:
                toastPresenter.show(message: "\(item.name) added to your shopping list")
            case .alreadyOnList:
                toastPresenter.show(message: "\(item.name) is already on your list")
            }
        } catch {
            toastPresenter.show(message: error.localizedDescription)
        }
    }

    private func undo(_ receipt: ConsumptionReceipt) async {
        do {
            try await service.undo(receipt)
            notificationCenter.post(name: .itemsDidChange, object: self)
            toastPresenter.show(message: receipt.entries.count == 1 ? "Item restored" : "Items restored")
        } catch {
            toastPresenter.show(message: error.localizedDescription)
        }
    }
}
