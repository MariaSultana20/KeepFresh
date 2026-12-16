import SwiftUI
import UIKit

/// Home: a greeting, a stock health card (a stacked status bar whose
/// legend opens Items filtered to that status), a week strip of the next
/// seven days, and Up Next — expired items pinned as one "Review" row, then
/// the next items to expire grouped by day (or one day's items, when a day
/// is picked in the strip) — and a Progress card of what was used versus
/// thrown away this month. Everything reloads when the screen appears,
/// when items change, and when the day changes.
final class HomeViewController: UIViewController {

    var onAddItemTapped: (() -> Void)?
    var onItemSelected: ((Item) -> Void)?
    /// Opens the Expiry Calendar.
    var onCalendarTapped: (() -> Void)?
    /// The Progress card body was tapped.
    var onInsightsTapped: (() -> Void)?
    /// Opens the Items tab narrowed to a status or dates.
    var onShowItems: ((ItemsFilter) -> Void)?

    private var user: AuthUser
    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    /// Remembers the Progress card's period.
    private let settingsStore: SettingsStore
    private let expiryPolicy: ExpiryPolicyProvider

    /// Guards the first-load spinner so it shows once on initial appearance,
    /// not on every `viewWillAppear` refresh (which would flash on each
    /// return to the tab).
    private var hasLoadedOnce = false
    /// The last fetch, so picking a day re-renders without refetching.
    private var items: [Item] = []
    private var events: [ItemEvent] = []
    /// The day picked in the week strip; cleared when Home reappears.
    private var selectedDay: Date?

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

    /// Stacked expired / expiring soon / good bar; hidden with no items.
    private lazy var stockHealthCard = HostedSwiftUIView(makeStockHealthCard(StockHealth()))

