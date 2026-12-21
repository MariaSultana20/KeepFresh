import UIKit

/// Shopping tab: a quick-add field, then To Buy and In Cart sections.
/// Tap a row's circle to move it to the cart, tap the row to edit it, swipe
/// to delete. Checked items can be added to KeepFresh in one go.
final class ShoppingListViewController: UIViewController {

    /// Edit a line (name, amount): the coordinator presents the sheet.
    var onEditItem: ((ShoppingListItem) -> Void)?
    /// Add the checked lines to KeepFresh, one Add Item form each.
    var onAddCheckedToKeepFresh: (([ShoppingListItem]) -> Void)?

    let viewModel: ShoppingListViewModel

    private enum Section: Hashable {
        case quickAdd
        case list(ShoppingListViewModel.SectionID)
    }

    private enum Row: Hashable {
        case quickAdd
        case line(UUID)
        case addToKeepFresh
    }

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Row>!
    private let feedbackGenerator = UISelectionFeedbackGenerator()
    private weak var quickAddField: UITextField?
    private var observer: NSObjectProtocol?

    private lazy var emptyStateView = EmptyStateView(
        symbolName: "cart", title: viewModel.emptyStateTitle, message: viewModel.emptyStateMessage
    )
    private lazy var emptyBackground = emptyStateView.makeCenteredContainer()

