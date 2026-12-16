import SwiftUI
import UIKit

/// Owns the Home tab's navigation stack within the signed-in tab bar shell.
@MainActor
final class HomeCoordinator {

    /// Bubbled up to AppCoordinator, which owns the actual modal
    /// presentation — mirrors `ProfileCoordinator.onSignOut`.
    var onAddItemTapped: (() -> Void)?

    /// Bubbled up so AppCoordinator can switch to Items with a filter.
    var onShowItems: ((ItemsFilter) -> Void)?
    /// Insights' "Change Reminder": AppCoordinator opens Settings › Default Reminder.
    var onChangeReminder: (() -> Void)?

    private let navigationController: UINavigationController
    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    private let settingsStore: SettingsStore
    private let notificationService: NotificationServiceProtocol
    private let productImageService: ProductImageServiceProtocol
    private let expiryPolicy: ExpiryPolicyProvider
    private let consumptionActions: ItemConsumptionActions
    private let openingActions: ItemOpeningActions?
    private weak var homeViewController: HomeViewController?

    init(
        navigationController: UINavigationController, user: AuthUser,
        itemRepository: ItemRepository, eventRepository: ItemEventRepository,
        settingsStore: SettingsStore,
        notificationService: NotificationServiceProtocol,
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
        homeViewController.onInsightsTapped = { [weak self] in self?.showInsights() }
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

    private func showInsights() {
        let view = InsightsView(
            viewModel: InsightsViewModel(repository: eventRepository),
            onSelectDay: { [weak self] day in self?.showHistory(day: day) },
            onChangeReminder: { [weak self] in self?.onChangeReminder?() },
            onShowHistory: { [weak self] in self?.showHistory(day: nil) }
        )
        let hostingController = UIHostingController(rootView: view)
        hostingController.title = "Insights"
        hostingController.navigationItem.largeTitleDisplayMode = .never
        navigationController.pushViewController(hostingController, animated: true)
    }

    private func showHistory(day: Date?) {
        let viewModel = HistoryViewModel(repository: eventRepository, day: day)
        navigationController.pushViewController(HistoryViewController(viewModel: viewModel), animated: true)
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
