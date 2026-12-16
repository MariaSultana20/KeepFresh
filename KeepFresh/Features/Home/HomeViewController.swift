import UIKit

/// Home, wired to real data: a greeting header, three summary cards (All
/// Items / Expired / Expiring Soon), and an "Expiring Soon" section showing
/// up to the five soonest-expiring active items — per the design spec, both
/// read from the same `ItemRepository` and refresh every time this screen
/// becomes visible (`viewWillAppear`), which is what picks up an item saved
/// from the Add Item modal, or an edit/delete made from Item Details after
/// popping back, without any extra plumbing between the two.
///
/// Search/filtering and the "See all" action on this section are still
/// ahead (build plan commit 6's remaining scope) — but a row tap now
/// pushes through to Item Details, same as Items' own list.
final class HomeViewController: UIViewController {

    var onAddItemTapped: (() -> Void)?
    var onItemSelected: ((Item) -> Void)?
    /// Bubbled up so the "See all" header action can switch to the Items tab.
    var onSeeAllTapped: (() -> Void)?

    private var user: AuthUser
    private let itemRepository: ItemRepository
    private let expiryPolicy: ExpiryPolicyProvider

    /// Guards the first-load spinner so it shows once on initial appearance,
    /// not on every `viewWillAppear` refresh (which would flash on each
    /// return to the tab).
    private var hasLoadedOnce = false

    private let scrollView: UIScrollView = {
        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = true
        return scrollView
    }()

