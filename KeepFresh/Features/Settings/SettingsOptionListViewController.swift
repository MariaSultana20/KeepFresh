import UIKit

/// A "pick one" list like the ones in the iPhone Settings app: tapping a row
/// moves the checkmark and saves right away (no Save button), and Back
/// returns to Settings. Used for every single-choice setting.
@MainActor
final class SettingsOptionListViewController: UITableViewController {

    /// The picked row's index. The owner saves it and calls `update(list:)`.
    var onSelect: ((Int) -> Void)?

    private var list: SettingsViewModel.OptionList
    private static let cellID = "option"

    init(list: SettingsViewModel.OptionList) {
        self.list = list
        super.init(style: .insetGrouped)
        title = list.title
        navigationItem.largeTitleDisplayMode = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: Self.cellID)
        tableView.accessibilityIdentifier = "settings-option-list"
    }

    func update(list: SettingsViewModel.OptionList) {
        self.list = list
        guard isViewLoaded else { return }
        tableView.reloadData()
    }

    // MARK: Data source

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        list.options.count
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        list.footer
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.cellID, for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = list.options[indexPath.row]
        cell.contentConfiguration = content
        let isSelected = indexPath.row == list.selectedIndex
        cell.accessoryType = isSelected ? .checkmark : .none
        cell.tintColor = AppTheme.Color.primary
        cell.accessibilityTraits = isSelected ? [.button, .selected] : .button
        cell.accessibilityIdentifier = "settings-option-\(indexPath.row)"
        return cell
    }

    // MARK: Delegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row != list.selectedIndex else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        onSelect?(indexPath.row)
    }
}
