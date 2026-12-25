import UIKit

/// Owns the Home tab's navigation stack within the tab bar shell.
@MainActor
final class HomeCoordinator {

    /// Bubbled up to AppCoordinator, which owns the actual modal
    /// presentation — mirrors `ProfileCoordinator.onSignOut`.
    var onAddItemTapped: (() -> Void)?

    /// Bubbled up so AppCoordinator can switch to Items with a filter.
    var onShowItems: ((ItemsFilter) -> Void)?
    /// Builds Settings' Default Reminder picker for Progress' "Change
    /// Reminder". Home pushes it on its own stack so Back returns to Progress.
    var makeDefaultReminderPicker: (() -> UIViewController?)?

    private let navigationController: UINavigationController
    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    private let productImageService: ProductImageServiceProtocol
    private let expiryPolicy: ExpiryPolicyProvider
    private let consumptionActions: ItemConsumptionActions
    private let openingActions: ItemOpeningActions?
    private weak var homeViewController: HomeViewController?

    init(
        navigationController: UINavigationController,
        itemRepository: ItemRepository, eventRepository: ItemEventRepository,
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
        self.eventRepository = eventRepository
        self.productImageService = productImageService
    }

    func start() {
        navigationController.tabBarItem = UITabBarItem(
            title: "Home", image: UIImage(systemName: "house.fill"), tag: 0
        )
        let homeViewController = HomeViewController(
            itemRepository: itemRepository, eventRepository: eventRepository,
            consumptionActions: consumptionActions, expiryPolicy: expiryPolicy
        )
        homeViewController.onAddItemTapped = { [weak self] in self?.onAddItemTapped?() }
        homeViewController.onItemSelected = { [weak self] item in self?.showItemDetails(for: item) }
        homeViewController.onShowItems = { [weak self] filter in self?.onShowItems?(filter) }
        homeViewController.onCalendarTapped = { [weak self] in self?.showCalendar() }
        homeViewController.onShowHistory = { [weak self] day in self?.showHistory(day: day) }
        homeViewController.onChangeReminder = { [weak self] in self?.showDefaultReminderPicker() }
        self.homeViewController = homeViewController
        navigationController.setViewControllers([homeViewController], animated: false)
    }

    private func showCalendar() {
        let viewModel = ExpiryCalendarViewModel(itemRepository: itemRepository, expiryPolicy: expiryPolicy)
        let calendarViewController = ExpiryCalendarViewController(viewModel: viewModel)
        calendarViewController.onItemSelected = { [weak self] item in self?.showItemDetails(for: item) }
        navigationController.pushViewController(calendarViewController, animated: true)
    }

    /// Switches Home to a side: Overview before a reminder opens an item
    /// (so Back lands where a row tap would), Progress for screenshots.
    func showSection(_ section: HomeSectionSwitch.Section) {
        homeViewController?.select(section, animated: false)
    }

    private func showDefaultReminderPicker() {
        guard let picker = makeDefaultReminderPicker?() else { return }
        navigationController.pushViewController(picker, animated: true)
    }

    private func showHistory(day: Date?) {
        let viewModel = HistoryViewModel(repository: eventRepository, day: day)
        navigationController.pushViewController(HistoryViewController(viewModel: viewModel), animated: true)
    }

    private func showItemDetails(for item: Item) {
        let detailsViewController = ItemDetailsViewController(
            item: item, itemRepository: itemRepository,
            productImageService: productImageService, consumptionActions: consumptionActions,
            openingActions: openingActions, expiryPolicy: expiryPolicy
        )
        navigationController.pushViewController(detailsViewController, animated: true)
    }
}
