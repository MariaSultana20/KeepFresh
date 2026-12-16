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
@MainActor
final class ItemConsumptionActions {

    private let service: ItemConsumptionService
    private let toastPresenter: ToastPresenter
    private let notificationCenter: NotificationCenter

    init(
        service: ItemConsumptionService,
        toastPresenter: ToastPresenter,
        notificationCenter: NotificationCenter = .default
    ) {
        self.service = service
        self.toastPresenter = toastPresenter
        self.notificationCenter = notificationCenter
    }

    @discardableResult
    func consume(_ item: Item, amount: Double? = nil, kind: ItemEvent.Kind) async throws -> ConsumptionReceipt {
        let receipt = try await service.consume(item, amount: amount, kind: kind)
        didConsume(receipt)
        return receipt
    }

    @discardableResult
    func consume(_ items: [Item], kind: ItemEvent.Kind) async throws -> ConsumptionReceipt {
        let receipt = try await service.consume(items, kind: kind)
        didConsume(receipt)
        return receipt
    }

    private func didConsume(_ receipt: ConsumptionReceipt) {
        notificationCenter.post(name: .itemsDidChange, object: self)
        toastPresenter.show(message: receipt.confirmationMessage, actionTitle: "Undo") { [weak self] in
            Task { await self?.undo(receipt) }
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
