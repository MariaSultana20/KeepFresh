import SwiftUI
import UIKit

/// Home: the greeting as a large title, then an Overview | Progress switch
/// pinned under it.
///
/// Overview: a stock health card (a stacked status bar whose legend opens
/// Items filtered to that status), a week strip of the next seven days,
/// and Up Next — expired items pinned as one "Review" row, then the next
/// items to expire grouped by day (or one day's items, when a day is
/// picked in the strip).
///
/// Progress: Insights, a month of what was used versus thrown away; the
/// switch's chip shows this month's "% used".
///
/// Each side has its own scroll view, so each keeps its scroll position
/// and the large title follows whichever is showing. Everything reloads
/// when the screen appears, when items change, and when the day changes.
final class HomeViewController: UIViewController {

    typealias Section = HomeSectionSwitch.Section

    var onAddItemTapped: (() -> Void)?
    var onItemSelected: ((Item) -> Void)?
    /// Opens the Expiry Calendar.
    var onCalendarTapped: (() -> Void)?
    /// Opens History, narrowed to a day when one was tapped in Progress'
    /// activity calendar.
    var onShowHistory: ((Date?) -> Void)?
    /// Progress' "Change Reminder": opens the default reminder setting.
    var onChangeReminder: (() -> Void)?
    /// Opens the Items tab narrowed to a status or dates.
    var onShowItems: ((ItemsFilter) -> Void)?

    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    private let expiryPolicy: ExpiryPolicyProvider
    /// Fed the events Home fetches, so Progress never fetches or alerts
    /// on its own.
    private let insightsViewModel: InsightsViewModel

    /// Guards the first-load spinner so it shows once on initial appearance,
    /// not on every `viewWillAppear` refresh (which would flash on each
    /// return to the tab).
    private var hasLoadedOnce = false
    /// The last fetch, so picking a day re-renders without refetching.
    private var items: [Item] = []
    private var events: [ItemEvent] = []
    /// The day picked in the week strip; cleared when Home reappears.
    private var selectedDay: Date?
    /// The side on screen. Kept across pushes and sheets; back to Overview
    /// when the user leaves for another tab. Not saved.
    private(set) var selectedSection: Section = .overview

    private let scrollView = HomeViewController.makeScrollView()
    private let progressScrollView = HomeViewController.makeScrollView()

