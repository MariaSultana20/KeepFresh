import UIKit

/// Items tab, wired to real data: every item from `ItemRepository` in a
/// `UICollectionView` list (already sorted by expiry date ascending), or an
/// empty state when there are none. Refreshes on `viewWillAppear`, which is
/// what picks up an item saved from the Add Item modal, or an edit/delete
/// made from Item Details after popping back.
///
/// A diffable data source drives the list so inserts/removals animate. A
/// leading swipe marks a row Used (on a group header: uses the oldest
/// batch); a trailing swipe offers Thrown Away and
/// Delete (VoiceOver gets the same as custom actions). Long press stays
/// reserved for selection mode, so there's no context menu here. Search and a status filter sit above the list,
/// and a nav-bar filter menu adds category + sort order on top; its icon
/// fills in when a category/sort filter is active. Each row pushes through to
/// Item Details. Two or more visible batches with the same name collapse
/// under one group header (see `ItemGrouping`); tapping it shows them.
final class ItemsViewController: UIViewController {

    private enum Section { case main }

    /// One row of the list: a product's group header (several batches with
    /// the same `ItemNameKey`), or one item. A group's batches follow its
    /// header only while it's expanded, so the snapshot stays flat: carried
    /// rows can be reconfigured and selection works by index path as before.
    private enum Row: Hashable {
        case group(nameKey: String)
        case item(Item.ID)
    }

    private enum StatusFilter: Int, CaseIterable {
        case all, expired, expiringSoon, good

        var title: String {
            switch self {
            case .all: return "All"
            case .expired: return "Expired"
            case .expiringSoon: return "Expiring Soon"
            case .good: return "Good"
            }
        }

        init(status: ExpiryStatus) {
            switch status {
            case .expired: self = .expired
            case .expiringSoon: self = .expiringSoon
            case .good: self = .good
            }
        }

        /// The status this filter narrows to; nil for "All".
        var status: ExpiryStatus? {
            switch self {
            case .all: return nil
            case .expired: return .expired
            case .expiringSoon: return .expiringSoon
            case .good: return .good
            }
        }
    }

    /// Sort order offered by the nav-bar filter menu — "Expiry Date
    /// (Soonest)" matches `ItemRepository.fetchAll()`'s own ordering, so
    /// it's the default rather than a separate re-sort of already-sorted
    /// data.
    private enum SortOrder: CaseIterable {
        case expirySoonest, expiryLatest, nameAscending

        var grouping: ItemGrouping.Sort {
            switch self {
            case .expirySoonest: return .expirySoonest
            case .expiryLatest: return .expiryLatest
            case .nameAscending: return .nameAscending
            }
        }

        var title: String {
            switch self {
            case .expirySoonest: return "Expiry Date (Soonest)"
            case .expiryLatest: return "Expiry Date (Latest)"
            case .nameAscending: return "Name (A–Z)"
            }
        }
    }

    var onAddItemTapped: (() -> Void)?
    var onItemSelected: ((Item) -> Void)?

    private let itemRepository: ItemRepository
    private let expiryPolicy: ExpiryPolicyProvider
    /// Read once per render so every row and the status filter agree.
    private var currentPolicy = ExpiryPolicy.default
    private let feedbackGenerator = UINotificationFeedbackGenerator()
    /// Short confirmation tap when long-press flips the list into selection
    /// mode — the one meaningful moment that warrants haptic feedback here.
    private let impactFeedback = UIImpactFeedbackGenerator(style: .medium)

    /// Every item from the repository, unfiltered — the displayed list is
    /// derived from this plus the search text, `selectedStatusFilter`, and
    /// the category/sort selections, all applied client-side. The dataset is
    /// small and entirely local, so there's no need to push filtering into
    /// the repository layer or debounce the search field.
    private var allItems: [Item] = []
    /// Lookup for the cell provider, keyed by the diffable identifier
    /// (`Item.ID`). Holds the currently *visible* items.
    private var itemsByID: [Item.ID: Item] = [:]
    /// Visible groups by name key, for the group header cells.
    private var groupsByKey: [String: ItemsGroup] = [:]
    /// Groups the user opened, by name key. Kept across refreshes so a
    /// group stays open after returning from Item Details; groups start
    /// collapsed.
    private var expandedGroupKeys: Set<String> = []
    /// The search text, and the groups already opened for it: each group a
    /// search turns up opens once, so a refresh doesn't reopen one the user
    /// closed mid-search, but one a filter change brings into view does.
    private var autoExpandedQuery = ""
    private var autoExpandedKeys: Set<String> = []
    private var selectedStatusFilter: StatusFilter = .all
    /// A day / next-7-days filter opened from Home, shown as a removable
    /// chip under the status segments. Combines with the other filters.
    private var dateFilter: ItemsFilter?
    /// nil means "All Categories" — options are derived from whatever
    /// categories are actually present in `allItems`, not a hardcoded preset.
    private var selectedCategory: String?
    private var selectedSortOrder: SortOrder = .expirySoonest
    /// Guards the first-load spinner so it shows once, not on every return.
    private var hasLoadedOnce = false