    private let loadingIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .large)
        indicator.hidesWhenStopped = true
        indicator.translatesAutoresizingMaskIntoConstraints = false
        return indicator
    }()

    private lazy var greetingLabel: UILabel = {
        let label = UILabel()
        label.text = greetingText(for: user)
        label.font = AppTheme.Font.title()
        label.textColor = AppTheme.Color.textPrimary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private lazy var seeAllButton: UIButton = {
        var config = UIButton.Configuration.plain()
        config.title = "See all"
        config.baseForegroundColor = AppTheme.Color.primary
        config.contentInsets = .zero
        let button = UIButton(configuration: config)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.addTarget(self, action: #selector(seeAllTapped), for: .touchUpInside)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.isHidden = true
        return button
    }()

    private let summaryStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 12
        return stack
    }()

    /// Holds either the "Expiring Soon" empty state or up to five
    /// `ItemRowView`s, swapped out on every `refresh()`.
    private let expiringSoonStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 10
        return stack
    }()

    private let emptyStateView: EmptyStateView = {
        EmptyStateView(
            symbolName: "checkmark.seal",
            title: "Nothing expiring soon",
            actionTitle: "Add an item"
        )
    }()

    /// Holds the empty state so it can be centred in the space below the
    /// summary cards. Unlike a full-screen background, this is a section
    /// placeholder, so it centres within its own (stretched) bounds.
    private lazy var emptyStateContainer: UIView = {
        let container = UIView()
        emptyStateView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(emptyStateView)
        NSLayoutConstraint.activate([
            // Fill the width (the container is already inside the screen
            // margins) and centre vertically in the stretched container.
            emptyStateView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            emptyStateView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            emptyStateView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            emptyStateView.topAnchor.constraint(greaterThanOrEqualTo: container.topAnchor),
            emptyStateView.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor),
        ])
        return container
    }()

    /// Stretches `emptyStateContainer` down to the bottom of the visible scroll
    /// area so the empty state centres in the space below the cards. Active only
    /// while the empty state is shown. Not required, so that at very large
    /// Dynamic Type — where the cards alone fill the screen — it yields to the
    /// natural content height instead of conflicting.
    private lazy var emptyStateBottomConstraint: NSLayoutConstraint = {
        let constraint = emptyStateContainer.bottomAnchor.constraint(
            equalTo: scrollView.frameLayoutGuide.bottomAnchor, constant: -AppTheme.Spacing.xxl
        )
        constraint.priority = .defaultHigh
        return constraint
    }()

    /// Used / Thrown Away from a row's context menu. Nil hides them
    /// (screenshot harness).
    private let consumptionActions: ItemConsumptionActions?
    private let feedbackGenerator = UINotificationFeedbackGenerator()

    init(
        user: AuthUser,
        itemRepository: ItemRepository,
        consumptionActions: ItemConsumptionActions? = nil,
        expiryPolicy: @escaping ExpiryPolicyProvider = { .default }
    ) {
        self.consumptionActions = consumptionActions
        self.user = user
        self.itemRepository = itemRepository
        self.expiryPolicy = expiryPolicy
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.Color.background
        layout()
        // Undo from the toast can bring an item back while Home is showing.
        NotificationCenter.default.addObserver(
            self, selector: #selector(itemsDidChange), name: .itemsDidChange, object: nil
        )
    }

    @objc private func itemsDidChange() {
        guard viewIfLoaded?.window != nil else { return }
        Task { await refresh() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Task { await refresh() }
    }

    private func layout() {
        [SummaryCard.Kind.allItems, .expired, .expiringSoon].forEach { kind in
            summaryStack.addArrangedSubview(SummaryCard(kind: kind, count: 0))
        }

        emptyStateView.onActionTapped = { [weak self] in self?.onAddItemTapped?() }
        expiringSoonStack.addArrangedSubview(emptyStateContainer)

        let sectionTitle: UILabel = {
            let label = UILabel()
            label.text = "Expiring Soon"
            label.font = AppTheme.Font.headline()
            label.textColor = AppTheme.Color.textPrimary
            label.adjustsFontForContentSizeCategory = true
            return label
        }()
        let sectionHeader = UIStackView(arrangedSubviews: [sectionTitle, seeAllButton])
        sectionHeader.spacing = AppTheme.Spacing.sm
        updateSectionHeaderAxis(sectionHeader)
        // At accessibility sizes "Expiring Soon" fills the row and squeezes
        // "See all" into a one-letter-wide column, so stack them instead.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (self: HomeViewController, _: UITraitCollection) in
            self.updateSectionHeaderAxis(sectionHeader)
        }

        let contentStack = UIStackView(arrangedSubviews: [greetingLabel, summaryStack, sectionHeader, expiringSoonStack])
        contentStack.axis = .vertical
        contentStack.spacing = AppTheme.Spacing.xl
        contentStack.setCustomSpacing(AppTheme.Spacing.xxl, after: summaryStack)
        contentStack.setCustomSpacing(AppTheme.Spacing.md, after: sectionHeader)
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        // Scrollable so the greeting, cards, and up to five rows never clip —
        // the previous fixed layout had no scroll container, so large Dynamic
        // Type or a full list ran off the bottom of the screen.
        view.addSubview(scrollView)
        scrollView.addSubview(contentStack)
        view.addSubview(loadingIndicator)

        let margin = AppTheme.Metrics.screenMargin
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            // Horizontal size tracks the visible frame (fixed margins); height
            // is driven by the content, which is what makes it scroll.
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: margin),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -margin),
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: AppTheme.Spacing.lg),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -AppTheme.Spacing.xxl),

            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    @MainActor
    private func refresh() async {
        if !hasLoadedOnce {
            loadingIndicator.startAnimating()
            scrollView.isHidden = true
        }
        do {
            let items = try await itemRepository.fetchAll()
            updateSummaryCards(with: items)
            updateExpiringSoonSection(with: items)
        } catch {
            presentFetchError(error)
        }
        loadingIndicator.stopAnimating()
        scrollView.isHidden = false
        hasLoadedOnce = true
    }

    private func presentFetchError(_ error: Error) {
        let alert = UIAlertController(
            title: "Couldn't Load Items",
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    private func updateSummaryCards(with items: [Item]) {
        summaryStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let policy = expiryPolicy()
        let expiredCount = items.filter { $0.status(policy: policy) == .expired }.count
        let expiringSoonCount = items.filter { $0.status(policy: policy) == .expiringSoon }.count
        summaryStack.addArrangedSubview(SummaryCard(kind: .allItems, count: items.count))
        summaryStack.addArrangedSubview(SummaryCard(kind: .expired, count: expiredCount))
        summaryStack.addArrangedSubview(SummaryCard(kind: .expiringSoon, count: expiringSoonCount))
    }

    private func updateExpiringSoonSection(with items: [Item]) {
        // Drop the stretch-to-bottom constraint before clearing so removing the
        // container doesn't leave a dangling active constraint.
        emptyStateBottomConstraint.isActive = false
        expiringSoonStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        // "See all" only makes sense once there's a list to see.
        seeAllButton.isHidden = items.isEmpty
        if items.isEmpty {
            expiringSoonStack.addArrangedSubview(emptyStateContainer)
            // Fill the space below the cards so the empty state sits centred in
            // it rather than hugging the section header.
            emptyStateBottomConstraint.isActive = true
        } else {
            // itemRepository.fetchAll() is already sorted by expiry date
            // ascending, so the first five are the soonest-expiring.
            let policy = expiryPolicy()
            for item in items.prefix(5) {
                let row = ItemRowView(item: item, policy: policy)
                row.addTarget(self, action: #selector(rowTapped(_:)), for: .touchUpInside)
                if consumptionActions != nil {
                    row.addInteraction(UIContextMenuInteraction(delegate: self))
                    row.accessibilityCustomActions = [
                        UIAccessibilityCustomAction(name: "Mark as Used") { [weak self] _ in
                            self?.consume(item, kind: .used); return true
                        },
                        UIAccessibilityCustomAction(name: "Mark as Thrown Away") { [weak self] _ in
                            self?.consume(item, kind: .discarded); return true
                        },
                    ]
                }
                expiringSoonStack.addArrangedSubview(row)
            }
        }
    }

    /// Acts on the whole item, like the Items swipes; Details asks how much.
    private func consume(_ item: Item, kind: ItemEvent.Kind) {
        guard let consumptionActions else { return }
        Task { @MainActor in
            do {
                try await consumptionActions.consume(item, kind: kind)
                // The itemsDidChange post reloads the cards and rows.
                feedbackGenerator.notificationOccurred(.success)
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
    }

    @objc private func rowTapped(_ sender: ItemRowView) {
        onItemSelected?(sender.item)
    }

    private func updateSectionHeaderAxis(_ header: UIStackView) {
        let isAccessibilitySize = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        header.axis = isAccessibilitySize ? .vertical : .horizontal
        header.alignment = isAccessibilitySize ? .leading : .firstBaseline
    }

    @objc private func seeAllTapped() {
        onSeeAllTapped?()
    }

    /// Called by `HomeCoordinator` after a successful Edit Profile save so
    /// the greeting updates immediately without requiring a re-launch.
    func update(user: AuthUser) {
        self.user = user
        greetingLabel.text = greetingText(for: user)
    }

    private func greetingText(for user: AuthUser) -> String {
        let name = user.displayName ?? user.email ?? "there"
        return "Hi, \(name) 👋"
    }
}

/// One of the three tappable summary cards at the top of Home.
private final class SummaryCard: UIView {
    enum Kind {
        case allItems, expired, expiringSoon

        var title: String {
            switch self {
            case .allItems: return "All Items"
            case .expired: return "Expired"
            case .expiringSoon: return "Expiring Soon"
            }
        }

        var color: UIColor {
            switch self {
            case .allItems: return AppTheme.Color.textPrimary
            case .expired: return ExpiryStatus.expired.textColor
            case .expiringSoon: return ExpiryStatus.expiringSoon.textColor
            }
        }
    }

    init(kind: Kind, count: Int) {
        super.init(frame: .zero)
        AppTheme.applyCardStyle(to: self)

        let countLabel = UILabel()
        countLabel.text = "\(count)"
        countLabel.font = AppTheme.Font.statLabel()
        countLabel.textColor = kind.color
        countLabel.adjustsFontForContentSizeCategory = true

        let titleLabel = UILabel()
        titleLabel.text = kind.title
        titleLabel.font = AppTheme.Font.caption()
        titleLabel.textColor = AppTheme.Color.textSecondary
        titleLabel.numberOfLines = 2
        titleLabel.adjustsFontForContentSizeCategory = true

        let stack = UIStackView(arrangedSubviews: [countLabel, titleLabel])
        stack.axis = .vertical
        stack.spacing = AppTheme.Spacing.xs
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.isUserInteractionEnabled = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: AppTheme.Spacing.lg),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -AppTheme.Spacing.lg),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: AppTheme.Spacing.md),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -AppTheme.Spacing.md),
        ])

        // Read the whole card as one unit ("12, All Items") rather than two
        // separate fragments.
        isAccessibilityElement = true
        accessibilityLabel = "\(count) \(kind.title)"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

extension HomeViewController: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let item = (interaction.view as? ItemRowView)?.item else { return nil }
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Mark as Used", image: UIImage(systemName: "checkmark.circle")) { _ in
                    self?.consume(item, kind: .used)
                },
                UIAction(title: "Mark as Thrown Away", image: UIImage(systemName: "trash.slash")) { _ in
                    self?.consume(item, kind: .discarded)
                },
            ])
        })
    }
}
