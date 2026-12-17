import UIKit

/// Owns the Shopping tab: the list, the edit sheet, the tab badge (the
/// number of things still to buy) and Add to KeepFresh, which opens one
/// Add Item form per checked line.
@MainActor
final class ShoppingCoordinator {

    private let navigationController: UINavigationController
    private let service: ShoppingListService
    private let viewModel: ShoppingListViewModel
    private var badgeObserver: NSObjectProtocol?

    private let itemRepository: ItemRepository
    private let productImageService: ProductImageServiceProtocol
    private let settingsStore: SettingsStore
    private let toastPresenter: ToastPresenter?
    /// Held while an Add Item form from the list is on screen.
    private var addItemCoordinator: AddItemCoordinator?
    private var restockFlow: ShoppingRestockFlow?

    init(
        navigationController: UINavigationController,
        service: ShoppingListService,
        itemRepository: ItemRepository,
        productImageService: ProductImageServiceProtocol,
        settingsStore: SettingsStore,
        toastPresenter: ToastPresenter? = nil
    ) {
        self.navigationController = navigationController
        self.service = service
        self.viewModel = ShoppingListViewModel(service: service)
        self.itemRepository = itemRepository
        self.productImageService = productImageService
        self.settingsStore = settingsStore
        self.toastPresenter = toastPresenter
    }

    deinit {
        if let badgeObserver { NotificationCenter.default.removeObserver(badgeObserver) }
    }

    func start() {
        navigationController.tabBarItem = UITabBarItem(
            title: "Shopping", image: UIImage(systemName: "cart"), selectedImage: UIImage(systemName: "cart.fill")
        )
        navigationController.tabBarItem.tag = 3
        let listViewController = ShoppingListViewController(viewModel: viewModel)
        listViewController.onEditItem = { [weak self] item in self?.showEditor(for: item) }
        listViewController.onAddCheckedToKeepFresh = { [weak self] lines in self?.addToKeepFresh(lines) }
        navigationController.setViewControllers([listViewController], animated: false)

        badgeObserver = NotificationCenter.default.addObserver(
            forName: .shoppingListDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshBadge() }
        }
        refreshBadge()
    }

    /// The badge reads its own copy of the list so it is right even before
    /// the tab is first opened.
    private func refreshBadge() {
        Task { [weak self] in
            guard let self else { return }
            let count = (try? await service.items().filter { !$0.isChecked }.count) ?? 0
            navigationController.tabBarItem.badgeValue = count == 0 ? nil : "\(count)"
        }
    }

    // MARK: Add to KeepFresh

    private func addToKeepFresh(_ lines: [ShoppingListItem]) {
        guard restockFlow == nil, !lines.isEmpty else { return }
        restockFlow = ShoppingRestockFlow(lines: lines, service: service)
        presentNextAddItem()
    }

    private func presentNextAddItem() {
        guard let flow = restockFlow else { return }
        guard let line = flow.next() else {
            finishRestock()
            return
        }
        let settings = settingsStore.settings
        var saved = false
        let coordinator = AddItemCoordinator(
            presentingViewController: navigationController.tabBarController ?? navigationController,
            itemRepository: itemRepository,
            productImageService: productImageService,
            prefill: ItemPrefill(shoppingLine: line, defaultUnit: settings.defaultUnit),
            settings: settings
        ) { _ in saved = true }
        coordinator.onFinished = { [weak self] in
            guard let self else { return }
            addItemCoordinator = nil
            guard saved else {
                flow.stop()
                finishRestock()
                return
            }
            Task {
                do {
                    try await flow.didSaveCurrent()
                    self.presentNextAddItem()
                } catch {
                    // The item is in KeepFresh; only the list line stayed.
                    flow.stop()
                    self.finishRestock()
                    self.toastPresenter?.show(message: error.localizedDescription)
                }
            }
        }
        addItemCoordinator = coordinator
        coordinator.start()
    }

    private func finishRestock() {
        if let summary = restockFlow?.summary { toastPresenter?.show(message: summary) }
        restockFlow = nil
    }

    // MARK: Edit

    private func showEditor(for item: ShoppingListItem) {
        let editor = ShoppingItemEditViewController(item: item)
        let sheet = UINavigationController(rootViewController: editor)
        sheet.sheetPresentationController?.detents = [.medium(), .large()]
        sheet.sheetPresentationController?.prefersGrabberVisible = true
        editor.onCancel = { [weak sheet] in sheet?.dismiss(animated: true) }
        editor.onSave = { [weak self, weak sheet, weak editor] edited in
            guard let self else { return }
            Task {
                do {
                    try await self.viewModel.update(edited)
                    sheet?.dismiss(animated: true)
                } catch {
                    let alert = UIAlertController(
                        title: "Couldn't Save", message: error.localizedDescription, preferredStyle: .alert
                    )
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    editor?.present(alert, animated: true)
                }
            }
        }
        navigationController.present(sheet, animated: true)
    }
}