    private lazy var shareButton: UIBarButtonItem = {
        let button = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.up"), style: .plain,
            target: self, action: #selector(shareTapped)
        )
        button.accessibilityLabel = "Share List"
        return button
    }()

    private lazy var moreButton: UIBarButtonItem = {
        let button = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: makeMoreMenu())
        button.accessibilityLabel = "More"
        return button
    }()

    init(viewModel: ShoppingListViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = viewModel.title
        navigationController?.navigationBar.prefersLargeTitles = true
        navigationItem.largeTitleDisplayMode = .always
        navigationItem.rightBarButtonItems = [moreButton, shareButton]
        view.backgroundColor = AppTheme.Color.groupedBackground
        configureCollectionView()
        configureDataSource()
        render(animated: false)
        // Lines added from elsewhere (a toast, Item Details) show up here
        // even while this tab is already on screen.
        observer = NotificationCenter.default.addObserver(
            forName: .shoppingListDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadIfVisible() }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Task { await load() }
    }

    // MARK: Layout

    private func configureCollectionView() {
        var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        config.backgroundColor = .clear
        config.headerMode = .supplementary
        config.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard case .line(let id) = self?.dataSource.itemIdentifier(for: indexPath) else { return nil }
            let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, completion in
                self?.perform(completion: completion) { try await $0.viewModel.delete(id: id) }
            }
            delete.image = UIImage(systemName: "trash")
            return UISwipeActionsConfiguration(actions: [delete])
        }
        collectionView = UICollectionView(
            frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config)
        )
        collectionView.backgroundColor = .clear
        collectionView.keyboardDismissMode = .interactive
        collectionView.delegate = self
        collectionView.accessibilityIdentifier = "shopping.list"
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    private func configureDataSource() {
        let quickAddRegistration = UICollectionView.CellRegistration<QuickAddCell, Row> { [weak self] cell, _, _ in
            cell.textField.delegate = self
            self?.quickAddField = cell.textField
        }
        let lineRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, UUID> { [weak self] cell, _, id in
            guard let self, let item = viewModel.item(id: id) else { return }
            configure(cell, for: item)
        }
        let actionRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { cell, _, _ in
            var content = UIListContentConfiguration.cell()
            content.text = "Add Checked Items to KeepFresh"
            content.textProperties.color = AppTheme.Color.primary
            content.textProperties.font = AppTheme.Font.headline()
            content.image = UIImage(systemName: "plus.circle.fill")
            content.imageProperties.tintColor = AppTheme.Color.primary
            cell.contentConfiguration = content
            cell.accessibilityTraits = .button
            cell.accessibilityIdentifier = "shopping.addToKeepFresh"
        }
        let headerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            var content = UIListContentConfiguration.groupedHeader()
            if case .list(let id) = self?.dataSource.sectionIdentifier(for: indexPath.section) {
                content.text = self?.viewModel.sections.first { $0.id == id }?.title
            }
            header.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, row in
            switch row {
            case .quickAdd:
                return collectionView.dequeueConfiguredReusableCell(using: quickAddRegistration, for: indexPath, item: row)
            case .line(let id):
                return collectionView.dequeueConfiguredReusableCell(using: lineRegistration, for: indexPath, item: id)
            case .addToKeepFresh:
                return collectionView.dequeueConfiguredReusableCell(using: actionRegistration, for: indexPath, item: row)
            }
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }
    }

    private func configure(_ cell: UICollectionViewListCell, for item: ShoppingListItem) {
        var content = UIListContentConfiguration.subtitleCell()
        if item.isChecked {
            content.attributedText = NSAttributedString(string: item.name, attributes: [
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .foregroundColor: AppTheme.Color.textSecondary,
                .font: AppTheme.Font.body(),
            ])
        } else {
            content.text = item.name
            content.textProperties.font = AppTheme.Font.body()
            content.textProperties.color = AppTheme.Color.textPrimary
        }
        content.secondaryText = item.amountText
        content.secondaryTextProperties.font = AppTheme.Font.caption()
        content.secondaryTextProperties.color = AppTheme.Color.textSecondary
        cell.contentConfiguration = content

        let checkButton = UIButton(type: .system)
        let symbol = item.isChecked ? "checkmark.circle.fill" : "circle"
        checkButton.setImage(
            UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(textStyle: .title2)), for: .normal
        )
        checkButton.tintColor = item.isChecked ? AppTheme.Color.primary : AppTheme.Color.textSecondary
        checkButton.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        checkButton.isAccessibilityElement = false
        checkButton.addAction(UIAction { [weak self] _ in self?.toggle(item.id) }, for: .primaryActionTriggered)
        cell.accessories = [
            .customView(configuration: .init(
                customView: checkButton, placement: .leading(), reservedLayoutWidth: .custom(44)
            )),
        ]

        // VoiceOver: one element per line; activating edits, actions check
        // or delete.
        cell.accessibilityLabel = viewModel.accessibilityLabel(for: item)
        cell.accessibilityHint = "Opens the item to edit."
        cell.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: item.isChecked ? "Move Back to To Buy" : "Put in Cart") { [weak self] _ in
                self?.toggle(item.id)
                return true
            },
            UIAccessibilityCustomAction(name: "Delete") { [weak self] _ in
                self?.perform { try await $0.viewModel.delete(id: item.id) }
                return true
            },
        ]
    }

    // MARK: Data

    @MainActor
    private func load() async {
        do {
            try await viewModel.load()
            render(animated: false)
        } catch {
            presentError(title: "Couldn't Load List", error)
        }
    }

    private func reloadIfVisible() {
        guard viewIfLoaded?.window != nil else { return }
        Task { await load() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The empty-state card is the collection's background, centred on the
        // whole screen; keep it below the Add field so at large text sizes
        // the field doesn't cover it.
        guard collectionView.backgroundView === emptyBackground,
              let field = collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))
        else { return }
        let fieldBottom = collectionView.convert(field.frame, to: emptyBackground).maxY
        emptyStateView.setTopClearance(fieldBottom + AppTheme.Spacing.md)
    }

    private func render(animated: Bool) {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections([.quickAdd])
        snapshot.appendItems([.quickAdd])
        for section in viewModel.sections {
            snapshot.appendSections([.list(section.id)])
            var rows = section.items.map { Row.line($0.id) }
            if section.id == .inCart, onAddCheckedToKeepFresh != nil { rows.insert(.addToKeepFresh, at: 0) }
            snapshot.appendItems(rows, toSection: .list(section.id))
        }
        // Rows keep their ids while their content changes (checked, renamed).
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { if case .line = $0 { true } else { false } })
        collectionView.backgroundView = viewModel.isEmpty ? emptyBackground : nil
        dataSource.apply(snapshot, animatingDifferences: animated)
        shareButton.isEnabled = !viewModel.isEmpty
        moreButton.isEnabled = !viewModel.isEmpty
        moreButton.menu = makeMoreMenu()
    }

    private func toggle(_ id: UUID) {
        feedbackGenerator.selectionChanged()
        perform { try await $0.viewModel.toggle(id: id) }
    }

    /// Runs a change, re-renders, and shows an alert if it fails.
    private func perform(
        completion: ((Bool) -> Void)? = nil,
        _ change: @escaping @MainActor (ShoppingListViewController) async throws -> Void
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await change(self)
                completion?(true)
                render(animated: true)
            } catch {
                completion?(false)
                presentError(title: "Couldn't Update List", error)
            }
        }
    }

    // MARK: Nav bar

    private func makeMoreMenu() -> UIMenu {
        let clear = UIAction(
            title: "Clear Checked", image: UIImage(systemName: "checkmark.circle"),
            attributes: viewModel.hasChecked ? [] : .disabled
        ) { [weak self] _ in
            self?.perform { try await $0.viewModel.clearChecked() }
        }
        let deleteAll = UIAction(
            title: "Delete All", image: UIImage(systemName: "trash"), attributes: .destructive
        ) { [weak self] _ in
            self?.confirmDeleteAll()
        }
        return UIMenu(children: [clear, UIMenu(options: .displayInline, children: [deleteAll])])
    }

    private func confirmDeleteAll() {
        let alert = UIAlertController(
            title: "Delete the Whole List?", message: "This removes every item on your shopping list.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Delete All", style: .destructive) { [weak self] _ in
            self?.perform { try await $0.viewModel.deleteAll() }
        })
        present(alert, animated: true)
    }

    @objc private func shareTapped() {
        guard let text = viewModel.shareText else { return }
        let activity = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        activity.popoverPresentationController?.barButtonItem = shareButton
        present(activity, animated: true)
    }

    private func presentError(title: String, _ error: Error) {
        let alert = UIAlertController(title: title, message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    private func showToastlessMessage(_ message: String) {
        UIAccessibility.post(notification: .announcement, argument: message)
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak alert] in alert?.dismiss(animated: true) }
    }
}