    private static func makeScrollView() -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = true
        return scrollView
    }

    private let sectionSwitch: HomeSectionSwitch = {
        let control = HomeSectionSwitch()
        control.translatesAutoresizingMaskIntoConstraints = false
        return control
    }()

    /// Holds the switch under the navigation bar, styled so the two read as
    /// one header. iOS 26: clear, with the bar's scroll edge effect
    /// extended behind it. Earlier: opaque like the bar, with the hairline
    /// the bar would draw.
    private lazy var switchBar: UIView = {
        let bar = UIView()
        if #available(iOS 26, *) {
            bar.backgroundColor = .clear
            let interaction = UIScrollEdgeElementContainerInteraction()
            interaction.edge = .top
            bar.addInteraction(interaction)
            scrollEdgeInteraction = interaction
        } else {
            bar.backgroundColor = AppTheme.Color.background
        }
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(sectionSwitch)
        bar.addSubview(switchBarHairline)
        let margin = AppTheme.Metrics.screenMargin
        NSLayoutConstraint.activate([
            sectionSwitch.topAnchor.constraint(equalTo: bar.topAnchor),
            sectionSwitch.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -AppTheme.Spacing.xs),
            sectionSwitch.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: margin),
            sectionSwitch.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -margin),
            switchBarHairline.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            switchBarHairline.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            switchBarHairline.topAnchor.constraint(equalTo: bar.bottomAnchor),
            hairlineHeight,
        ])
        return bar
    }()

    /// The iOS 26 `UIScrollEdgeElementContainerInteraction` on `switchBar`.
    private var scrollEdgeInteraction: AnyObject?

    /// One pixel; set from the screen scale once on screen.
    private lazy var hairlineHeight = switchBarHairline.heightAnchor.constraint(equalToConstant: 1)

    /// Shown once content scrolls under the header.
    private let switchBarHairline: UIView = {
        let hairline = UIView()
        hairline.backgroundColor = .separator
        hairline.alpha = 0
        hairline.translatesAutoresizingMaskIntoConstraints = false
        return hairline
    }()

    private let loadingIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .large)
        indicator.hidesWhenStopped = true
        indicator.translatesAutoresizingMaskIntoConstraints = false
        return indicator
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

    /// Insights, without its own scroll view, in `progressScrollView`.
    private lazy var insightsContent = HostedSwiftUIView(InsightsContent(
        viewModel: insightsViewModel,
        onSelectDay: { [weak self] day in self?.onShowHistory?(day) },
        onChangeReminder: { [weak self] in self?.onChangeReminder?() },
        onShowHistory: { [weak self] in self?.onShowHistory?(nil) }
    ))

    /// The pinned Review row, day captions and item rows, rebuilt on every
    /// render.
    private let upNextStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 10
        return stack
    }()

    /// Shown in place of the switch and both sides when there are no items
    /// and nothing was ever marked Used or Thrown Away.
    private let noItemsView = EmptyStateView(
        symbolName: "shippingbox",
        title: "No items yet",
        message: "Add a product to start tracking when it expires.",
        actionTitle: "Add an item"
    )

    /// Holds `noItemsView` so it can be centred below the title.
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
    /// scroll area so the empty state centres below the title. Not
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
        itemRepository: ItemRepository,
        eventRepository: ItemEventRepository = InMemoryItemEventRepository(),
        consumptionActions: ItemConsumptionActions? = nil,
        expiryPolicy: @escaping ExpiryPolicyProvider = { .default }
    ) {
        self.consumptionActions = consumptionActions
        self.itemRepository = itemRepository
        self.eventRepository = eventRepository
        self.expiryPolicy = expiryPolicy
        insightsViewModel = InsightsViewModel(repository: eventRepository)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.Color.background
        configureNavigationBar()
        layout()
        sectionSwitch.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.select(self.sectionSwitch.selectedSection, animated: true)
        }, for: .valueChanged)
        select(.overview, animated: false)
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

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Another tab was picked (not a push or a sheet): come back to Overview.
        if let tabBarController, tabBarController.selectedViewController !== navigationController {
            select(.overview, animated: false)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        hairlineHeight.constant = 1 / max(view.traitCollection.displayScale, 1)
        // The scroll views run full-screen under the bars; the switch bar's
        // height is added to the safe area so content starts below it and
        // the large title collapses as usual.
        let height = switchBar.isHidden ? 0 : switchBar.systemLayoutSizeFitting(
            CGSize(width: view.bounds.width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        if additionalSafeAreaInsets.top != height {
            additionalSafeAreaInsets.top = height
        }
    }

    /// Shows a side. Programmatic: the switch sends no `.valueChanged`.
    func select(_ section: Section, animated: Bool) {
        let isSwitching = section != selectedSection
        selectedSection = section
        if isSwitching {
            // The other side starts at its top, under the full large title.
            // UIKit can't collapse the title for a scroll view that is
            // already scrolled when it takes over, which leaves the bar
            // tall and empty.
            let incoming = visibleScrollView
            incoming.setContentOffset(CGPoint(x: 0, y: -incoming.adjustedContentInset.top), animated: false)
        }
        sectionSwitch.setSelectedSection(section, animated: animated)
        let showsProgress = section == .progress
        scrollView.isHidden = showsProgress || !hasLoadedOnce
        progressScrollView.isHidden = !showsProgress || !hasLoadedOnce
        // A tap on the status bar scrolls only the side on screen.
        scrollView.scrollsToTop = !showsProgress
        progressScrollView.scrollsToTop = showsProgress
        // The large title collapses and expands with the side on screen.
        setContentScrollView(visibleScrollView, for: .top)
        if #available(iOS 26, *) {
            (scrollEdgeInteraction as? UIScrollEdgeElementContainerInteraction)?.scrollView = visibleScrollView
        }
        updateHairline()
        if animated {
            UIAccessibility.post(notification: .layoutChanged, argument: nil)
        }
    }

    private var visibleScrollView: UIScrollView {
        selectedSection == .progress ? progressScrollView : scrollView
    }

    private func updateHairline() {
        // iOS 26 bars draw no hairline; the edge effect marks the edge.
        if #available(iOS 26, *) { return }
        let scrollView = visibleScrollView
        let isScrolled = scrollView.contentOffset.y + scrollView.adjustedContentInset.top > 0.5
        switchBarHairline.alpha = isScrolled && !switchBar.isHidden ? 1 : 0
    }

    /// Large title for the greeting. Before iOS 26, the bar is opaque and
    /// without its own hairline, which `switchBar` draws below the switch.
    private func configureNavigationBar() {
        navigationController?.navigationBar.prefersLargeTitles = true
        navigationItem.largeTitleDisplayMode = .always
        // `navigationItem.title`, not `title`, which would rename the tab.
        navigationItem.title = HomeGreeting.text(for: HomeGreeting.now())
        navigationItem.backButtonTitle = "Home"
        if #available(iOS 26, *) { return }
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = AppTheme.Color.background
        appearance.shadowColor = .clear
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactAppearance = appearance
        navigationItem.compactScrollEdgeAppearance = appearance
    }

    private func layout() {
        noItemsView.onActionTapped = { [weak self] in self?.onAddItemTapped?() }

        stockHealthCard.attach(to: self)
        weekStrip.attach(to: self)
        insightsContent.attach(to: self)
        let contentStack = UIStackView(arrangedSubviews: [
            stockHealthCard.view, weekHeader, weekStrip.view, upNextStack, emptyStateContainer,
        ])
        contentStack.axis = .vertical
        contentStack.spacing = AppTheme.Spacing.xl
        contentStack.setCustomSpacing(AppTheme.Spacing.xxl, after: stockHealthCard.view)
        contentStack.setCustomSpacing(AppTheme.Spacing.md, after: weekHeader)
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        let progressView = insightsContent.view
        progressView.translatesAutoresizingMaskIntoConstraints = false

        // Scrollable so nothing clips at large Dynamic Type.
        view.addSubview(scrollView)
        scrollView.addSubview(contentStack)
        view.addSubview(progressScrollView)
        progressScrollView.addSubview(progressView)
        view.addSubview(switchBar)
        view.addSubview(loadingIndicator)
        scrollView.delegate = self
        progressScrollView.delegate = self

        let margin = AppTheme.Metrics.screenMargin
        NSLayoutConstraint.activate([
            // Sits in the band `viewDidLayoutSubviews` adds to the safe area.
            switchBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            switchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            switchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            progressScrollView.topAnchor.constraint(equalTo: view.topAnchor),
            progressScrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressScrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressScrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            // InsightsContent pads itself to the screen margins.
            progressView.leadingAnchor.constraint(equalTo: progressScrollView.frameLayoutGuide.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: progressScrollView.frameLayoutGuide.trailingAnchor),
            progressView.topAnchor.constraint(equalTo: progressScrollView.contentLayoutGuide.topAnchor),
            progressView.bottomAnchor.constraint(equalTo: progressScrollView.contentLayoutGuide.bottomAnchor),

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
        insightsContent.didAttach(to: self)
    }

    @MainActor
    private func refresh() async {
        // Each appearance, foreground return and day change, so it follows the clock.
        navigationItem.title = HomeGreeting.text(for: HomeGreeting.now())
        if !hasLoadedOnce {
            loadingIndicator.startAnimating()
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
        let isFirstLoad = !hasLoadedOnce
        hasLoadedOnce = true
        if isFirstLoad {
            // Reveals the side on screen.
            select(selectedSection, animated: false)
        }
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
        insightsViewModel.apply(events: events)
        sectionSwitch.badge = HomeProgressBadge(events: events, stats: stats)
        let upNext = HomeUpNext(items: items, selectedDay: selectedDay, stats: stats)
        weekStrip.update(makeWeekStrip(days: upNext.strip, selectedDay: upNext.selectedDay))

        for view in [stockHealthCard.view, weekHeader, weekStrip.view] {
            view.isHidden = !hasItems
        }
        // With history but no items, Up Next shows its own empty state and
        // Progress has something to show; with neither, there is nothing to
        // switch to, so one screen-wide empty state in place of both.
        let isEmpty = !hasItems && !hasEvents
        upNextStack.isHidden = isEmpty
        emptyStateContainer.isHidden = !isEmpty
        emptyStateBottomConstraint.isActive = isEmpty
        if switchBar.isHidden != isEmpty {
            switchBar.isHidden = isEmpty
            view.setNeedsLayout()
        }
        if isEmpty, selectedSection != .overview {
            select(.overview, animated: false)
        }
        renderUpNext(upNext)
    }

    private func makeStockHealthCard(_ health: StockHealth) -> StockHealthCard {
        StockHealthCard(health: health) { [weak self] status in
            self?.onShowItems?(.status(status))
        }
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

extension HomeViewController: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === visibleScrollView else { return }
        updateHairline()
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
