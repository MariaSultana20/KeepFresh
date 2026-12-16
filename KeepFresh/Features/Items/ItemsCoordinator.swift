import UIKit

/// Owns the Items tab's navigation stack. Wired to real data (list only —
/// search, category grouping, and filter/sort are still ahead, see the
/// accompanying review) and now pushes Item Details on a row tap.
@MainActor
final class ItemsCoordinator {

    /// Bubbled up to AppCoordinator, which owns the actual modal
    /// presentation — mirrors `ProfileCoordinator.onSignOut`.
    var onAddItemTapped: (() -> Void)?

    private let navigationController: UINavigationController
    private let itemRepository: ItemRepository
    private let notificationService: NotificationServiceProtocol
    private let productImageService: ProductImageServiceProtocol
    private let expiryPolicy: ExpiryPolicyProvider
    private let consumptionActions: ItemConsumptionActions
    private let openingActions: ItemOpeningActions?
    private weak var itemsViewController: ItemsViewController?

    init(
        navigationController: UINavigationController,
        itemRepository: ItemRepository, notificationService: NotificationServiceProtocol,
        productImageService: ProductImageServiceProtocol,
        consumptionActions: ItemConsumptionActions,
        openingActions: ItemOpeningActions? = nil,
        expiryPolicy: @escaping ExpiryPolicyProvider = { .default }
    ) {
        self.consumptionActions = consumptionActions
        self.openingActions = openingActions
        self.expiryPolicy = expiryPolicy
        self.navigationController = navigationController
        self.itemRepository = itemRepository
        self.notificationService = notificationService
        self.productImageService = productImageService
    }

    func start() {
        navigationController.tabBarItem = UITabBarItem(
            title: "Items", image: UIImage(systemName: "list.bullet"), tag: 1
        )
        let itemsViewController = ItemsViewController(
            itemRepository: itemRepository, notificationService: notificationService,
            consumptionActions: consumptionActions, expiryPolicy: expiryPolicy
        )
        itemsViewController.onAddItemTapped = { [weak self] in self?.onAddItemTapped?() }
        itemsViewController.onItemSelected = { [weak self] item in self?.showItemDetails(for: item) }
        navigationController.setViewControllers([itemsViewController], animated: false)
        self.itemsViewController = itemsViewController
    }

    /// Shows the list narrowed to `filter`, popping any pushed screen.
    func show(filter: ItemsFilter) {
        navigationController.popToRootViewController(animated: false)
        itemsViewController?.apply(filter: filter)
    }

    private func showItemDetails(for item: Item) {
        let detailsViewController = ItemDetailsViewController(
            item: item, itemRepository: itemRepository, notificationService: notificationService,
            productImageService: productImageService, consumptionActions: consumptionActions,
            openingActions: openingActions, expiryPolicy: expiryPolicy
        )
        navigationController.pushViewController(detailsViewController, animated: true)
    }
}
