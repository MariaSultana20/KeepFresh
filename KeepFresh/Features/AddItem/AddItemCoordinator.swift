import UIKit
import VisionKit

/// Owns presenting (and dismissing) the Add Item tab's modal. The Add Item
/// tab is never actually selected as the active tab — AppCoordinator
/// intercepts the tap via UITabBarControllerDelegate and calls this
/// instead — per the IA spec: "The Add Item tab presents the editor in a
/// modal UINavigationController and returns to the previously selected tab
/// after save or cancel."
///
/// Presents the real `ItemEditorViewController` in Add mode. Also reusable
/// for Edit — pass the item to edit as `existingItem` (Item Details does
/// this for its own Edit action) and, if the caller needs the saved item
/// back rather than just a dismissal, an `onSaved` closure. Pass a
/// `prefill` to open Add with a known product filled in (Buy Again).
@MainActor
final class AddItemCoordinator {

    private weak var presentingViewController: UIViewController?
    private let itemRepository: ItemRepository
    private let productImageService: ProductImageServiceProtocol
    private let existingItem: Item?
    private let prefill: ItemPrefill?
    /// Called after a successful save, once the modal has finished
    /// dismissing. Item Details passes this so it can update its own
    /// displayed fields without a separate re-fetch; AppCoordinator passes
    /// this to push the new item's Details page (App Store/Music-style
    /// "add it, then land on the thing you just added").
    private let onSaved: ((Item) -> Void)?

    /// Called once the modal has fully dismissed, whether by Save or
    /// Cancel — after `onSaved` above, if that also fired. Owners
    /// (AppCoordinator, ItemDetailsViewController) MUST set this and use
    /// it to release their strong reference to this coordinator: nothing
    /// else keeps it alive, and without a strong reference the coordinator
    /// is deallocated the instant `start()` returns, silently breaking
    /// both Save and Cancel — see the commit that added this comment.
    var onFinished: (() -> Void)?

    private weak var navigationController: UINavigationController?
    private weak var editorViewController: ItemEditorViewController?
    /// Camera/library presenter; kept here because it's the picker's delegate.
    private let photoPicker = ItemPhotoPicker()
    private let settings: AppSettings
    /// Reads label photos for Scan Label. Made on first use, so opening
    /// the form doesn't load the text recogniser or the language model.
    private let makeLabelScanService: () -> LabelScanServiceProtocol
    private lazy var labelScanService = makeLabelScanService()

    init(
        presentingViewController: UIViewController,
        itemRepository: ItemRepository,
        productImageService: ProductImageServiceProtocol,
        existingItem: Item? = nil,
        prefill: ItemPrefill? = nil,
        settings: AppSettings = AppSettings(),
        labelScanService: @escaping () -> LabelScanServiceProtocol = { LabelScanService() },
        onSaved: ((Item) -> Void)? = nil
    ) {
        self.settings = settings
        self.makeLabelScanService = labelScanService
        self.presentingViewController = presentingViewController
        self.itemRepository = itemRepository
        self.productImageService = productImageService
        self.existingItem = existingItem
        self.prefill = prefill
        self.onSaved = onSaved
    }

    func start() {
        let viewModel = ItemEditorViewModel(
            itemRepository: itemRepository,
            productImageService: productImageService, existingItem: existingItem,
            prefill: prefill, settings: settings
        )
        // Before the editor loads: it picks the Scan Label button's menu
        // (photo only) or tap (live camera) from this.
        viewModel.offersLiveLabelScanner = DataScannerViewController.isSupported && DataScannerViewController.isAvailable
        viewModel.onSaved = { [weak self] item in
            self?.finish { self?.onSaved?(item) }
        }
        viewModel.onCancel = { [weak self] in
            self?.finish()
        }
        viewModel.onAskMerge = { [weak self, weak viewModel] existing, quantity, unit in
            guard let self, let viewModel else { return }
            showMergePrompt(existing: existing, quantity: quantity, unit: unit, viewModel: viewModel)
        }
        let editorViewController = ItemEditorViewController(viewModel: viewModel)
        let navigationController = UINavigationController(rootViewController: editorViewController)
        viewModel.onChooseCategory = { [weak self] current, focusSearch in
            self?.showCategoryPicker(current: current, focusSearch: focusSearch)
        }
        viewModel.onChoosePhoto = { [weak self, weak viewModel] source in
            guard let self, let navigationController = self.navigationController else { return }
            photoPicker.present(source, from: navigationController) { data in
                viewModel?.setUserPhoto(data)
            }
        }
        viewModel.onScanLabel = { [weak self, weak viewModel] source in
            guard let self, let viewModel else { return }
            scanLabel(from: source, viewModel: viewModel)
        }
        self.navigationController = navigationController
        self.editorViewController = editorViewController
        presentingViewController?.present(navigationController, animated: true)
    }