    private lazy var searchController: UISearchController = {
        let controller = UISearchController(searchResultsController: nil)
        controller.searchResultsUpdater = self
        controller.obscuresBackgroundDuringPresentation = false
        controller.searchBar.placeholder = "Search by name or category"
        return controller
    }()

    /// Segments sized to their titles; swaps to a "Status: …" menu button
    /// once the titles no longer fit (large text, narrow phones).
    private lazy var statusFilterControl: AdaptiveSegmentedControl = {
        let control = AdaptiveSegmentedControl(titles: StatusFilter.allCases.map(\.title), menuLabel: "Status")
        control.selectedSegmentIndex = StatusFilter.all.rawValue
        // Grows with the user's text size (stock titles stay at 13pt), capped
        // so the bar keeps its shape; past the cap the menu takes over.
        control.segmentedControl.scalesTitleFont(textStyle: .footnote, pointSize: 13, maximumPointSize: 28)
        control.menuImages = StatusFilter.allCases.map { filter -> UIImage? in
            guard let status = filter.status else { return nil }
            return UIImage(systemName: "circle.fill")?.withTintColor(status.color, renderingMode: .alwaysOriginal)
        }
        control.addTarget(self, action: #selector(statusFilterChanged), for: .valueChanged)
        Self.applyStatusColors(for: .all, to: control.segmentedControl)
        return control
    }()

    /// Tints the selected segment with its status's badge colors (soft fill,
    /// status-colored text), matching the row badges below. "All" keeps
    /// the stock look. A stock segmented control can only color the
    /// *selected* segment, so unselected titles stay neutral.
    private static func applyStatusColors(for filter: StatusFilter, to control: UISegmentedControl) {
        control.selectedSegmentTintColor = filter.status?.softColor
        var attributes = control.titleTextAttributes(for: .selected) ?? [:]
        attributes[.foregroundColor] = filter.status?.textColor ?? AppTheme.Color.textPrimary
        control.setTitleTextAttributes(attributes, for: .selected)
    }

    /// Container so the status filter can collapse (via `isHidden` in the
    /// root stack) when there are no items at all.
    private lazy var filterContainer: UIView = {
        let container = UIView()
        let stack = UIStackView(arrangedSubviews: [statusFilterControl, dateFilterChip])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = AppTheme.Spacing.sm
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            statusFilterControl.widthAnchor.constraint(equalTo: stack.widthAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: AppTheme.Spacing.sm),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -AppTheme.Spacing.sm),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: AppTheme.Metrics.screenMargin),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -AppTheme.Metrics.screenMargin),
        ])
        return container
    }()

    /// "Dec 18 ✕": tapping it removes the date filter.
    private lazy var dateFilterChip: UIButton = {
        var config = UIButton.Configuration.tinted()
        config.baseForegroundColor = AppTheme.Color.primary
        config.cornerStyle = .capsule
        config.image = UIImage(systemName: "xmark.circle.fill")
        config.imagePlacement = .trailing
        config.imagePadding = AppTheme.Spacing.xs
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 10)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline)
            return attributes
        }
        let button = UIButton(configuration: config)
        button.isHidden = true
        button.accessibilityHint = "Removes the filter"
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.addTarget(self, action: #selector(clearDateFilter), for: .touchUpInside)
        return button
    }()

    /// Category filter + sort order as a nav-bar `UIMenu` rather than a
    /// second pushed screen — a short category list and three-item sort order
    /// don't carry their own screen, and the inline status segments already
    /// cover status filtering.
    private lazy var filterBarButtonItem: UIBarButtonItem = {
        let item = UIBarButtonItem(image: UIImage(systemName: "line.3.horizontal.decrease.circle"))
        item.accessibilityLabel = "Filter and sort"
        return item
    }()

    /// Shown in place of the filter button while in selection mode — dismisses
    /// the mode without acting on the selection.
    private lazy var cancelButton = UIBarButtonItem(
        barButtonSystemItem: .cancel, target: self, action: #selector(exitSelectionMode)
    )

    /// Leading toggle in selection mode. Its title flips to "Deselect All"
    /// once every visible row is selected, mirroring Mail/Photos.
    private lazy var selectAllButton = UIBarButtonItem(
        title: "Select All", style: .plain, target: self, action: #selector(toggleSelectAll)
    )

    /// Destructive batch action shown in the nav bar while selecting. Tinted
    /// with the system destructive red and disabled until at least one row is
    /// selected. An icon, not a title, so it fits beside Mark Used and Cancel
    /// without the bar folding Cancel into an overflow menu.
    private lazy var deleteBarButton: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "trash"), style: .plain, target: self, action: #selector(deleteSelectedItems)
        )
        item.tintColor = .systemRed
        item.accessibilityLabel = "Delete selected items"
        return item
    }()

    /// Batch Used, beside Delete while selecting. Disabled until something
    /// is selected. An icon for the same reason as Delete.
    private lazy var markUsedBarButton: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "checkmark.circle"), style: .plain,
            target: self, action: #selector(markSelectedItemsUsed)
        )
        item.accessibilityLabel = "Mark selected items as used"
        return item
    }()

    /// "Finish an item with a swipe", between the filters and the list.
    private let swipeTipView = InlineTipView(
        tip: SwipeItemTip(),
        insets: NSDirectionalEdgeInsets(
            top: AppTheme.Spacing.xs, leading: AppTheme.Metrics.screenMargin,
            bottom: AppTheme.Spacing.sm, trailing: AppTheme.Metrics.screenMargin
        )
    )

    private let loadingIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .large)
        indicator.hidesWhenStopped = true
        indicator.translatesAutoresizingMaskIntoConstraints = false
        return indicator
    }()

    private let emptyStateView = EmptyStateView(
        symbolName: "shippingbox",
        title: "No items yet",
        message: "Add a product to start tracking when it expires.",
        actionTitle: "Add an item"
    )

    private let noResultsView = EmptyStateView(
        symbolName: "magnifyingglass",
        title: "No matches",
        message: "No items match your search or filter."
    )

    /// The empty views hug their content, so they're wrapped in a full-size
    /// container that centres them for use as the collection's background.
    private lazy var emptyBackground = emptyStateView.makeCenteredContainer()
    private lazy var noResultsBackground = noResultsView.makeCenteredContainer()

    private var collectionView: UICollectionView!
    /// Used / Thrown Away from a row. Nil hides those actions (screenshot
    /// harness).
    private let consumptionActions: ItemConsumptionActions?
    private var dataSource: UICollectionViewDiffableDataSource<Section, Row>!

    init(
        itemRepository: ItemRepository,
        consumptionActions: ItemConsumptionActions? = nil,
        expiryPolicy: @escaping ExpiryPolicyProvider = { .default }
    ) {
        self.consumptionActions = consumptionActions
        self.itemRepository = itemRepository
        self.expiryPolicy = expiryPolicy
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Items"
        view.backgroundColor = AppTheme.Color.background
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = true
        navigationItem.rightBarButtonItem = filterBarButtonItem
        definesPresentationContext = true
        configureCollectionView()
        configureDataSource()
        layout()
        emptyStateView.onActionTapped = { [weak self] in self?.onAddItemTapped?() }
        if let pendingFilter { apply(filter: pendingFilter) }
        // Undo from the toast restores items while this list may be on screen.
        NotificationCenter.default.addObserver(
            self, selector: #selector(itemsDidChange), name: .itemsDidChange, object: nil
        )
    }

    /// Opens the list narrowed to `filter` (from Home). A status filter
    /// selects its segment; a date filter shows a chip. Search and the
    /// category filter are cleared so the list shows what was tapped.
    func apply(filter: ItemsFilter) {
        pendingFilter = filter
        guard isViewLoaded else { return }
        pendingFilter = nil
        if collectionView.isEditing { exitSelectionMode() }
        searchController.isActive = false
        searchController.searchBar.text = nil
        selectedCategory = nil
        switch filter {
        case .status(let status):
            dateFilter = nil
            setStatusFilter(StatusFilter(status: status))
        case .day, .nextDays:
            dateFilter = filter
            setStatusFilter(.all)
        }
        updateDateFilterChip()
        render()
    }

    private var pendingFilter: ItemsFilter?

    private func setStatusFilter(_ filter: StatusFilter) {
        selectedStatusFilter = filter
        statusFilterControl.selectedSegmentIndex = filter.rawValue
        Self.applyStatusColors(for: filter, to: statusFilterControl.segmentedControl)
    }

    private func updateDateFilterChip() {
        dateFilterChip.isHidden = dateFilter == nil
        dateFilterChip.configuration?.title = dateFilter?.chipTitle()
        dateFilterChip.accessibilityLabel = dateFilter?.chipAccessibilityLabel()
    }

    @objc private func clearDateFilter() {
        dateFilter = nil
        updateDateFilterChip()
        render()
    }

    @objc private func itemsDidChange() {
        guard viewIfLoaded?.window != nil else { return }
        Task { await refresh() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // UIKit's hidesSearchBarWhenScrolling tracking is only reliable
        // alongside prefersLargeTitles (a compact title was the deliberate
        // choice for this screen). Left as-is, the search bar can return from
        // a push/pop still collapsed; forcing it fully visible on appear and
        // re-enabling hide-on-scroll in viewDidAppear is the standard
        // workaround for this long-standing UIKit issue.
        navigationItem.hidesSearchBarWhenScrolling = false
        Task { await refresh() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        navigationItem.hidesSearchBarWhenScrolling = true
        swipeTipView.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        swipeTipView.stop()
    }

    // MARK: Setup

    private func configureCollectionView() {
        var config = UICollectionLayoutListConfiguration(appearance: .plain)
        // Rows are self-contained cards with their own fill and spacing, so
        // the list's full-width separators and grouped background are off.
        config.showsSeparators = false
        config.backgroundColor = .clear
        // Leading: Used (the common outcome, full swipe allowed). Trailing:
        // Thrown Away, then Delete at the edge. Swipes on an item act on the
        // whole item (Details asks how much). A group header offers only
        // Use Oldest, which does ask, since it stands for several batches.
        config.leadingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, self.consumptionActions != nil,
                  let row = self.dataSource.itemIdentifier(for: indexPath) else { return nil }
            let used: UIContextualAction
            switch row {
            case .item(let id):
                used = UIContextualAction(style: .normal, title: "Used") { [weak self] _, _, completion in
                    self?.consumeItem(id: id, kind: .used, completion: completion)
                }
            case .group(let key):
                used = UIContextualAction(style: .normal, title: "Use Oldest") { [weak self] _, _, completion in
                    self?.useOldestBatch(ofGroup: key, completion: completion)
                }
            }
            used.image = UIImage(systemName: "checkmark.circle")
            used.backgroundColor = AppTheme.Color.primary
            return UISwipeActionsConfiguration(actions: [used])
        }
        config.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, case .item(let id) = self.dataSource.itemIdentifier(for: indexPath) else { return nil }
            let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, completion in
                self?.deleteItem(id: id, completion: completion)
            }
            delete.image = UIImage(systemName: "trash")
            guard self.consumptionActions != nil else { return UISwipeActionsConfiguration(actions: [delete]) }
            let thrownAway = UIContextualAction(style: .normal, title: "Thrown Away") { [weak self] _, _, completion in
                self?.consumeItem(id: id, kind: .discarded, completion: completion)
            }
            thrownAway.image = UIImage(systemName: "trash.slash")
            thrownAway.backgroundColor = AppTheme.Color.expiringSoon
            // Delete is a mistake-fixer, so a full swipe shouldn't trigger it.
            let configuration = UISwipeActionsConfiguration(actions: [delete, thrownAway])
            configuration.performsFirstActionWithFullSwipe = false
            return configuration
        }
        let layout = UICollectionViewCompositionalLayout.list(using: config)

        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.setContentHuggingPriority(.defaultLow, for: .vertical)
        // Lets a tap toggle each row's selection once `isEditing` is on; normal
        // (non-editing) taps stay single-selection drill-downs.
        collectionView.allowsMultipleSelectionDuringEditing = true

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress))
        collectionView.addGestureRecognizer(longPress)
    }

    private func configureDataSource() {
        let registration = UICollectionView.CellRegistration<ItemListCell, Row> { [weak self] cell, _, row in
            guard let self else { return }
            switch row {
            case .item(let id):
                guard let item = self.itemsByID[id] else { return }
                cell.configure(
                    with: item, policy: self.currentPolicy,
                    isBatch: self.groupsByKey[ItemNameKey.key(for: item.name)] != nil,
                    customActions: self.accessibilityActions(for: item.id)
                )
                // The leading selection circle that slides in while the list
                // is editing; it alone signals selection, so the cell keeps its
                // clear background rather than the list's grey selection fill.
                cell.accessories = [.multiselect(displayed: .whenEditing)]
            case .group(let key):
                guard let group = self.groupsByKey[key] else { return }
                cell.configure(
                    with: group, isExpanded: self.expandedGroupKeys.contains(key), policy: self.currentPolicy,
                    customActions: self.accessibilityActions(forGroup: key)
                )
                // Not selectable, so no selection circle; a clear spacer of
                // the same width keeps the header lined up with the rows
                // while selecting. The chevron inside the card shows it opens.
                let spacer = UICellAccessory.CustomViewConfiguration(
                    customView: UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1)),
                    placement: .leading(displayed: .whenEditing),
                    reservedLayoutWidth: .standard
                )
                cell.accessories = [.customView(configuration: spacer)]
            }
        }
        dataSource = UICollectionViewDiffableDataSource<Section, Row>(collectionView: collectionView) {
            collectionView, indexPath, row in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: row)
        }
    }

    private func layout() {
        let rootStack = UIStackView(arrangedSubviews: [filterContainer, swipeTipView, collectionView])
        rootStack.axis = .vertical
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rootStack)
        view.addSubview(loadingIndicator)

        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            rootStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rootStack.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    // MARK: Data

    @MainActor
    private func refresh() async {
        if !hasLoadedOnce { loadingIndicator.startAnimating() }
        do {
            allItems = try await itemRepository.fetchAll()
            render()
        } catch {
            presentError(title: "Couldn't Load Items", error)
        }
        loadingIndicator.stopAnimating()
        hasLoadedOnce = true
    }

    /// Rebuilds the visible rows from `allItems` plus the current search text
    /// and filters — called on refresh, on every search-text change, when a
    /// filter changes, and after a swipe delete.
    private func render() {
        currentPolicy = expiryPolicy()
        updateFilterMenu()
        updateFilterIndicator()

        guard !allItems.isEmpty else {
            filterContainer.isHidden = true
            collectionView.backgroundView = emptyBackground
            itemsByID = [:]
            groupsByKey = [:]
            updateSwipeTip(visibleCount: 0)
            apply(rows: [])
            return
        }

        // Selection mode hides the filters; expanding a group re-renders
        // while selecting, so this mustn't bring them back.
        filterContainer.isHidden = collectionView.isEditing
        let visible = filteredItems()
        itemsByID = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Grouping runs after every filter, so a product with one batch left
        // in view is a plain row.
        let entries = ItemGrouping.entries(for: visible, sort: selectedSortOrder.grouping)
        groupsByKey = [:]
        for case .group(let group) in entries { groupsByKey[group.nameKey] = group }
        expandGroupsMatchingSearch()
        collectionView.backgroundView = visible.isEmpty ? noResultsBackground : nil
        updateSwipeTip(visibleCount: visible.count)
        apply(rows: rows(for: entries))
    }

    private func updateSwipeTip(visibleCount: Int) {
        swipeTipView.isUseful = consumptionActions != nil && SwipeItemTip.isUseful(
            itemCount: visibleCount, isSelecting: collectionView.isEditing,
            isVoiceOverRunning: UIAccessibility.isVoiceOverRunning,
            isLargeText: traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        )
    }

    private func rows(for entries: [ItemsListEntry]) -> [Row] {
        entries.flatMap { entry -> [Row] in
            switch entry {
            case .single(let item):
                return [.item(item.id)]
            case .group(let group):
                let header = Row.group(nameKey: group.nameKey)
                guard expandedGroupKeys.contains(group.nameKey) else { return [header] }
                return [header] + group.batches.map { .item($0.id) }
            }
        }
    }

    /// A search opens the groups it matched, each once per query.
    private func expandGroupsMatchingSearch() {
        let query = currentSearchQuery
        if query != autoExpandedQuery {
            autoExpandedQuery = query
            autoExpandedKeys = []
        }
        guard !query.isEmpty else { return }
        let newlyMatched = Set(groupsByKey.keys).subtracting(autoExpandedKeys)
        expandedGroupKeys.formUnion(newlyMatched)
        autoExpandedKeys.formUnion(newlyMatched)
    }

    private func toggleGroup(_ key: String) {
        if expandedGroupKeys.contains(key) {
            expandedGroupKeys.remove(key)
        } else {
            expandedGroupKeys.insert(key)
        }
        render()
        if collectionView.isEditing { updateSelectionUI() }
    }

    private func apply(rows: [Row]) {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections([.main])
        snapshot.appendItems(rows, toSection: .main)
        // Re-render any carried-over rows so an edited item (same id, changed
        // fields/status) refreshes instead of showing stale content.
        let current = Set(dataSource.snapshot().itemIdentifiers)
        let carried = rows.filter { current.contains($0) }
        if !carried.isEmpty { snapshot.reconfigureItems(carried) }
        dataSource.apply(snapshot, animatingDifferences: hasLoadedOnce)
    }

    private func deleteItem(id: Item.ID, completion: @escaping (Bool) -> Void) {
        guard itemsByID[id] != nil else { completion(false); return }
        Task { @MainActor in
            do {
                try await itemRepository.delete(id: id)
                feedbackGenerator.notificationOccurred(.success)
                allItems.removeAll { $0.id == id }
                completion(true)
                render()
            } catch {
                feedbackGenerator.notificationOccurred(.error)
                completion(false)
                presentError(title: "Couldn't Delete", error)
            }
        }
    }

    /// VoiceOver's equivalent of the swipe actions.
    private func accessibilityActions(for id: Item.ID) -> [UIAccessibilityCustomAction] {
        var actions: [UIAccessibilityCustomAction] = []
        if consumptionActions != nil {
            actions.append(UIAccessibilityCustomAction(name: "Mark as Used") { [weak self] _ in
                self?.consumeItem(id: id, kind: .used) { _ in }
                return true
            })
            actions.append(UIAccessibilityCustomAction(name: "Mark as Thrown Away") { [weak self] _ in
                self?.consumeItem(id: id, kind: .discarded) { _ in }
                return true
            })
        }
        actions.append(UIAccessibilityCustomAction(name: "Delete") { [weak self] _ in
            self?.deleteItem(id: id) { _ in }
            return true
        })
        return actions
    }

    /// VoiceOver's equivalent of the group header's swipe.
    private func accessibilityActions(forGroup key: String) -> [UIAccessibilityCustomAction] {
        guard consumptionActions != nil else { return [] }
        return [UIAccessibilityCustomAction(name: "Use Oldest") { [weak self] _ in
            self?.useOldestBatch(ofGroup: key) { _ in }
            return true
        }]
    }

    /// Uses the batch the group header shows as "Next": the soonest one the
    /// current filters let through. Asks how much first, as Details does,
    /// unless it's a single counted thing.
    private func useOldestBatch(ofGroup key: String, completion: @escaping (Bool) -> Void) {
        guard let batch = groupsByKey[key]?.soonest else { completion(false); return }
        guard ConsumptionAmountViewModel.needsAmount(for: batch) else {
            consumeItem(id: batch.id, kind: .used, completion: completion)
            return
        }
        let sheet = ConsumptionAmountViewController(
            viewModel: ConsumptionAmountViewModel(item: batch, kind: .used, showsExpiry: true)
        ) { [weak self] amount in
            // By id, so a change made while the sheet was open is respected.
            self?.consumeItem(id: batch.id, amount: amount, kind: .used) { _ in }
        }
        // Closes the swipe now; nothing has been used until Done.
        completion(true)
        present(sheet.embeddedInSheet(), animated: true)
    }

    /// `amount` nil means the whole item.
    private func consumeItem(
        id: Item.ID, amount: Double? = nil, kind: ItemEvent.Kind, completion: @escaping (Bool) -> Void
    ) {
        guard let consumptionActions, let item = itemsByID[id] else { completion(false); return }
        Task { @MainActor in
            do {
                let receipt = try await consumptionActions.consume(item, amount: amount, kind: kind)
                SwipeItemTip().invalidate(reason: .actionPerformed)
                feedbackGenerator.notificationOccurred(.success)
                completion(true)
                // When some is left, `.itemsDidChange` reloads the new quantity.
                guard receipt.entries.first?.removedItem ?? true else { return }
                allItems.removeAll { $0.id == id }
                render()
            } catch {
                feedbackGenerator.notificationOccurred(.error)
                completion(false)
                presentError(title: kind == .used ? "Couldn't Mark as Used" : "Couldn't Mark as Thrown Away", error)
            }
        }
    }

    private func presentError(title: String, _ error: Error) {
        let alert = UIAlertController(title: title, message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    // MARK: Filtering

    private var currentSearchQuery: String {
        searchController.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// The items every filter lets through; `ItemGrouping` orders them.
    private func filteredItems() -> [Item] {
        let query = currentSearchQuery
        return allItems.filter { item in
            matchesStatusFilter(item) && matchesDateFilter(item) && matchesSearch(item, query: query) && matchesCategory(item)
        }
    }

    private func matchesCategory(_ item: Item) -> Bool {
        guard let selectedCategory else { return true }
        return item.category.trimmingCharacters(in: .whitespaces) == selectedCategory
    }

    /// Rebuilds the filter menu's two submenus (Category, Sort By) from the
    /// current `allItems`/selection, so a newly-added item's category shows
    /// up and the checkmarks reflect what's actually applied.
    private func updateFilterMenu() {
        let categories = Set(allItems.map { $0.category.trimmingCharacters(in: .whitespaces) })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }

        var categoryActions = [UIAction(title: "All Categories", state: selectedCategory == nil ? .on : .off) { [weak self] _ in
            self?.selectedCategory = nil
            self?.render()
        }]
        categoryActions += categories.map { category in
            UIAction(title: category, state: selectedCategory == category ? .on : .off) { [weak self] _ in
                self?.selectedCategory = category
                self?.render()
            }
        }
        let categoryMenu = UIMenu(title: "Category", options: .singleSelection, children: categoryActions)

        let sortActions = SortOrder.allCases.map { order in
            UIAction(title: order.title, state: order == selectedSortOrder ? .on : .off) { [weak self] _ in
                self?.selectedSortOrder = order
                self?.render()
            }
        }
        let sortMenu = UIMenu(title: "Sort By", options: .singleSelection, children: sortActions)

        filterBarButtonItem.menu = UIMenu(children: [categoryMenu, sortMenu])
    }

    /// Fills in the filter icon when a category or non-default sort is active,
    /// so the user can tell at a glance that the list is narrowed (the status
    /// segments are already visible, so they don't need to drive this).
    private func updateFilterIndicator() {
        let isFiltering = selectedCategory != nil || selectedSortOrder != .expirySoonest
        let symbol = isFiltering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
        filterBarButtonItem.image = UIImage(systemName: symbol)
    }

    private func matchesDateFilter(_ item: Item) -> Bool {
        dateFilter?.matches(item, policy: currentPolicy) ?? true
    }

    private func matchesStatusFilter(_ item: Item) -> Bool {
        switch selectedStatusFilter {
        case .all: return true
        case .expired: return item.status(policy: currentPolicy) == .expired
        case .expiringSoon: return item.status(policy: currentPolicy) == .expiringSoon
        case .good: return item.status(policy: currentPolicy) == .good
        }
    }

    /// Case- and diacritic-insensitive — `localizedStandardContains` gives us
    /// that without hand-rolling folding/normalization.
    private func matchesSearch(_ item: Item, query: String) -> Bool {
        guard !query.isEmpty else { return true }
        return item.name.localizedStandardContains(query) || item.category.localizedStandardContains(query)
    }

    @objc private func statusFilterChanged() {
        selectedStatusFilter = StatusFilter(rawValue: statusFilterControl.selectedSegmentIndex) ?? .all
        Self.applyStatusColors(for: selectedStatusFilter, to: statusFilterControl.segmentedControl)
        render()
    }

    // MARK: Selection mode

    /// Long-pressing a row drops the list into multi-select edit mode with
    /// that row pre-selected — the standard entry gesture used by Mail,
    /// Photos, and Files.
    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, !collectionView.isEditing else { return }
        let location = gesture.location(in: collectionView)
        guard let indexPath = collectionView.indexPathForItem(at: location) else { return }
        // A group header can't be selected; pressing one still starts the mode.
        let isItem: Bool
        if case .item = dataSource.itemIdentifier(for: indexPath) { isItem = true } else { isItem = false }
        enterSelectionMode(initialSelection: isItem ? indexPath : nil)
    }

    private func enterSelectionMode(initialSelection indexPath: IndexPath?) {
        guard !collectionView.isEditing else { return }
        impactFeedback.impactOccurred()
        collectionView.isEditing = true
        // Swap the browsing chrome (search + filter/sort) for the selection
        // controls so the mode reads unambiguously.
        navigationItem.searchController = nil
        filterContainer.isHidden = true
        swipeTipView.isUseful = false
        navigationItem.leftBarButtonItem = selectAllButton
        // Cancel and the destructive batch Delete both live in the nav bar.
        // A bottom toolbar would render behind this screen's tab bar (the
        // Items tab sits in a tab bar controller), hiding Delete out of reach —
        // so the selection actions stay up top where they're always tappable.
        // Cancel keeps the trailing edge (its conventional spot); Delete sits
        // just inside it.
        navigationItem.rightBarButtonItems = consumptionActions == nil
            ? [cancelButton, deleteBarButton]
            : [cancelButton, deleteBarButton, markUsedBarButton]
        if let indexPath {
            collectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
        }
        updateSelectionUI()
    }

    @objc private func exitSelectionMode() {
        guard collectionView.isEditing else { return }
        for indexPath in collectionView.indexPathsForSelectedItems ?? [] {
            collectionView.deselectItem(at: indexPath, animated: false)
        }
        collectionView.isEditing = false
        navigationItem.leftBarButtonItem = nil
        navigationItem.rightBarButtonItems = nil
        navigationItem.rightBarButtonItem = filterBarButtonItem
        navigationItem.searchController = searchController
        navigationItem.title = "Items"
        // Restores the status-filter segments' visibility for the item count.
        render()
    }

    /// Select All covers batches inside closed groups too, so it opens
    /// them first: a selected row should always be visible.
    @objc private func toggleSelectAll() {
        let selectedCount = collectionView.indexPathsForSelectedItems?.count ?? 0
        if selectedCount == itemsByID.count {
            for indexPath in collectionView.indexPathsForSelectedItems ?? [] {
                collectionView.deselectItem(at: indexPath, animated: false)
            }
        } else {
            if !groupsByKey.keys.allSatisfy(expandedGroupKeys.contains) {
                expandedGroupKeys.formUnion(groupsByKey.keys)
                render()
            }
            for row in dataSource.snapshot().itemIdentifiers {
                guard case .item = row, let indexPath = dataSource.indexPath(for: row) else { continue }
                collectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
            }
        }
        updateSelectionUI()
    }

    /// Keeps the title's live count and the Select All/Deselect All toggle in
    /// sync with the current selection.
    private func updateSelectionUI() {
        let selectedCount = collectionView.indexPathsForSelectedItems?.count ?? 0
        // Items only: group headers can't be selected.
        let total = itemsByID.count
        // `navigationItem.title`, not `title`: setting a view controller's
        // `title` also renames its tab ("1 Selected" under the Items icon).
        navigationItem.title = selectedCount == 0 ? "Select Items" : "\(selectedCount) Selected"
        selectAllButton.title = (selectedCount == total && total > 0) ? "Deselect All" : "Select All"
        deleteBarButton.isEnabled = selectedCount > 0
        markUsedBarButton.isEnabled = selectedCount > 0
    }

    private func selectedItems() -> [Item] {
        let indexPaths = collectionView.indexPathsForSelectedItems ?? []
        return indexPaths.compactMap { indexPath in
            guard case .item(let id) = dataSource.itemIdentifier(for: indexPath) else { return nil }
            return itemsByID[id]
        }
    }

    /// Confirms before deleting — a batch delete is harder to recover from
    /// than a single swipe, so it always routes through a destructive action
    /// sheet, mirroring the single-row delete's intent.
    @objc private func deleteSelectedItems() {
        let items = selectedItems()
        guard !items.isEmpty else { return }
        let title = items.count == 1 ? "Delete Item" : "Delete \(items.count) Items"
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: title, style: .destructive) { [weak self] _ in
            self?.performBatchDelete(items)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        // Anchors the sheet on iPad; harmless on iPhone (the only target).
        sheet.popoverPresentationController?.barButtonItem = deleteBarButton
        present(sheet, animated: true)
    }

    /// Confirms first, like batch Delete: a batch is easy to trigger by
    /// accident. One toast with Undo covers the whole batch.
    @objc private func markSelectedItemsUsed() {
        let items = selectedItems()
        guard !items.isEmpty else { return }
        let title = items.count == 1 ? "Mark Item as Used?" : "Mark \(items.count) Items as Used?"
        let sheet = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Mark as Used", style: .default) { [weak self] _ in
            self?.performBatchUsed(items)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = markUsedBarButton
        present(sheet, animated: true)
    }

    /// All or nothing: the service puts back any item it already changed if
    /// one fails, so the list stays as it was and selection mode stays on.
    private func performBatchUsed(_ items: [Item]) {
        guard let consumptionActions else { return }
        Task { @MainActor in
            do {
                try await consumptionActions.consume(items, kind: .used)
                feedbackGenerator.notificationOccurred(.success)
                let ids = Set(items.map(\.id))
                allItems.removeAll { ids.contains($0.id) }
                exitSelectionMode()
            } catch {
                feedbackGenerator.notificationOccurred(.error)
                presentError(title: "Couldn't Mark as Used", error)
            }
        }
    }

    /// Deletes each selected item through the same repository delete the
    /// swipe uses (reminders follow through the sync). One failure surfaces
    /// an error but doesn't abandon the rest.
    private func performBatchDelete(_ items: [Item]) {
        Task { @MainActor in
            var caughtError: Error?
            for item in items {
                do {
                    try await itemRepository.delete(id: item.id)
                    allItems.removeAll { $0.id == item.id }
                } catch {
                    caughtError = error
                }
            }
            feedbackGenerator.notificationOccurred(caughtError == nil ? .success : .error)
            // Leaves selection mode and rebuilds the list from the updated
            // `allItems` (render runs inside exit).
            exitSelectionMode()
            if let caughtError {
                presentError(title: "Couldn't Delete", caughtError)
            }
        }
    }
}

