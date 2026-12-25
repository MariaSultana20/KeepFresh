import UIKit

/// Full-screen detail view for a single `Item` — pushed from a row tap in
/// either Items or Home's "Expiring Soon" section (see `ItemRowView`'s
/// `.touchUpInside` target-action). Matches the mockup's Item Details
/// layout: an icon well and status badge up top, then each field as its
/// own labeled row. Used and Thrown Away (how items normally leave stock)
/// are the actions at the bottom; Edit sits in the nav bar and Delete, kept
/// for mistakes, in its `…` menu. The mockup uses this same layout for both
/// a normal and an already-expired item, so this screen doesn't branch on
/// status beyond the color/text `ExpiryStatus` already drives everywhere
/// else in the app — an expired item just renders its existing red state.
///
/// Tapping the picture opens the same photo menu as the editor (Take Photo,
/// Choose from Library, Remove Photo). Changes here save straight away;
/// Remove asks first, since it discards the user's own photo.
///
/// When the user has other batches of the same product (`ItemGrouping`),
/// an Other Batches section lists them; tapping one swaps this screen for
/// that batch. Buy Again in the `…` menu opens Add with the product filled
/// in but never its expiry date.
final class ItemDetailsViewController: UIViewController {

    private var item: Item
    private let itemRepository: ItemRepository
    private let expiryPolicy: ExpiryPolicyProvider
    private let productImageService: ProductImageServiceProtocol
    private let consumptionActions: ItemConsumptionActions
    /// Mark as Opened / Undo Opened; nil hides both (previews, tests).
    private let openingActions: ItemOpeningActions?
    private let feedbackGenerator = UINotificationFeedbackGenerator()
    /// Retained only while the Edit modal is on screen — released via
    /// `onFinished` once it dismisses. Without this the coordinator
    /// deallocates before the user can ever tap Save (see
    /// `AddItemCoordinator.onFinished`).
    private var editCoordinator: AddItemCoordinator?
    /// Retained while Buy Again's Add modal is on screen, like `editCoordinator`.
    private var buyAgainCoordinator: AddItemCoordinator?
    private var siblingsTask: Task<Void, Never>?
    private let photoPicker = ItemPhotoPicker()
    private var photoUpdater: ItemPhotoUpdater {
        ItemPhotoUpdater(itemRepository: itemRepository, productImageService: productImageService)
    }

    // MARK: Views

    private let iconWell = UIView()

