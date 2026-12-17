import UIKit

/// Owns the Shopping tab: the list, the edit sheet, and the tab badge
/// (the number of things still to buy).
@MainActor
final class ShoppingCoordinator {

    private let navigationController: UINavigationController
    private let service: ShoppingListService
    private let viewModel: ShoppingListViewModel
    private var badgeObserver: NSObjectProtocol?

    init(navigationController: UINavigationController, service: ShoppingListService) {
        self.navigationController = navigationController
        self.service = service
        self.viewModel = ShoppingListViewModel(service: service)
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