extension ItemsViewController: UICollectionViewDelegate {
    /// A group header opens or closes instead of being selected, in both
    /// browsing and selection mode.
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        guard case .group(let key) = dataSource.itemIdentifier(for: indexPath) else { return true }
        // After this selection pass, so the snapshot isn't swapped under it.
        DispatchQueue.main.async { [weak self] in self?.toggleGroup(key) }
        return false
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        // In selection mode a tap toggles the row's checkmark; the selection
        // stays put so the user can keep building a multi-item selection.
        if collectionView.isEditing {
            updateSelectionUI()
            return
        }
        collectionView.deselectItem(at: indexPath, animated: true)
        guard case .item(let id) = dataSource.itemIdentifier(for: indexPath), let item = itemsByID[id] else { return }
        onItemSelected?(item)
    }

    func collectionView(_ collectionView: UICollectionView, didDeselectItemAt indexPath: IndexPath) {
        guard collectionView.isEditing else { return }
        updateSelectionUI()
    }
}

extension ItemsViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        render()
    }
}

/// List cell that hosts the shared `ItemRowView` card. The row keeps its own
/// card look and spacing; the cell adds the horizontal screen margin and a
/// gap below so the cards read as separate tiles rather than a solid list.
private final class ItemListCell: UICollectionViewListCell {