    /// Scan Label: get a photo of the label, then let the view model fill
    /// the form from it. The scanned photo is only read, never kept as the
    /// item's picture.
    private func scanLabel(from source: LabelScanSource, viewModel: ItemEditorViewModel) {
        guard let navigationController else { return }
        let service = labelScanService
        // Loads the language model while the user frames the photo.
        service.prewarm()
        switch source {
        case .library: scanLabelPhoto(.library, viewModel: viewModel)
        case .camera: scanLabelPhoto(.camera, viewModel: viewModel)
        case .liveCamera:
            Task { [weak self, weak viewModel] in
                guard let self, let viewModel,
                      await photoPicker.requestCameraAccess(for: .labelScan, from: navigationController)
                else { return }
                presentLiveLabelScanner(viewModel: viewModel)
            }
        }
    }

    /// A photo of the label, taken or chosen, read in one go.
    private func scanLabelPhoto(_ source: ItemPhotoSource, viewModel: ItemEditorViewModel) {
        guard let navigationController else { return }
        let service = labelScanService
        photoPicker.presentForLabelScan(source, from: navigationController) { [weak viewModel] image in
            viewModel?.readLabel { try await service.scan(image) }
        }
    }

    /// The live camera scanner. Done runs the full read (the language
    /// model may name the product better) once, then fills the form.
    private func presentLiveLabelScanner(viewModel: ItemEditorViewModel) {
        guard let navigationController else { return }
        let service = labelScanService
        let scanner = LabelScannerViewController { service.readRules($0) }
        scanner.onDone = { [weak scanner, weak viewModel] lines, reading in
            scanner?.dismiss(animated: true)
            viewModel?.readLabel {
                reading.result(improvedBy: await service.read(lines))
            }
        }
        scanner.onCancel = { [weak scanner] in
            scanner?.dismiss(animated: true)
        }
        scanner.onChooseFromLibrary = { [weak self, weak scanner, weak viewModel] in
            scanner?.dismiss(animated: true) { [weak self, weak viewModel] in
                guard let self, let viewModel else { return }
                self.scanLabelPhoto(.library, viewModel: viewModel)
            }
        }
        navigationController.present(scanner, animated: true)
    }

    /// Pushes the searchable category picker inside the modal's own stack
    /// (back returns to the form); picking pops and fills the form.
    private func showCategoryPicker(current: String, focusSearch: Bool) {
        let pickerViewModel = CategoryPickerViewModel(itemRepository: itemRepository, selectedCategory: current)
        let picker = CategoryPickerViewController(viewModel: pickerViewModel)
        picker.focusSearchOnAppear = focusSearch
        picker.onSelect = { [weak self] category in
            guard let self else { return }
            editorViewController?.setCategory(category)
            navigationController?.popViewController(animated: true)
        }
        navigationController?.pushViewController(picker, animated: true)
    }

    /// "You already have Milk expiring Dec 20": add to that batch, keep a
    /// separate one, or go back to the form. Shown by Save in Add mode
    /// when the new item matches a batch by name, expiry day and unit.
    private func showMergePrompt(existing: Item, quantity: Double, unit: Item.Unit, viewModel: ItemEditorViewModel) {
        let date = ItemsGroup.shortDate(existing.expiryDate)
        let alert = UIAlertController(
            title: "You already have \(existing.name) expiring \(date)",
            message: "Add this to it, or keep it as a separate batch with its own reminder.",
            preferredStyle: .alert
        )
        let amount = "\(Item.formatQuantity(quantity)) \(unit.displayName)"
        let merge = UIAlertAction(title: "Add \(amount) to It", style: .default) { _ in
            viewModel.mergePendingSave()
        }
        alert.addAction(merge)
        alert.addAction(UIAlertAction(title: "Keep Separate", style: .default) { _ in
            viewModel.savePendingSeparately()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
            viewModel.cancelPendingSave()
        })
        alert.preferredAction = merge
        navigationController?.present(alert, animated: true)
    }

    /// Single exit path for both Save and Cancel. Dismisses first, runs
    /// `completion` (e.g. the saved-item callback) only once the dismiss
    /// animation has actually finished — never racing a push/pop from that
    /// callback against the modal's own transition — then tells the owner
    /// this coordinator is done so it can release its strong reference.
    private func finish(completion: (() -> Void)? = nil) {
        presentingViewController?.dismiss(animated: true) { [weak self] in
            completion?()
            self?.onFinished?()
        }
    }
}