    private lazy var weekHeader: UIStackView = {
        let title = UILabel()
        title.text = "This Week"
        title.font = AppTheme.Font.headline()
        title.textColor = AppTheme.Color.textPrimary
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        title.accessibilityTraits = .header

        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "calendar")
        // Fixed size: the scaled title already carries the Dynamic Type growth.
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 17)
        configuration.title = "Calendar"
        configuration.imagePadding = AppTheme.Spacing.xs
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 0)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            // Capped so the button stays a secondary control at AX sizes.
            attributes.font = UIFontMetrics(forTextStyle: .subheadline)
                .scaledFont(for: .systemFont(ofSize: 15), maximumPointSize: 28)
            return attributes
        }
        let calendarButton = UIButton(configuration: configuration)
        calendarButton.tintColor = AppTheme.Color.primary
        calendarButton.accessibilityHint = "Shows every expiry date in a calendar"
        calendarButton.setContentHuggingPriority(.required, for: .horizontal)
        calendarButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        calendarButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        calendarButton.addAction(UIAction { [weak self] _ in self?.onCalendarTapped?() }, for: .touchUpInside)

        let header = UIStackView(arrangedSubviews: [title, calendarButton])
        header.spacing = AppTheme.Spacing.sm
        // Side by side normally; stacked at accessibility sizes, where the
        // two don't fit on one line.
        let updateAxis = { (header: UIStackView) in
            let isLarge = header.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            header.axis = isLarge ? .vertical : .horizontal
            header.alignment = isLarge ? .leading : .center
        }
        updateAxis(header)
        header.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (header: UIStackView, _: UITraitCollection) in
            updateAxis(header)
        }
        return header
    }()

    private lazy var weekStrip = HostedSwiftUIView(makeWeekStrip(days: [], selectedDay: nil))

    private lazy var progressCard = HostedSwiftUIView(makeProgressCard(
        HomeStatsCalculator().progress([], period: .month), hasAnyEvents: false
    ))

    /// The pinned Review row, day captions and item rows, rebuilt on every
    /// render.
    private let upNextStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 10
        return stack
    }()

    /// Shown in place of everything below the greeting when there are no
    /// items and nothing was ever marked Used or Thrown Away.
    private let noItemsView = EmptyStateView(
        symbolName: "shippingbox",
        title: "No items yet",
        message: "Add a product to start tracking when it expires.",
        actionTitle: "Add an item"
    )

    /// Holds `noItemsView` so it can be centred in the space below the
    /// greeting.
    private lazy var emptyStateContainer: UIView = {
        let container = UIView()
        noItemsView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(noItemsView)
        NSLayoutConstraint.activate([
            noItemsView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            noItemsView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            noItemsView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            noItemsView.topAnchor.constraint(greaterThanOrEqualTo: container.topAnchor),
            noItemsView.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor),
        ])
        return container
    }()

    /// Stretches `emptyStateContainer` down to the bottom of the visible
    /// scroll area so the empty state centres below the greeting. Not
    /// required, so at very large Dynamic Type it yields to the natural
    /// content height instead of conflicting.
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
        eventRepository: ItemEventRepository = InMemoryItemEventRepository(),
        settingsStore: SettingsStore? = nil,
        consumptionActions: ItemConsumptionActions? = nil,
        expiryPolicy: @escaping ExpiryPolicyProvider = { .default }
    ) {
        self.consumptionActions = consumptionActions
        self.user = user
        self.itemRepository = itemRepository
        self.eventRepository = eventRepository
        self.settingsStore = settingsStore ?? InMemorySettingsStore()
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
        // "Today" moves at midnight and with time zone or clock changes.
        for name in [UIApplication.significantTimeChangeNotification, .NSCalendarDayChanged] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(dayDidChange), name: name, object: nil
            )
        }
    }

    @objc private func dayDidChange() {
        Task { @MainActor in
            guard viewIfLoaded?.window != nil else { return }
            await refresh()
        }
    }

    @objc private func itemsDidChange() {
        guard viewIfLoaded?.window != nil else { return }
        Task { await refresh() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        selectedDay = nil
        Task { await refresh() }
    }

    private func layout() {
        noItemsView.onActionTapped = { [weak self] in self?.onAddItemTapped?() }

        stockHealthCard.attach(to: self)
        weekStrip.attach(to: self)
        progressCard.attach(to: self)
        let contentStack = UIStackView(arrangedSubviews: [
            greetingLabel, stockHealthCard.view, weekHeader, weekStrip.view, upNextStack,
            progressCard.view, emptyStateContainer,
        ])
        contentStack.axis = .vertical
        contentStack.spacing = AppTheme.Spacing.xl
        contentStack.setCustomSpacing(AppTheme.Spacing.xxl, after: stockHealthCard.view)
        contentStack.setCustomSpacing(AppTheme.Spacing.md, after: weekHeader)
        contentStack.setCustomSpacing(AppTheme.Spacing.xxl, after: upNextStack)
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        // Scrollable so nothing clips at large Dynamic Type.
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
        stockHealthCard.didAttach(to: self)
        weekStrip.didAttach(to: self)
        progressCard.didAttach(to: self)
    }

    @MainActor
    private func refresh() async {
        if !hasLoadedOnce {
            loadingIndicator.startAnimating()
            scrollView.isHidden = true
        }
        do {
            async let fetchedItems = itemRepository.fetchAll()
            async let fetchedEvents = eventRepository.allEvents()
            (items, events) = try await (fetchedItems, fetchedEvents)
            render()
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

    private func render() {
        let stats = HomeStatsCalculator(policy: expiryPolicy())
        let hasItems = !items.isEmpty
        let hasEvents = !events.isEmpty
        stockHealthCard.update(makeStockHealthCard(stats.stockHealth(items)))
        let period = settingsStore.settings.progressPeriod
        progressCard.update(makeProgressCard(stats.progress(events, period: period), hasAnyEvents: hasEvents))
        let upNext = HomeUpNext(items: items, selectedDay: selectedDay, stats: stats)
        weekStrip.update(makeWeekStrip(days: upNext.strip, selectedDay: upNext.selectedDay))

        for view in [stockHealthCard.view, weekHeader, weekStrip.view] {
            view.isHidden = !hasItems
        }
        // With history but no items, Up Next shows its own empty state above
        // the Progress card; with neither, one screen-wide empty state.
        let isEmpty = !hasItems && !hasEvents
        upNextStack.isHidden = isEmpty
        progressCard.view.isHidden = isEmpty
        emptyStateContainer.isHidden = !isEmpty
        emptyStateBottomConstraint.isActive = isEmpty
        renderUpNext(upNext)
    }

    private func makeStockHealthCard(_ health: StockHealth) -> StockHealthCard {
        StockHealthCard(health: health) { [weak self] status in
            self?.onShowItems?(.status(status))
        }
    }

    private func makeProgressCard(_ progress: PeriodProgress, hasAnyEvents: Bool) -> ProgressCard {
        ProgressCard(
            progress: progress, hasAnyEvents: hasAnyEvents,
            onPeriodChange: { [weak self] period in self?.setProgressPeriod(period) },
            onOpen: { [weak self] in self?.onInsightsTapped?() }
        )
    }

    /// Persists the choice and re-renders from the cached events; no refetch.
    private func setProgressPeriod(_ period: ProgressPeriod) {
        guard period != settingsStore.settings.progressPeriod else { return }
        settingsStore.update { $0.progressPeriod = period }
        render()
    }

    private func makeWeekStrip(days: [WeekStripDay], selectedDay: Date?) -> WeekStrip {
        WeekStrip(days: days, selectedDay: selectedDay) { [weak self] day in
            self?.toggleSelectedDay(day)
        }
    }

    private func toggleSelectedDay(_ day: Date) {
        selectedDay = selectedDay == day ? nil : day
        render()
        UIAccessibility.post(notification: .layoutChanged, argument: upNextStack)
    }

    private func renderUpNext(_ upNext: HomeUpNext) {
        upNextStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if upNext.expiredCount > 0 {
            let row = ReviewExpiredRow(count: upNext.expiredCount)
            row.addTarget(self, action: #selector(reviewExpiredTapped), for: .touchUpInside)
            upNextStack.addArrangedSubview(row)
            upNextStack.setCustomSpacing(AppTheme.Spacing.lg, after: row)
        }

        if upNext.isEmpty {
            let empty: EmptyStateView
            if let day = upNext.selectedDay {
                let title = HomeUpNext.dayTitle(
                    for: day, today: Calendar.current.startOfDay(for: Date()), calendar: .current, locale: .current
                )
                empty = EmptyStateView(symbolName: "calendar", title: "Nothing expiring \(Self.onPhrase(title))")
            } else {
                empty = EmptyStateView(
                    symbolName: "checkmark.seal", title: "Nothing expiring soon", actionTitle: "Add an item"
                )
                empty.onActionTapped = { [weak self] in self?.onAddItemTapped?() }
            }
            upNextStack.addArrangedSubview(empty)
            return
        }

        let policy = expiryPolicy()
        for group in upNext.groups {
            let caption = UILabel()
            caption.text = group.title
            caption.font = AppTheme.Font.caption()
            caption.textColor = AppTheme.Color.textSecondary
            caption.adjustsFontForContentSizeCategory = true
            caption.numberOfLines = 0
            caption.accessibilityTraits = .header
            upNextStack.addArrangedSubview(caption)
            upNextStack.setCustomSpacing(AppTheme.Spacing.xs, after: caption)
            for item in group.items {
                upNextStack.addArrangedSubview(makeRow(for: item, policy: policy))
            }
            if let last = upNextStack.arrangedSubviews.last {
                upNextStack.setCustomSpacing(AppTheme.Spacing.lg, after: last)
            }
        }

        if upNext.hiddenCount > 0 {
            var config = UIButton.Configuration.plain()
            config.title = "See \(upNext.hiddenCount) more this week"
            config.baseForegroundColor = AppTheme.Color.primary
            config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0)
            config.titleLineBreakMode = .byWordWrapping
            let button = UIButton(configuration: config)
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            button.contentHorizontalAlignment = .leading
            button.accessibilityHint = "Opens Items for the next 7 days"
            button.addAction(UIAction { [weak self] _ in self?.onShowItems?(.nextWeek) }, for: .touchUpInside)
            upNextStack.addArrangedSubview(button)
        }
    }

    /// "Today" → "today"; "Fri, Dec 18" → "on Fri, Dec 18".
    private static func onPhrase(_ dayTitle: String) -> String {
        switch dayTitle {
        case "Today", "Tomorrow": return dayTitle.lowercased()
        default: return "on \(dayTitle)"
        }
    }

    private func makeRow(for item: Item, policy: ExpiryPolicy) -> ItemRowView {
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
        return row
    }

    @objc private func reviewExpiredTapped() {
        onShowItems?(.status(.expired))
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

/// The pinned "2 expired items · Review" row above Up Next.
private final class ReviewExpiredRow: UIControl {

    init(count: Int) {
        super.init(frame: .zero)
        let text = count == 1 ? "1 expired item" : "\(count) expired items"
        backgroundColor = AppTheme.Color.expiredSoft
        layer.cornerRadius = AppTheme.Metrics.chipCornerRadius + 2
        layer.cornerCurve = .continuous

        let icon = UIImageView(image: UIImage(systemName: "exclamationmark.circle.fill"))
        icon.tintColor = AppTheme.Color.expired
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
        icon.setContentHuggingPriority(.required, for: .horizontal)

        let label = UILabel()
        label.text = text
        label.font = AppTheme.Font.body()
        label.textColor = AppTheme.Color.textPrimary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0

        let review = UILabel()
        review.text = "Review"
        review.font = AppTheme.Font.body()
        review.textColor = AppTheme.Color.expired
        review.adjustsFontForContentSizeCategory = true
        review.setContentHuggingPriority(.required, for: .horizontal)
        review.setContentCompressionResistancePriority(.required, for: .horizontal)

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = AppTheme.Color.expired
        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .small)
        chevron.setContentHuggingPriority(.required, for: .horizontal)

        let stack = UIStackView(arrangedSubviews: [icon, label, review, chevron])
        stack.spacing = AppTheme.Spacing.sm
        stack.alignment = .center
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: AppTheme.Spacing.md),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -AppTheme.Spacing.md),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: AppTheme.Spacing.lg),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -AppTheme.Spacing.lg),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])

        // At accessibility sizes "Review" squeezes the count into a sliver;
        // the chevron and the hint already say the row opens something.
        let updateReview = { (row: ReviewExpiredRow) in
            review.isHidden = row.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        }
        updateReview(self)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (row: ReviewExpiredRow, _: UITraitCollection) in
            updateReview(row)
        }

        isAccessibilityElement = true
        accessibilityLabel = text
        accessibilityHint = "Shows expired items"
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1 }
    }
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