    private var row: ItemRowView?
    private var isGroupHeader = false

    /// `isBatch` indents the card under its group header.
    func configure(with item: Item, policy: ExpiryPolicy, isBatch: Bool, customActions: [UIAccessibilityCustomAction]) {
        let row = ItemRowView(item: item, policy: policy)
        row.accessibilityCustomActions = customActions
        // Hide the drill-down chevron while editing — selection, not
        // navigation, is what a tap does in that mode.
        row.showsChevron = !configurationState.isEditing
        install(row, isGroupHeader: false, indented: isBatch)
    }

    func configure(
        with group: ItemsGroup, isExpanded: Bool, policy: ExpiryPolicy, customActions: [UIAccessibilityCustomAction]
    ) {
        let row = ItemRowView(group: group, isExpanded: isExpanded, policy: policy)
        row.accessibilityCustomActions = customActions
        install(row, isGroupHeader: true, indented: false)
    }

    private func install(_ row: ItemRowView, isGroupHeader: Bool, indented: Bool) {
        self.row?.removeFromSuperview()
        self.isGroupHeader = isGroupHeader
        // Keep the card's own look: no list selection fill or separators, just
        // the leading multiselect accessory the list draws while editing.
        backgroundConfiguration = .clear()
        // The collection view owns selection (didSelectItemAt); the row is
        // display-only here.
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        let leading = AppTheme.Metrics.screenMargin + (indented ? AppTheme.Spacing.lg : 0)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: contentView.topAnchor),
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: leading),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -AppTheme.Metrics.screenMargin),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -AppTheme.Spacing.sm),
        ])
        self.row = row
    }

    /// Fires whenever the cell's state changes — including the list toggling
    /// in/out of editing — so the chevron tracks edit mode without the view
    /// controller reconfiguring every visible row by hand.
    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        // A group header's chevron is its open/close cue, so it stays.
        guard !isGroupHeader else { return }
        row?.showsChevron = !state.isEditing
        row?.updateSelectionAccessibility(isSelecting: state.isEditing, isSelected: state.isSelected)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        row?.removeFromSuperview()
        row = nil
    }
}