    private let iconImageView: UIImageView = {
        let imageView = UIImageView()
        imageView.contentMode = .center
        imageView.tintColor = AppTheme.Color.primary
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 20
        imageView.layer.cornerCurve = .continuous
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .regular)
        return imageView
    }()

    /// 120pt for a product picture, 64pt for a category icon (the bundled
    /// icons are drawn for up to ~85pt and would blur when stretched).
    private lazy var iconWidthConstraint = iconImageView.widthAnchor.constraint(equalToConstant: 64)

    /// Invisible button over the whole picture card: opens the photo menu.
    private let photoButton: UIButton = {
        let button = UIButton(type: .system)
        button.showsMenuAsPrimaryAction = true
        button.accessibilityLabel = "Item photo"
        button.accessibilityHint = "Shows photo options."
        button.accessibilityIdentifier = "item-photo-button"
        return button
    }()

    /// Small green badge on the picture's corner, so it reads as tappable:
    /// a pencil over the user's own photo, a camera otherwise.
    private let photoBadge: UIImageView = {
        let imageView = UIImageView()
        imageView.contentMode = .center
        imageView.tintColor = .white
        imageView.backgroundColor = AppTheme.Color.primary
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        imageView.layer.cornerRadius = 15
        imageView.layer.borderWidth = 2
        imageView.layer.borderColor = AppTheme.Color.cardBackground.cgColor
        imageView.isUserInteractionEnabled = false
        return imageView
    }()

    private let statusBadge: InsetLabel = {
        let label = InsetLabel()
        label.font = AppTheme.Font.caption(maximumPointSize: 18)
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.layer.cornerRadius = AppTheme.Metrics.chipCornerRadius
        label.layer.masksToBounds = true
        label.textInsets = AppTheme.Metrics.chipTextInsets
        return label
    }()

    private let nameLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.title()
        label.textColor = AppTheme.Color.textPrimary
        label.numberOfLines = 2
        return label
    }()

    private let categoryLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.body()
        label.textColor = AppTheme.Color.textSecondary
        return label
    }()

    private let rowsStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 16
        return stack
    }()

    /// "Other Batches" header plus a card of rows; hidden when this is the
    /// only batch.
    private let otherBatchesSection: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = AppTheme.Spacing.sm
        stack.isHidden = true
        return stack
    }()

    /// "Mark as Opened", right under the photo; hidden once the item is
    /// opened (Undo Opened lives in the `…` menu).
    private lazy var markOpenedButton: UIButton = {
        var configuration = UIButton.Configuration.gray()
        configuration.title = "Mark as Opened"
        configuration.image = UIImage(systemName: "seal")
        configuration.imagePadding = AppTheme.Spacing.sm
        configuration.baseForegroundColor = AppTheme.Color.primary
        configuration.cornerStyle = .large
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = AppTheme.Font.headline()
            return attributes
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            self?.markOpenedTapped()
        })
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.accessibilityIdentifier = "details.markOpened"
        return button
    }()

    /// "Opened it?", pointing up at Mark as Opened.
    private let markOpenedTipView = InlineTipView(tip: MarkAsOpenedTip(), arrowEdge: .top)

    private var moreButton: UIBarButtonItem?

    private lazy var usedButton: PrimaryButton = {
        let button = PrimaryButton(style: .primary)
        button.configuration?.title = "Used"
        button.configuration?.image = UIImage(systemName: "checkmark.circle")
        button.configuration?.imagePadding = 8
        button.accessibilityLabel = "Mark as Used"
        button.accessibilityUserInputLabels = ["Used", "Mark as Used"]
        button.accessibilityIdentifier = "details.used"
        button.addTarget(self, action: #selector(usedTapped), for: .touchUpInside)
        return button
    }()

    /// Secondary to Used: a soft orange-tinted button, so the less happy
    /// outcome doesn't dominate the screen.
    private lazy var thrownAwayButton: UIButton = {
        var configuration = UIButton.Configuration.tinted()
        configuration.title = "Thrown Away"
        configuration.image = UIImage(systemName: "trash.slash")
        configuration.imagePadding = 8
        configuration.baseForegroundColor = AppTheme.Color.expiringSoonText
        configuration.baseBackgroundColor = AppTheme.Color.expiringSoon
        configuration.cornerStyle = .fixed
        configuration.background.cornerRadius = AppTheme.Metrics.buttonCornerRadius
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = AppTheme.Font.headline()
            return outgoing
        }
        let button = UIButton(configuration: configuration)
        button.translatesAutoresizingMaskIntoConstraints = false
        // A minimum, not a fixed height: at accessibility text sizes the
        // title wraps to two lines and a fixed height clips it.
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: AppTheme.Metrics.buttonHeight).isActive = true
        button.accessibilityLabel = "Mark as Thrown Away"
        button.accessibilityUserInputLabels = ["Thrown Away", "Mark as Thrown Away"]
        button.accessibilityIdentifier = "details.thrownAway"
        button.addTarget(self, action: #selector(thrownAwayTapped), for: .touchUpInside)
        return button
    }()

    init(
        item: Item,
        itemRepository: ItemRepository,
        productImageService: ProductImageServiceProtocol,
        consumptionActions: ItemConsumptionActions,
        openingActions: ItemOpeningActions? = nil,
        expiryPolicy: @escaping ExpiryPolicyProvider = { .default }
    ) {
        self.consumptionActions = consumptionActions
        self.openingActions = openingActions
        self.expiryPolicy = expiryPolicy
        self.item = item
        self.itemRepository = itemRepository
        self.productImageService = productImageService
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.Color.background
        navigationItem.largeTitleDisplayMode = .never
        configureNavigationItems()
        layout()
        refreshDisplayedFields()
        Task { await MarkAsOpenedTip.itemViewed.donate() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(itemsDidChange), name: .itemsDidChange, object: nil
        )
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            // CGColor borders don't follow Dark Mode on their own.
            self.photoBadge.layer.borderColor = AppTheme.Color.cardBackground.cgColor
        }
    }

    // MARK: Layout

    private func layout() {
        AppTheme.applyCardStyle(to: iconWell)
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconWell.addSubview(iconImageView)
        NSLayoutConstraint.activate([
            iconImageView.centerXAnchor.constraint(equalTo: iconWell.centerXAnchor),
            iconImageView.centerYAnchor.constraint(equalTo: iconWell.centerYAnchor),
            iconWidthConstraint,
            iconImageView.heightAnchor.constraint(equalTo: iconImageView.widthAnchor),
            iconWell.heightAnchor.constraint(equalToConstant: 200),
        ])

        photoBadge.translatesAutoresizingMaskIntoConstraints = false
        iconWell.addSubview(photoBadge)
        photoButton.translatesAutoresizingMaskIntoConstraints = false
        iconWell.addSubview(photoButton)
        NSLayoutConstraint.activate([
            photoBadge.widthAnchor.constraint(equalToConstant: 30),
            photoBadge.heightAnchor.constraint(equalToConstant: 30),
            photoBadge.centerXAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: -4),
            photoBadge.centerYAnchor.constraint(equalTo: iconImageView.bottomAnchor, constant: -4),
            photoButton.topAnchor.constraint(equalTo: iconWell.topAnchor),
            photoButton.bottomAnchor.constraint(equalTo: iconWell.bottomAnchor),
            photoButton.leadingAnchor.constraint(equalTo: iconWell.leadingAnchor),
            photoButton.trailingAnchor.constraint(equalTo: iconWell.trailingAnchor),
        ])

        statusBadge.translatesAutoresizingMaskIntoConstraints = false
        iconWell.addSubview(statusBadge)
        NSLayoutConstraint.activate([
            statusBadge.topAnchor.constraint(equalTo: iconWell.topAnchor, constant: AppTheme.Spacing.md),
            statusBadge.trailingAnchor.constraint(equalTo: iconWell.trailingAnchor, constant: -AppTheme.Spacing.md),
        ])

        let headerStack = UIStackView(arrangedSubviews: [nameLabel, categoryLabel])
        headerStack.axis = .vertical
        headerStack.spacing = AppTheme.Spacing.xs

        // Used (primary) sits above Thrown Away full-width, so the common,
        // happy outcome reads first.
        let actionsStack = UIStackView(arrangedSubviews: [usedButton, thrownAwayButton])
        actionsStack.axis = .vertical
        actionsStack.spacing = AppTheme.Spacing.md

        let contentStack = UIStackView(arrangedSubviews: [iconWell, markOpenedButton, markOpenedTipView, headerStack, rowsStack, otherBatchesSection, actionsStack])
        contentStack.axis = .vertical
        contentStack.spacing = AppTheme.Spacing.xl
        contentStack.setCustomSpacing(AppTheme.Spacing.md, after: iconWell)
        contentStack.setCustomSpacing(AppTheme.Spacing.xxl, after: rowsStack)
        contentStack.setCustomSpacing(AppTheme.Spacing.xxl, after: otherBatchesSection)
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        let contentView = UIView()
        contentView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(scrollView)
        scrollView.addSubview(contentView)
        contentView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            contentView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            contentView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),

            contentStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            contentStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -32),
            contentStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: AppTheme.Metrics.screenMargin),
            contentStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -AppTheme.Metrics.screenMargin),
        ])
    }

    // MARK: Content

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Settings may have changed the Expiring Soon window while this
        // screen sat in another tab's stack.
        refreshDisplayedFields()
        reloadOtherBatches()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        markOpenedTipView.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        markOpenedTipView.stop()
    }

    /// Undo from the toast can restore this item's quantity while it's on
    /// screen; re-read it so the screen matches what's stored.
    @objc private func itemsDidChange() {
        Task { @MainActor in
            // A sibling may have been used up or restored too.
            reloadOtherBatches()
            guard let stored = try? await itemRepository.item(id: item.id), stored != item else { return }
            item = stored
            refreshDisplayedFields()
        }
    }

    // MARK: Other batches

    /// Re-reads the other batches of this product. A failed read just
    /// hides the section: it's a shortcut, and the Items list shows the
    /// same batches.
    private func reloadOtherBatches() {
        siblingsTask?.cancel()
        siblingsTask = Task { [weak self] in
            guard let self else { return }
            let all: [Item]
            do {
                all = try await itemRepository.fetchAll()
            } catch {
                all = []
            }
            guard !Task.isCancelled else { return }
            showOtherBatches(ItemGrouping.siblings(of: item, in: all))
        }
    }

    private func showOtherBatches(_ siblings: [Item]) {
        otherBatchesSection.arrangedSubviews.forEach { $0.removeFromSuperview() }
        otherBatchesSection.isHidden = siblings.isEmpty
        guard !siblings.isEmpty else { return }

        let header = UILabel()
        header.text = "Other Batches"
        header.font = AppTheme.Font.headline()
        header.textColor = AppTheme.Color.textPrimary
        header.adjustsFontForContentSizeCategory = true
        header.accessibilityTraits = .header
        otherBatchesSection.addArrangedSubview(header)

        let card = UIStackView()
        card.axis = .vertical
        AppTheme.applyCardStyle(to: card)
        let policy = expiryPolicy()
        for (index, sibling) in siblings.enumerated() {
            if index > 0 {
                let separator = UIView()
                separator.backgroundColor = AppTheme.Color.separator
                separator.heightAnchor.constraint(equalToConstant: 1 / max(1, traitCollection.displayScale)).isActive = true
                card.addArrangedSubview(Self.inset(separator, leading: AppTheme.Spacing.lg))
            }
            let row = BatchRow(item: sibling, policy: policy, dateText: Self.dateFormatter.string(from: sibling.effectiveExpiryDate))
            row.addAction(UIAction { [weak self] _ in self?.showBatch(sibling) }, for: .touchUpInside)
            card.addArrangedSubview(row)
        }
        otherBatchesSection.addArrangedSubview(card)
    }

    private static func inset(_ view: UIView, leading: CGFloat) -> UIView {
        let container = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: leading),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        return container
    }

    /// Swaps this screen for `batch`'s Details rather than stacking one
    /// batch on another, so Back still returns to where the user came from.
    private func showBatch(_ batch: Item) {
        let details = ItemDetailsViewController(
            item: batch, itemRepository: itemRepository,
            productImageService: productImageService, consumptionActions: consumptionActions,
            openingActions: openingActions, expiryPolicy: expiryPolicy
        )
        guard let navigationController else { return }
        var stack = navigationController.viewControllers
        guard stack.last === self else { return }
        stack[stack.count - 1] = details
        navigationController.setViewControllers(stack, animated: true)
    }

    private func refreshDisplayedFields() {
        title = item.name
        nameLabel.text = item.name
        categoryLabel.text = item.category

        // Prefer the item's product picture; fall back to the
        // generic per-category icon when there isn't one — the same
        // precedence ItemRowView uses, so a row and its own detail screen
        // never disagree on what to show.
        if let imageData = item.imageData, let photo = UIImage(data: imageData) {
            // Real photo fills the rounded icon chip edge-to-edge.
            iconImageView.image = photo
            iconImageView.contentMode = .scaleAspectFill
            iconImageView.backgroundColor = .clear
            iconImageView.layer.cornerRadius = AppTheme.Metrics.cardCornerRadius
            iconWidthConstraint.constant = 120
        } else {
            // No photo — the colourful per-category icon (see `CategoryIcon`),
            // drawn unclipped at its natural shape.
            iconImageView.image = CategoryIcon.image(for: item.category)
            iconImageView.contentMode = .scaleAspectFit
            iconImageView.backgroundColor = .clear
            iconImageView.layer.cornerRadius = 0
            iconWidthConstraint.constant = 64
        }
        photoBadge.image = UIImage(systemName: item.hasUserPhoto ? "pencil" : "camera.fill")
        photoButton.accessibilityValue = item.hasUserPhoto
            ? "Your photo" : (item.imageData != nil ? "Automatic picture" : "No photo")
        photoButton.menu = makePhotoMenu()
        markOpenedButton.isHidden = openingActions == nil || item.isOpened
        moreButton?.menu = makeMoreMenu()

        let status = item.status(policy: expiryPolicy())
        // Too late to matter on an expired item.
        markOpenedTipView.isUseful = !markOpenedButton.isHidden && status != .expired
        // An opened item says so, with its days left; the colour still
        // follows the status.
        let badgeText = OpenedItemText.badge(for: item) ?? status.label
        statusBadge.text = badgeText
        statusBadge.accessibilityLabel = badgeText
        statusBadge.backgroundColor = status.softColor
        statusBadge.textColor = status.textColor

        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rowsStack.addArrangedSubview(DetailRow(
            icon: "shippingbox", title: "Quantity",
            value: ItemRowText.quantity(item.quantity, unit: item.unit)
        ))
        if let purchaseDate = item.purchaseDate {
            rowsStack.addArrangedSubview(DetailRow(
                icon: "calendar", title: "Purchase Date",
                value: ItemDetailsViewController.dateFormatter.string(from: purchaseDate)
            ))
        }
        let expiryText = ExpiryStatusCalculator.displayText(for: item.effectiveExpiryDate)
        if let useBy = OpenedItemText.useBy(for: item) {
            // Opened: the date that matters first, the printed one under it.
            rowsStack.addArrangedSubview(DetailRow(
                icon: "hourglass", title: "Use By",
                value: "\(ItemDetailsViewController.dateFormatter.string(from: useBy.date)) \(useBy.source)",
                detail: expiryText, detailColor: status.textColor
            ))
            rowsStack.addArrangedSubview(DetailRow(
                icon: "printer", title: "Printed Date",
                value: ItemDetailsViewController.dateFormatter.string(from: item.expiryDate)
            ))
        } else {
            rowsStack.addArrangedSubview(DetailRow(
                icon: "calendar.badge.clock", title: "Expiry Date",
                value: ItemDetailsViewController.dateFormatter.string(from: item.expiryDate),
                detail: expiryText, detailColor: status.textColor
            ))
        }
        rowsStack.addArrangedSubview(DetailRow(icon: "tag", title: "Category", value: item.category))
        if let note = item.note, !note.isEmpty {
            rowsStack.addArrangedSubview(DetailRow(icon: "note.text", title: "Notes", value: note))
        }
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        return formatter
    }()

    // MARK: Photo

    private func makePhotoMenu() -> UIMenu {
        var choose: [UIMenuElement] = []
        if ItemPhotoPicker.isCameraAvailable {
            choose.append(UIAction(title: "Take Photo", image: UIImage(systemName: "camera")) { [weak self] _ in
                self?.pickPhoto(from: .camera)
            })
        }
        choose.append(UIAction(title: "Choose from Library", image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in
            self?.pickPhoto(from: .library)
        })
        guard item.hasUserPhoto else { return UIMenu(children: choose) }
        let remove = UIAction(title: "Remove Photo", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
            self?.confirmRemovePhoto()
        }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: choose),
            UIMenu(options: .displayInline, children: [remove]),
        ])
    }

    private func pickPhoto(from source: ItemPhotoSource) {
        photoPicker.present(source, from: self) { [weak self] data in
            guard let self else { return }
            Task { await self.savePhotoChange { try await $0.setUserPhoto(data, on: $1) } }
        }
    }

    private func confirmRemovePhoto() {
        let alert = UIAlertController(
            title: "Remove your photo?", message: "The automatic picture will be shown instead.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Remove", style: .destructive) { [weak self] _ in
            guard let self else { return }
            Task { await self.savePhotoChange { try await $0.removeUserPhoto(from: $1) } }
        })
        present(alert, animated: true)
    }

    /// Runs one photo change, then shows the saved item — or an alert if
    /// the save failed (the screen keeps showing what's actually stored).
    private func savePhotoChange(_ change: (ItemPhotoUpdater, Item) async throws -> Item) async {
        photoButton.isEnabled = false
        defer { photoButton.isEnabled = true }
        do {
            item = try await change(photoUpdater, item)
            refreshDisplayedFields()
        } catch {
            feedbackGenerator.notificationOccurred(.error)
            let alert = UIAlertController(
                title: "Couldn't Save Photo", message: error.localizedDescription, preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }

    // MARK: Actions

    private func configureNavigationItems() {
        let edit = UIBarButtonItem(title: "Edit", style: .plain, target: self, action: #selector(editTapped))
        edit.accessibilityIdentifier = "details.edit"
        let more = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: makeMoreMenu())
        more.accessibilityLabel = "More"
        more.accessibilityIdentifier = "details.more"
        moreButton = more
        // Rightmost first: the menu at the edge, Edit beside it.
        navigationItem.rightBarButtonItems = [more, edit]
    }

    /// Rebuilt whenever the item changes: it offers Mark as Opened or
    /// Undo Opened depending on the item's state.
    private func makeMoreMenu() -> UIMenu {
        let delete = UIAction(title: "Delete Item", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
            self?.deleteTapped()
        }
        let buyAgain = UIAction(title: "Buy Again", image: UIImage(systemName: "cart.badge.plus")) { [weak self] _ in
            self?.buyAgainTapped()
        }
        var shopping: [UIMenuElement] = []
        if consumptionActions.canAddToShoppingList {
            shopping.append(UIAction(title: "Add to Shopping List", image: UIImage(systemName: "text.badge.plus")) { [weak self] _ in
                guard let self else { return }
                Task { await self.consumptionActions.addToShoppingList(self.item) }
            })
        }
        var opening: [UIMenuElement] = []
        if openingActions != nil {
            if item.isOpened {
                opening.append(UIAction(title: "Undo Opened", image: UIImage(systemName: "arrow.uturn.backward")) { [weak self] _ in
                    self?.undoOpenedTapped()
                })
            } else {
                opening.append(UIAction(title: "Mark as Opened", image: UIImage(systemName: "seal")) { [weak self] _ in
                    self?.markOpenedTapped()
                })
            }
        }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: opening + [buyAgain] + shopping),
            UIMenu(options: .displayInline, children: [delete]),
        ])
    }

    // MARK: Opened

    /// A multi-pack ("6 pcs") first asks whether one unit or the whole
    /// pack was opened; one unit becomes its own batch.
    private func markOpenedTapped() {
        guard item.canSplitOnOpening else {
            presentMarkOpenedSheet(splitOne: false)
            return
        }
        let count = item.formattedQuantity
        let alert = UIAlertController(
            title: "Open 1 of \(count)?",
            message: "The opened one gets its own date. The others keep the printed date.",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: "Open 1", style: .default) { [weak self] _ in
            self?.presentMarkOpenedSheet(splitOne: true)
        })
        alert.addAction(UIAlertAction(title: "Open All \(count)", style: .default) { [weak self] _ in
            self?.presentMarkOpenedSheet(splitOne: false)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.popoverPresentationController?.sourceView = markOpenedButton
        present(alert, animated: true)
    }

    private func presentMarkOpenedSheet(splitOne: Bool) {
        guard let openingActions else { return }
        let viewModel = MarkOpenedViewModel(item: item, suggestedDays: openingActions.suggestedDays(for: item))
        let sheet = MarkOpenedViewController(viewModel: viewModel) { [weak self] choice in
            Task { await self?.performOpen(days: choice.days, on: choice.openedDate, splitOne: splitOne) }
        }
        present(sheet.embeddedInSheet(), animated: true)
    }

    @MainActor
    private func performOpen(days: Int, on date: Date, splitOne: Bool) async {
        guard let openingActions else { return }
        setActionsEnabled(false)
        defer { setActionsEnabled(true) }
        do {
            let receipt = try await openingActions.open(item, days: days, on: date, splitOne: splitOne)
            MarkAsOpenedTip().invalidate(reason: .actionPerformed)
            feedbackGenerator.notificationOccurred(.success)
            // A split leaves this screen on the sealed rest; show the opened
            // unit instead, since that's the one the user is holding.
            if receipt.split != nil, let opened = try? await openingActions.item(id: receipt.openedItemID) {
                showBatch(opened)
            } else {
                await reloadItem()
            }
        } catch {
            showOpeningError(title: "Couldn't Mark as Opened", error: error)
        }
    }

    private func undoOpenedTapped() {
        guard let openingActions else { return }
        Task { @MainActor in
            setActionsEnabled(false)
            defer { setActionsEnabled(true) }
            do {
                item = try await openingActions.clearOpened(item)
                refreshDisplayedFields()
            } catch {
                showOpeningError(title: "Couldn't Undo Opened", error: error)
            }
        }
    }

    /// Re-reads the item after a save so the screen shows what's stored.
    /// A failed read leaves the old values until the next visit; the save
    /// itself succeeded and its toast says so.
    @MainActor
    private func reloadItem() async {
        guard let stored = try? await itemRepository.item(id: item.id) else { return }
        item = stored
        refreshDisplayedFields()
    }

    private func showOpeningError(title: String, error: Error) {
        feedbackGenerator.notificationOccurred(.error)
        let alert = UIAlertController(title: title, message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    @objc private func usedTapped() {
        consume(.used)
    }

    @objc private func thrownAwayTapped() {
        consume(.discarded)
    }

    /// A single counted thing is used whole straight away; anything else
    /// asks how much first.
    private func consume(_ kind: ItemEvent.Kind) {
        guard ConsumptionAmountViewModel.needsAmount(for: item) else {
            Task { await performConsume(kind: kind, amount: nil) }
            return
        }
        let sheet = ConsumptionAmountViewController(
            viewModel: ConsumptionAmountViewModel(item: item, kind: kind)
        ) { [weak self] amount in
            Task { await self?.performConsume(kind: kind, amount: amount) }
        }
        present(sheet.embeddedInSheet(), animated: true)
    }

    @MainActor
    private func performConsume(kind: ItemEvent.Kind, amount: Double?) async {
        setActionsEnabled(false)
        defer { setActionsEnabled(true) }
        do {
            let receipt = try await consumptionActions.consume(item, amount: amount, kind: kind)
            feedbackGenerator.notificationOccurred(.success)
            if receipt.entries.first?.removedItem ?? true {
                navigationController?.popViewController(animated: true)
            } else if let reduced = try? await itemRepository.item(id: item.id) {
                // Part of it is left: stay and show the new quantity. A failed
                // re-read only leaves the old quantity on screen until the next
                // visit; the action itself succeeded and its toast says so.
                item = reduced
                refreshDisplayedFields()
            }
        } catch {
            feedbackGenerator.notificationOccurred(.error)
            let alert = UIAlertController(
                title: kind == .used ? "Couldn't Mark as Used" : "Couldn't Mark as Thrown Away",
                message: error.localizedDescription, preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }

    private func setActionsEnabled(_ enabled: Bool) {
        usedButton.isEnabled = enabled
        thrownAwayButton.isEnabled = enabled
        markOpenedButton.isEnabled = enabled
        navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = enabled }
    }

    @objc private func editTapped() {
        let coordinator = AddItemCoordinator(
            presentingViewController: self, itemRepository: itemRepository,
            productImageService: productImageService,
            existingItem: item
        ) { [weak self] updatedItem in
            self?.item = updatedItem
            self?.refreshDisplayedFields()
            // A rename can move this batch into or out of a group.
            self?.reloadOtherBatches()
        }
        coordinator.onFinished = { [weak self] in self?.editCoordinator = nil }
        editCoordinator = coordinator
        coordinator.start()
    }

    /// Opens Add with this product's name, category, unit, amount and own
    /// photo; the user picks the new expiry date. The new batch then shows
    /// up under Other Batches.
    private func buyAgainTapped() {
        let coordinator = AddItemCoordinator(
            presentingViewController: self, itemRepository: itemRepository,
            productImageService: productImageService,
            prefill: ItemPrefill(buyingAgain: item)
        ) { [weak self] _ in
            self?.reloadOtherBatches()
        }
        coordinator.onFinished = { [weak self] in self?.buyAgainCoordinator = nil }
        buyAgainCoordinator = coordinator
        coordinator.start()
    }

    private func deleteTapped() {
        let alert = UIAlertController(
            title: "Delete \(item.name)?", message: "This can't be undone.", preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            Task { await self?.performDelete() }
        })
        present(alert, animated: true)
    }

    @MainActor
    private func performDelete() async {
        do {
            try await itemRepository.delete(id: item.id)
            feedbackGenerator.notificationOccurred(.success)
            navigationController?.popViewController(animated: true)
        } catch {
            feedbackGenerator.notificationOccurred(.error)
            let alert = UIAlertController(
                title: "Couldn't Delete", message: error.localizedDescription, preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }
}

/// One tappable row in Other Batches: expiry date, quantity, status badge
/// and a chevron, like a Settings row that pushes.
private final class BatchRow: UIControl {

    init(item: Item, policy: ExpiryPolicy, dateText: String) {
        super.init(frame: .zero)
        let status = item.status(policy: policy)

        let dateLabel = UILabel()
        dateLabel.text = dateText
        dateLabel.font = AppTheme.Font.body()
        dateLabel.textColor = AppTheme.Color.textPrimary
        dateLabel.adjustsFontForContentSizeCategory = true
        dateLabel.numberOfLines = 0

        let quantity = ItemRowText.quantity(item.quantity, unit: item.unit)
        let quantityLabel = UILabel()
        quantityLabel.text = quantity
        quantityLabel.font = AppTheme.Font.caption()
        quantityLabel.textColor = AppTheme.Color.textSecondary
        quantityLabel.adjustsFontForContentSizeCategory = true

        let badge = InsetLabel()
        badge.text = status.label
        badge.font = AppTheme.Font.caption(maximumPointSize: 18)
        badge.adjustsFontForContentSizeCategory = true
        badge.textInsets = AppTheme.Metrics.chipTextInsets
        badge.layer.cornerRadius = AppTheme.Metrics.chipCornerRadius
        badge.layer.masksToBounds = true
        badge.backgroundColor = status.softColor
        badge.textColor = status.textColor
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = AppTheme.Color.textSecondary
        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
        chevron.setContentHuggingPriority(.required, for: .horizontal)

        let text = UIStackView(arrangedSubviews: [dateLabel, quantityLabel])
        text.axis = .vertical
        text.spacing = 2
        let row = UIStackView(arrangedSubviews: [text, badge, chevron])
        row.alignment = .center
        row.spacing = AppTheme.Spacing.md
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: AppTheme.Spacing.md),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -AppTheme.Spacing.md),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: AppTheme.Spacing.lg),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -AppTheme.Spacing.lg),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Expires \(dateText), \(quantity), \(status.label)"
        accessibilityHint = "Shows this batch"
        accessibilityIdentifier = "details.batch.\(item.id.uuidString)"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isHighlighted: Bool {
        // Dims rather than fills: a fill would square off the card's
        // rounded corners on the first and last rows.
        didSet { alpha = isHighlighted ? 0.5 : 1 }
    }
}

/// One labeled field row (icon, title, value, optional colored detail) —
/// the mockup's repeated "Quantity / Purchase Date / Expiry Date / ..."
/// layout, factored into one type so ItemDetailsViewController's body
/// stays declarative rather than hand-laying-out five near-identical rows.
///
/// The detail ("Expires in 2 days") sits on the trailing edge at normal
/// text sizes. At accessibility sizes there's no room beside the title, so
/// it moves under the value instead of truncating both.
private final class DetailRow: UIView {
    private let textStack = UIStackView()
    private let rowStack = UIStackView()
    private let detailLabel: UILabel?

    init(icon: String, title: String, value: String, detail: String? = nil, detailColor: UIColor? = nil) {
        if let detail {
            let label = UILabel()
            label.text = detail
            label.font = AppTheme.Font.caption()
            label.textColor = detailColor ?? AppTheme.Color.textSecondary
            label.numberOfLines = 0
            detailLabel = label
        } else {
            detailLabel = nil
        }
        super.init(frame: .zero)

        let iconView = UIImageView(image: UIImage(systemName: icon))
        iconView.tintColor = AppTheme.Color.textSecondary
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),
        ])

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = AppTheme.Font.caption()
        titleLabel.textColor = AppTheme.Color.textSecondary
        titleLabel.numberOfLines = 0

        let valueLabel = UILabel()
        valueLabel.text = value
        valueLabel.font = AppTheme.Font.body()
        valueLabel.textColor = AppTheme.Color.textPrimary
        valueLabel.numberOfLines = 0

        textStack.addArrangedSubview(titleLabel)
        textStack.addArrangedSubview(valueLabel)
        textStack.axis = .vertical
        textStack.spacing = 2

        rowStack.addArrangedSubview(iconView)
        rowStack.addArrangedSubview(textStack)
        rowStack.axis = .horizontal
        rowStack.alignment = .top
        rowStack.spacing = 12
        rowStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rowStack)

        NSLayoutConstraint.activate([
            rowStack.topAnchor.constraint(equalTo: topAnchor),
            rowStack.bottomAnchor.constraint(equalTo: bottomAnchor),
            rowStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            rowStack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        // VoiceOver reads the row as one field ("Expiry Date, 20 Dec, 2026,
        // Expires in 2 days") rather than one swipe per caption and value.
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        accessibilityLabel = title
        accessibilityValue = [value, detail].compactMap { $0 }.joined(separator: ", ")

        placeDetailLabel()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.placeDetailLabel()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func placeDetailLabel() {
        guard let detailLabel else { return }
        detailLabel.removeFromSuperview()
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            detailLabel.textAlignment = .natural
            detailLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
            textStack.addArrangedSubview(detailLabel)
        } else {
            detailLabel.textAlignment = .right
            detailLabel.setContentHuggingPriority(.required, for: .horizontal)
            detailLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            rowStack.addArrangedSubview(detailLabel)
        }
    }
}
