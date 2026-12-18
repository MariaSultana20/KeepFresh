import UIKit

/// The Settings tab: an inset-grouped list laid out like the iPhone Settings
/// app, starting with the account card. Renders `SettingsViewModel.sections`
/// and forwards row taps to `SettingsCoordinator`, which owns navigation.
final class SettingsViewController: UIViewController {

    /// A row was tapped; the coordinator decides what it opens.
    var onRowSelected: ((SettingsViewModel.RowID, _ sourceView: UIView) -> Void)?

    private static let valueCellIdentifier = "SettingsValueCell"

    let viewModel: SettingsViewModel
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var sections: [SettingsViewModel.Section] = []
    private var observation: Task<Void, Never>?

    init(viewModel: SettingsViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        navigationController?.navigationBar.prefersLargeTitles = true
        view.backgroundColor = AppTheme.Color.groupedBackground
        configureTableView()
        sections = viewModel.sections
        viewModel.onStateChange = { [weak self] in self?.reload() }
        viewModel.onError = { [weak self] title, message in self?.presentAlert(title: title, message: message) }
        observeSettings()
        // Tiles are drawn at a size that follows the text size; redraw them
        // when it changes.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.tableView.reloadData()
        }
        // Coming back from the Settings app is the usual way permission changes.
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshPermission),
            name: UIApplication.didBecomeActiveNotification, object: nil
        )
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let selected = tableView.indexPathForSelectedRow {
            tableView.deselectRow(at: selected, animated: animated)
        }
        refreshPermission()
    }

    @objc private func refreshPermission() {
        Task { await viewModel.refreshPermission() }
    }

    private func configureTableView() {
        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = AppTheme.Color.groupedBackground
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: Self.valueCellIdentifier)
        tableView.register(SettingsAccountCell.self, forCellReuseIdentifier: SettingsAccountCell.reuseIdentifier)
        tableView.accessibilityIdentifier = "settings-table"
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    /// Any settings change (from this screen or elsewhere) re-renders.
    private func observeSettings() {
        observation = Task { [weak self] in
            guard let stream = self?.viewModel.settingsChanges() else { return }
            for await _ in stream {
                self?.reload()
            }
        }
    }

    func reload() {
        guard isViewLoaded else { return }
        let selected = tableView.indexPathForSelectedRow
        let old = sections
        sections = viewModel.sections
        if Self.sameLayout(old, sections) {
            // Same rows, headers and footers: refresh cells in place so an
            // open time picker isn't torn down mid-edit.
            tableView.reconfigureRows(at: tableView.indexPathsForVisibleRows ?? [])
            return
        }
        tableView.reloadData()
        if let selected, selected.section < sections.count, selected.row < sections[selected.section].rows.count {
            tableView.selectRow(at: selected, animated: false, scrollPosition: .none)
        }
    }

    private static func sameLayout(_ a: [SettingsViewModel.Section], _ b: [SettingsViewModel.Section]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { lhs, rhs in
            lhs.id == rhs.id && lhs.header == rhs.header && lhs.footer == rhs.footer
                && lhs.rows.map(\.id) == rhs.rows.map(\.id)
        }
    }

    // MARK: Reminder time

    private func timePicker(reusing existing: UIView?) -> UIDatePicker {
        let picker = existing as? UIDatePicker ?? {
            let picker = UIDatePicker()
            picker.datePickerMode = .time
            picker.preferredDatePickerStyle = .compact
            picker.minuteInterval = 15
            picker.accessibilityLabel = "Reminder Time"
            picker.accessibilityIdentifier = "settings-reminder-time-picker"
            picker.addTarget(self, action: #selector(reminderTimeChanged(_:)), for: .valueChanged)
            return picker
        }()
        let time = viewModel.reminderTime
        if let date = Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: Date()),
           picker.date != date {
            picker.setDate(date, animated: false)
        }
        // An accessory view keeps the frame it's given. Measure the compact
        // pill (`sizeToFit` measures against the current, wider bounds), or
        // the picker reserves ~216pt and wraps "Reminder Time".
        picker.frame.size = picker.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        return picker
    }

    @objc private func reminderTimeChanged(_ picker: UIDatePicker) {
        let components = Calendar.current.dateComponents([.hour, .minute], from: picker.date)
        viewModel.setReminderTime(hour: components.hour ?? 9, minute: components.minute ?? 0)
    }

    func update(user: AuthUser) {
        viewModel.update(user: user)
        reload()
    }

    deinit {
        observation?.cancel()
    }

    // MARK: Delete All Items

    private func confirmDeleteAllItems(from sourceView: UIView) {
        let alert = UIAlertController(
            title: SettingsViewModel.deleteAllConfirmationTitle,
            message: SettingsViewModel.deleteAllConfirmationMessage,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Delete All", style: .destructive) { [weak self] _ in
            self?.deleteAllItems()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    private func deleteAllItems() {
        Task { [weak self] in
            guard let self else { return }
            // Block the whole tab bar so the user can't edit an item that's
            // about to disappear.
            let blockingView = tabBarController?.view ?? view
            blockingView?.isUserInteractionEnabled = false
            UIAccessibility.post(notification: .announcement, argument: "Deleting items")
            defer { blockingView?.isUserInteractionEnabled = true }
            do {
                let count = try await viewModel.deleteAllItems()
                if count == 0 {
                    presentAlert(title: SettingsViewModel.nothingToDeleteMessage, message: nil)
                } else {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    UIAccessibility.post(
                        notification: .announcement,
                        argument: count == 1 ? "Deleted 1 item" : "Deleted \(count) items"
                    )
                }
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                presentAlert(title: "Couldn't Delete Items", message: error.localizedDescription)
            }
        }
    }

    private func presentAlert(title: String, message: String?) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    /// Trailing ↗ for rows that open another app or a web page. Decorative:
    /// VoiceOver already says "link".
    private static func leavesAppAccessory() -> UIImageView {
        let configuration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
            .applying(UIImage.SymbolConfiguration(weight: .semibold))
        let imageView = UIImageView(image: UIImage(systemName: "arrow.up.forward", withConfiguration: configuration))
        imageView.tintColor = AppTheme.Color.textSecondary
        imageView.adjustsImageSizeForAccessibilityContentSizeCategory = true
        imageView.isAccessibilityElement = false
        imageView.sizeToFit()
        return imageView
    }

    private func row(at indexPath: IndexPath) -> SettingsViewModel.Row {
        sections[indexPath.section].rows[indexPath.row]
    }
}

extension SettingsViewController: UITableViewDataSource {
    func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].rows.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].header
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        sections[section].footer
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = row(at: indexPath)
        if row.kind == .account {
            let cell = tableView.dequeueReusableCell(
                withIdentifier: SettingsAccountCell.reuseIdentifier, for: indexPath
            ) as! SettingsAccountCell
            cell.configure(
                initials: viewModel.accountInitials,
                title: viewModel.accountTitle,
                subtitle: viewModel.accountSubtitle,
                accessibilityLabel: viewModel.accountAccessibilityLabel
            )
            return cell
        }

        let cell = tableView.dequeueReusableCell(withIdentifier: Self.valueCellIdentifier, for: indexPath)
        var content = UIListContentConfiguration.valueCell()
        content.text = row.title
        content.secondaryText = row.value
        if let icon = row.icon {
            // Every tiled row reserves the same width so titles line up.
            let side = IconTileRenderer.side(for: tableView.traitCollection)
            // A busy row keeps its tile so nothing shifts; dimming it says
            // the row can't be tapped right now.
            content.image = IconTileRenderer.image(
                symbol: icon.symbol, color: AppTheme.Color.iconTile(icon.tint), side: side,
                dimmed: row.kind == .busy
            )
            content.imageProperties.reservedLayoutSize = CGSize(width: side, height: side)
            content.imageProperties.maximumSize = CGSize(width: side, height: side)
            content.imageToTextPadding = 12
        }
        let previousAccessory = cell.accessoryView
        cell.accessoryType = .none
        cell.accessoryView = nil
        cell.selectionStyle = .default
        cell.accessibilityTraits = []

        switch row.kind {
        case .navigation:
            cell.accessoryType = .disclosureIndicator
        case .link:
            // Label-colored text plus ↗: the tap leaves KeepFresh. Green text
            // stays reserved for actions that happen here.
            cell.accessoryView = Self.leavesAppAccessory()
            cell.accessibilityTraits = .link
        case .action:
            content.textProperties.color = AppTheme.Color.primary
            cell.accessibilityTraits = .button
        case .info:
            cell.selectionStyle = .none
        case .destructive:
            content.textProperties.color = AppTheme.Color.expired
            cell.accessibilityTraits = .button
        case .busy:
            content.textProperties.color = AppTheme.Color.textSecondary
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            cell.accessoryView = spinner
            cell.selectionStyle = .none
        case .time:
            cell.selectionStyle = .none
            content.secondaryTextProperties.color = AppTheme.Color.textSecondary
            cell.accessoryView = timePicker(reusing: previousAccessory)
        case .account:
            break
        }
        cell.contentConfiguration = content
        cell.accessibilityIdentifier = "settings-row-\(row.id)"
        return cell
    }
}

extension SettingsViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? {
        switch row(at: indexPath).kind {
        case .info, .busy, .time: nil
        default: indexPath
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let row = row(at: indexPath)
        // Rows that push keep their highlight until the pop (deselected in
        // viewWillAppear); everything else clears straight away.
        // Notifications looks like a navigation row but asks for permission
        // or leaves the app, so it doesn't stay highlighted either.
        if (row.kind != .navigation && row.kind != .account) || row.id == .notifications {
            tableView.deselectRow(at: indexPath, animated: true)
        }
        let sourceView = tableView.cellForRow(at: indexPath) ?? tableView
        if row.id == .deleteAllItems {
            confirmDeleteAllItems(from: sourceView)
            return
        }
        onRowSelected?(row.id, sourceView)
    }
}
