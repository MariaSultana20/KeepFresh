import UIKit

/// Settings › Upcoming Reminders: every item with a currently-scheduled reminder,
/// soonest first, or the empty state when nothing is scheduled. Reads
/// `NotificationServiceProtocol.pendingReminders()` and resolves each
/// `itemID` against `ItemRepository` rather than keeping its own separate,
/// persisted notification-history log (deep-linking to the item and
/// "read/unread" state from implementation-plan.md §4 are cut along with
/// that log — see the accompanying commit message for the full scope
/// note). Refreshes on `viewWillAppear`, same as Home/Items, so scheduling
/// a reminder (Add/Edit) or deleting an item is reflected without extra
/// plumbing.
final class NotificationsViewController: UIViewController {

    var onItemSelected: ((Item) -> Void)?

    private let itemRepository: ItemRepository
    private let notificationService: NotificationServiceProtocol
    /// Daily summaries the user expanded; kept across refreshes.
    private var expandedReminderIDs: Set<String> = []

    private let emptyStateView = EmptyStateView(
        symbolName: "bell",
        title: "No reminders scheduled",
        actionTitle: nil
    )

    /// Full-screen container that centres `emptyStateView`; shown in place of
    /// the scrolling list when there are no reminders.
    private lazy var emptyContainer = emptyStateView.makeCenteredContainer()

    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let contentStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        return stack
    }()

    init(itemRepository: ItemRepository, notificationService: NotificationServiceProtocol) {
        self.itemRepository = itemRepository
        self.notificationService = notificationService
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Upcoming Reminders"
        view.backgroundColor = AppTheme.Color.background
        layout()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Task { await refresh() }
    }

    private func layout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        contentView.translatesAutoresizingMaskIntoConstraints = false
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        emptyContainer.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(scrollView)
        scrollView.addSubview(contentView)
        contentView.addSubview(contentStack)
        // Sits over the (empty) scroll area and fills the viewport so the
        // empty state centres in the middle of the screen.
        view.addSubview(emptyContainer)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyContainer.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            emptyContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            emptyContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            emptyContainer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            contentView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            contentView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            contentView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),

            contentStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            contentStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20),
            contentStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: AppTheme.Metrics.screenMargin),
            contentStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -AppTheme.Metrics.screenMargin),
        ])
    }

    @MainActor
    private func refresh() async {
        let reminders = await notificationService.pendingReminders()

        // Resolve each reminder's item. `nil` means the item was deleted
        // but its notification wasn't cancelled — skip silently, that's
        // expected. A thrown error is a genuine read failure — surface it
        // and bail rather than showing a partial list with no explanation.
        var rows: [(reminder: ScheduledReminder, items: [Item])] = []
        for reminder in reminders {
            do {
                var items: [Item] = []
                for itemID in reminder.itemIDs {
                    if let item = try await itemRepository.item(id: itemID) {
                        items.append(item)
                    }
                }
                if !items.isEmpty { rows.append((reminder, items)) }
            } catch {
                presentFetchError(error)
                return
            }
        }
        rows.sort { ($0.reminder.fireDate, $0.reminder.id) < ($1.reminder.fireDate, $1.reminder.id) }
        expandedReminderIDs.formIntersection(rows.map(\.reminder.id))

        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        emptyContainer.isHidden = !rows.isEmpty
        scrollView.isHidden = rows.isEmpty

        for row in rows {
            let reminderRow: ReminderRowView
            if row.reminder.id.hasPrefix(Self.summaryPrefix) {
                reminderRow = ReminderRowView(
                    summaryOf: row.items, fireDate: row.reminder.fireDate,
                    isExpanded: expandedReminderIDs.contains(row.reminder.id)
                ) { [weak self] expanded in
                    self?.setExpanded(expanded, reminderID: row.reminder.id)
                }
            } else {
                reminderRow = ReminderRowView(items: row.items, fireDate: row.reminder.fireDate)
            }
            reminderRow.itemRows.forEach { $0.addTarget(self, action: #selector(rowTapped(_:)), for: .touchUpInside) }
            contentStack.addArrangedSubview(reminderRow)
        }
    }

    private static let summaryPrefix = "summary."

    private func setExpanded(_ expanded: Bool, reminderID: String) {
        if expanded {
            expandedReminderIDs.insert(reminderID)
        } else {
            expandedReminderIDs.remove(reminderID)
        }
    }

    @objc private func rowTapped(_ sender: ItemRowView) {
        onItemSelected?(sender.item)
    }

    private func presentFetchError(_ error: Error) {
        let alert = UIAlertController(
            title: "Couldn't Load Reminders",
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

/// A reminder's fire date as a caption above the shared `ItemRowView`
/// (same row Items/Home use), so a reminder in this list still reads as
/// "this item" while adding the one piece of information Items' row
/// doesn't show: when the reminder actually fires. A daily summary shows
/// "3 items" under the caption and expands to the items' rows.
private final class ReminderRowView: UIView {
    private(set) var itemRows: [ItemRowView] = []

    private let stack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()
    private let itemsStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        return stack
    }()
    private var expandButton: UIButton?
    private var summaryCount = 0
    private var isExpanded = false
    private var onExpandedChange: ((Bool) -> Void)?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    /// One item's reminder (or a snooze).
    init(items: [Item], fireDate: Date) {
        super.init(frame: .zero)
        commonInit(caption: "Reminder \(Self.dateFormatter.string(from: fireDate))")
        addItemRows(items)
    }

    /// A daily summary: collapsed to a "3 items" button until expanded.
    init(summaryOf items: [Item], fireDate: Date, isExpanded: Bool, onExpandedChange: @escaping (Bool) -> Void) {
        super.init(frame: .zero)
        commonInit(caption: "Daily Summary \(Self.dateFormatter.string(from: fireDate))")
        summaryCount = items.count
        self.isExpanded = isExpanded
        self.onExpandedChange = onExpandedChange

        let button = UIButton(configuration: .gray())
        button.configuration?.imagePlacement = .trailing
        button.configuration?.imagePadding = AppTheme.Spacing.sm
        button.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
        button.contentHorizontalAlignment = .leading
        button.addTarget(self, action: #selector(toggle), for: .touchUpInside)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        expandButton = button
        stack.addArrangedSubview(button)
        stack.addArrangedSubview(itemsStack)
        addItemRows(items)
        applyExpanded()
    }

    private func commonInit(caption: String) {
        let captionLabel = UILabel()
        captionLabel.text = caption
        captionLabel.font = AppTheme.Font.caption()
        captionLabel.textColor = AppTheme.Color.textSecondary
        captionLabel.adjustsFontForContentSizeCategory = true
        captionLabel.numberOfLines = 0

        stack.addArrangedSubview(captionLabel)
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    private func addItemRows(_ items: [Item]) {
        itemRows = items.map { ItemRowView(item: $0) }
        let container = expandButton == nil ? stack : itemsStack
        itemRows.forEach(container.addArrangedSubview)
    }

    @objc private func toggle() {
        isExpanded.toggle()
        onExpandedChange?(isExpanded)
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) {
            self.applyExpanded()
            self.stack.layoutIfNeeded()
        }
    }

    private func applyExpanded() {
        itemsStack.isHidden = !isExpanded
        itemsStack.alpha = isExpanded ? 1 : 0
        expandButton?.configuration?.title = summaryCount == 1 ? "1 item" : "\(summaryCount) items"
        expandButton?.configuration?.image = UIImage(systemName: isExpanded ? "chevron.up" : "chevron.down")
        expandButton?.accessibilityValue = isExpanded ? "Expanded" : "Collapsed"
        expandButton?.accessibilityHint = isExpanded ? "Hides the items" : "Shows the items"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
