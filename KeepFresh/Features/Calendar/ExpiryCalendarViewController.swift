import UIKit

/// Month calendar with a dot under every day something expires (tinted by
/// the most urgent item, larger for 3+ items) and the selected day's items
/// listed below it.
@MainActor
final class ExpiryCalendarViewController: UIViewController {

    var onItemSelected: ((Item) -> Void)?

    private let viewModel: ExpiryCalendarViewModel

    private let scrollView = UIScrollView()
    private lazy var calendarView: UICalendarView = {
        let view = UICalendarView()
        view.calendar = viewModel.calendar
        view.locale = viewModel.calendar.locale ?? .current
        view.fontDesign = .rounded
        view.tintColor = AppTheme.Color.primary
        view.wantsDateDecorations = true
        view.delegate = self
        return view
    }()
    private lazy var selection = UICalendarSelectionSingleDate(delegate: self)

    private let dayTitleLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.headline()
        label.textColor = AppTheme.Color.textPrimary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.accessibilityTraits = .header
        return label
    }()

    private let itemsStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = AppTheme.Spacing.md
        return stack
    }()

    private let emptyStateView = EmptyStateView(
        symbolName: "calendar", title: ExpiryCalendarViewModel.emptyTitle
    )

    init(viewModel: ExpiryCalendarViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Calendar"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = AppTheme.Color.background
        layout()

        calendarView.selectionBehavior = selection
        renderDay()

        NotificationCenter.default.addObserver(
            self, selector: #selector(itemsDidChange), name: .itemsDidChange, object: nil
        )
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Task { await refresh() }
    }

    private func layout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)

        let contentStack = UIStackView(arrangedSubviews: [calendarView, dayTitleLabel, itemsStack, emptyStateView])
        contentStack.axis = .vertical
        contentStack.spacing = AppTheme.Spacing.md
        contentStack.setCustomSpacing(AppTheme.Spacing.lg, after: calendarView)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        let margin = AppTheme.Metrics.screenMargin
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: AppTheme.Spacing.sm),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -AppTheme.Spacing.xxl),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: margin),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -margin),
        ])
    }

    @objc private func itemsDidChange() {
        guard viewIfLoaded?.window != nil else { return }
        Task { await refresh() }
    }

    private func refresh() async {
        do {
            let changedDays = try await viewModel.load()
            calendarView.availableDateRange = viewModel.dateRange
            // Set after the range: a selection made before the calendar has
            // its range and window is silently dropped.
            selection.setSelected(viewModel.components(for: viewModel.selectedDay), animated: false)
            calendarView.reloadDecorations(
                forDateComponents: changedDays.map(viewModel.components(for:)), animated: true
            )
            renderDay()
        } catch {
            let alert = UIAlertController(
                title: "Couldn't Load Items", message: error.localizedDescription, preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }

    private func renderDay() {
        dayTitleLabel.text = viewModel.selectedDayTitle
        itemsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let items = viewModel.itemsOnSelectedDay
        let policy = viewModel.policy
        for item in items {
            let row = ItemRowView(item: item, policy: policy)
            row.addTarget(self, action: #selector(rowTapped(_:)), for: .touchUpInside)
            itemsStack.addArrangedSubview(row)
        }
        itemsStack.isHidden = items.isEmpty
        emptyStateView.isHidden = !items.isEmpty
    }

    @objc private func rowTapped(_ sender: ItemRowView) {
        onItemSelected?(sender.item)
    }
}

extension ExpiryCalendarViewController: UICalendarViewDelegate {
    func calendarView(_ calendarView: UICalendarView, decorationFor dateComponents: DateComponents) -> UICalendarView.Decoration? {
        guard let decoration = viewModel.decoration(for: dateComponents) else { return nil }
        return .default(color: decoration.status.color, size: decoration.size == .large ? .large : .medium)
    }
}

extension ExpiryCalendarViewController: UICalendarSelectionSingleDateDelegate {
    func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate dateComponents: DateComponents?) {
        // Single-date selection can't be cleared by tapping; nil would only
        // come from code. Keep the previous day in that case.
        guard let dateComponents, let date = viewModel.date(from: dateComponents) else { return }
        viewModel.select(date)
        renderDay()
        UIAccessibility.post(notification: .layoutChanged, argument: dayTitleLabel)
    }
}
