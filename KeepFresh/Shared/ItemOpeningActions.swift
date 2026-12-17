import Foundation

/// The UI side of Mark as Opened, like `ItemConsumptionActions` is for Used
/// and Thrown Away: runs `ItemOpeningService`, shows the toast with Undo,
/// and tells on-screen lists to reload. Errors from the action itself are
/// thrown to the caller, which shows them on its own screen; an Undo that
/// fails shows in a toast, because the screen that started it may be gone.
@MainActor
final class ItemOpeningActions {

    private let service: ItemOpeningService
    private let toastPresenter: ToastPresenter
    private let notificationCenter: NotificationCenter

    init(
        service: ItemOpeningService,
        toastPresenter: ToastPresenter,
        notificationCenter: NotificationCenter = .default
    ) {
        self.service = service
        self.toastPresenter = toastPresenter
        self.notificationCenter = notificationCenter
    }

    func suggestedDays(for item: Item) -> Int {
        service.suggestedDays(for: item)
    }

    @discardableResult
    func open(_ item: Item, days: Int, on date: Date, splitOne: Bool = false) async throws -> OpeningReceipt {
        let receipt = try await service.open(item, days: days, on: date, splitOne: splitOne)
        notificationCenter.post(name: .itemsDidChange, object: self)
        toastPresenter.show(message: receipt.confirmationMessage, actionTitle: "Undo") { [weak self] in
            Task { await self?.undo(receipt) }
        }
        return receipt
    }

    func item(id: UUID) async throws -> Item? {
        try await service.item(id: id)
    }

    /// "Undo Opened" from the menu. Returns the saved item.
    func clearOpened(_ item: Item) async throws -> Item {
        let sealed = try await service.clearOpened(item)
        notificationCenter.post(name: .itemsDidChange, object: self)
        toastPresenter.show(message: "\(item.name) uses its printed date again")
        return sealed
    }

    private func undo(_ receipt: OpeningReceipt) async {
        do {
            try await service.undo(receipt)
            notificationCenter.post(name: .itemsDidChange, object: self)
            toastPresenter.show(message: "\(receipt.original.name) is no longer opened")
        } catch {
            toastPresenter.show(message: error.localizedDescription)
        }
    }
}
