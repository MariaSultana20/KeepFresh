import UIKit

/// Owns the Home tab's navigation stack within the signed-in tab bar shell.
@MainActor
final class HomeCoordinator {

    /// Bubbled up to AppCoordinator, which owns the actual modal
    /// presentation — mirrors `ProfileCoordinator.onSignOut`.
    var onAddItemTapped: (() -> Void)?

    /// Bubbled up so AppCoordinator can switch to Items with a filter.
    var onShowItems: ((ItemsFilter) -> Void)?

    private let navigationController: UINavigationController
    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    private let settingsStore: SettingsStore
    private let notificationService: NotificationServiceProtocol
    private let productImageService: ProductImageServiceProtocol
    private let expiryPolicy: ExpiryPolicyProvider
    private let consumptionActions: ItemConsumptionActions
    private weak var homeViewController: HomeViewController?

    init(
        navigationController: UINavigationController, user: AuthUser,
        itemRepository: ItemRepository, eventRepository: ItemEventRepository,
        settingsStore: SettingsStore,
        notificationService: NotificationServiceProtocol,
        productImageService: ProductImageServiceProtocol,
        consumptionActions: ItemConsumptionActions,
        expiryPolicy: @escaping ExpiryPolicyProvider = { .default }
    ) {
        self.consumptionActions = consumptionActions
        self.expiryPolicy = expiryPolicy
        self.navigationController = navigationController
        self.itemRepository = itemRepository
        self.eventRepository = eventRepository
        self.settingsStore = settingsStore
        self.notificationService = notificationService
        self.productImageService = productImageService
        self._initialUser = user
    }

    private let _initialUser: AuthUser

    func start() {
        navigationController.tabBarItem = UITabBarItem(
            title: "Home", image: UIImage(systemName: "house.fill"), tag: 0
        )
        let homeViewController = HomeViewController(
            user: _initialUser, itemRepository: itemRepository, eventRepository: eventRepository,
            settingsStore: settingsStore, consumptionActions: consumptionActions, expiryPolicy: expiryPolicy
        )
        homeViewController.onAddItemTapped = { [weak self] in self?.onAddItemTapped?() }
        homeViewController.onItemSelected = { [weak self] item in self?.showItemDetails(for: item) }
        homeViewController.onShowItems = { [weak self] filter in self?.onShowItems?(filter) }
        homeViewController.onCalendarTapped = { [weak self] in self?.showCalendar() }
        self.homeViewController = homeViewController
        navigationController.setViewControllers([homeViewController], animated: false)
    }

    func update(user: AuthUser) {
        homeViewController?.update(user: user)
    }

    private func showCalendar() {
        let viewModel = ExpiryCalendarViewModel(itemRepository: itemRepository, expiryPolicy: expiryPolicy)
        let calendarViewController = ExpiryCalendarViewController(viewModel: viewModel)
        calendarViewController.onItemSelected = { [weak self] item in self?.showItemDetails(for: item) }
        navigationController.pushViewController(calendarViewController, animated: true)
    }

    private func showItemDetails(for item: Item) {
        let detailsViewController = ItemDetailsViewController(
            item: item, itemRepository: itemRepository, notificationService: notificationService,
            productImageService: productImageService, consumptionActions: consumptionActions,
            expiryPolicy: expiryPolicy
        )
        navigationController.pushViewController(detailsViewController, animated: true)
    }
}