// MARK: - Selection

extension ShoppingListViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: indexPath) != .quickAdd
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .line(let id):
            guard let item = viewModel.item(id: id) else { return }
            onEditItem?(item)
        case .addToKeepFresh:
            onAddCheckedToKeepFresh?(viewModel.inCart)
        case .quickAdd, nil:
            break
        }
    }
}

// MARK: - Quick add

extension ShoppingListViewController: UITextFieldDelegate {
    /// Return adds and keeps the keyboard up for the next item; an empty
    /// Return dismisses it.
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        let text = textField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else {
            textField.resignFirstResponder()
            return false
        }
        textField.text = nil
        perform { controller in
            if let message = try await controller.viewModel.add(text: text) {
                controller.showToastlessMessage(message)
            }
        }
        return false
    }
}

/// The "Add an item" field at the top of the list.
private final class QuickAddCell: UICollectionViewListCell {

    let textField = UITextField()

    override init(frame: CGRect) {
        super.init(frame: frame)
        let icon = UIImageView(image: UIImage(systemName: "plus"))
        icon.tintColor = AppTheme.Color.primary
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.isAccessibilityElement = false

        textField.placeholder = "Add an item"
        textField.font = AppTheme.Font.body()
        textField.adjustsFontForContentSizeCategory = true
        textField.returnKeyType = .done
        textField.autocapitalizationType = .sentences
        textField.clearButtonMode = .whileEditing
        textField.accessibilityLabel = "Add an item"
        textField.accessibilityIdentifier = "shopping.quickAdd"

        let stack = UIStackView(arrangedSubviews: [icon, textField])
        stack.spacing = AppTheme.Spacing.md
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: contentView.layoutMarginsGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: contentView.layoutMarginsGuide.bottomAnchor),
            stack.heightAnchor.constraint(greaterThanOrEqualToConstant: 32),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
