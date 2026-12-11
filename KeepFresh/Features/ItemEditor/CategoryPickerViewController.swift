import UIKit

/// Searchable category list pushed from the Item Editor's Category row.
/// Shows the presets ("Suggested") and the user's own categories, and
/// offers `+ Add "…"` when a search matches no existing name. The rules
/// for what shows live in `CategoryPickerViewModel`.
@MainActor
final class CategoryPickerViewController: UIViewController {

    /// Called with the chosen (or newly created) category.
    var onSelect: ((String) -> Void)?
    /// Focus the search field when the screen appears, so typing carries
    /// straight on from the Item Name field's Return key.
    var focusSearchOnAppear = false

    private enum Section: Hashable {
        case create, suggested, custom
    }

    private enum Row: Hashable {
        case create(String)
        case category(String)
    }

    private let viewModel: CategoryPickerViewModel
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let searchController = UISearchController(searchResultsController: nil)
    private var dataSource: DataSource!
    private var loadErrorMessage: String?
    private var hasFocusedSearch = false
    /// A choice made while search was active, handed back once the search
    /// controller has finished dismissing — popping during that transition
    /// is silently dropped by UIKit.
    private var pendingSelection: String?

    init(viewModel: CategoryPickerViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Category"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = AppTheme.Color.groupedBackground

        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchResultsUpdater = self
        searchController.delegate = self
        searchController.searchBar.delegate = self
        searchController.searchBar.placeholder = "Search or add a category"
        searchController.searchBar.autocapitalizationType = .words
        searchController.searchBar.searchTextField.accessibilityIdentifier = "category-search-field"
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.delegate = self
        tableView.keyboardDismissMode = .onDrag
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.accessibilityIdentifier = "category-picker-table"
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        configureDataSource()
        applySnapshot(animated: false)

        Task {
            do {
                try await viewModel.load()
            } catch {
                // Presets still work; say why "Your Categories" is missing.
                loadErrorMessage = "Couldn't load your categories. You can still pick or add one."
            }
            applySnapshot(animated: false)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // After the push finishes: activating search mid-transition is
        // ignored by UIKit.
        guard focusSearchOnAppear, !hasFocusedSearch else { return }
        hasFocusedSearch = true
        searchController.isActive = true
        DispatchQueue.main.async { [weak self] in
            self?.searchController.searchBar.searchTextField.becomeFirstResponder()
        }
    }

    // MARK: Data

    private func configureDataSource() {
        dataSource = DataSource(tableView: tableView) { [weak self] tableView, indexPath, row in
            let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
            var content = UIListContentConfiguration.cell()
            content.imageProperties.maximumSize = CGSize(width: 28, height: 28)
            content.imageProperties.reservedLayoutSize = CGSize(width: 28, height: 28)
            switch row {
            case .create(let name):
                content.text = "Add \u{201C}\(name)\u{201D}"
                content.textProperties.color = AppTheme.Color.primary
                content.image = UIImage(systemName: "plus.circle.fill")
                content.imageProperties.tintColor = AppTheme.Color.primary
                cell.accessoryType = .none
                cell.accessibilityIdentifier = "category-create-row"
            case .category(let name):
                content.text = name
                content.image = CategoryIcon.image(for: name)
                content.imageProperties.tintColor = AppTheme.Color.textSecondary
                let selected = self?.viewModel.isSelected(name) ?? false
                cell.accessoryType = selected ? .checkmark : .none
                cell.accessibilityTraits = selected ? [.button, .selected] : .button
                cell.accessibilityIdentifier = "category-row-\(name)"
            }
            cell.contentConfiguration = content
            return cell
        }
        dataSource.defaultRowAnimation = .fade
    }

    private var currentQuery: String {
        searchController.searchBar.text ?? ""
    }

    private func applySnapshot(animated: Bool = true) {
        let results = viewModel.results(for: currentQuery)
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        if let create = results.createOption {
            snapshot.appendSections([.create])
            snapshot.appendItems([.create(create)], toSection: .create)
        }
        if !results.suggested.isEmpty {
            snapshot.appendSections([.suggested])
            snapshot.appendItems(results.suggested.map(Row.category), toSection: .suggested)
        }
        if !results.custom.isEmpty {
            snapshot.appendSections([.custom])
            snapshot.appendItems(results.custom.map(Row.category), toSection: .custom)
        }
        // Checkmarks depend on more than identity; reconfigure in place.
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.footerForLastSection = loadErrorMessage
        dataSource.apply(snapshot, animatingDifferences: animated)
    }

    private func select(_ row: Row) {
        let name: String
        switch row {
        case .create(let value), .category(let value): name = value
        }
        if searchController.isActive {
            pendingSelection = name
            searchController.isActive = false
        } else {
            onSelect?(name)
        }
    }

    /// Section titles (and the load-error footer) come from the data
    /// source, which is where UITableView asks for them.
    private final class DataSource: UITableViewDiffableDataSource<Section, Row> {
        var footerForLastSection: String?

        override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
            switch sectionIdentifier(for: section) {
            case .suggested: return "Suggested"
            case .custom: return "Your Categories"
            case .create, .none: return nil
            }
        }

        override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
            section == snapshot().numberOfSections - 1 ? footerForLastSection : nil
        }
    }
}

extension CategoryPickerViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let row = dataSource.itemIdentifier(for: indexPath) else { return }
        select(row)
    }
}

extension CategoryPickerViewController: UISearchControllerDelegate {
    func didDismissSearchController(_ searchController: UISearchController) {
        guard let name = pendingSelection else { return }
        pendingSelection = nil
        onSelect?(name)
    }
}

extension CategoryPickerViewController: UISearchResultsUpdating, UISearchBarDelegate {
    func updateSearchResults(for searchController: UISearchController) {
        applySnapshot()
    }

    /// Search/Return picks the obvious answer: the only match, or the new
    /// category when nothing matches. Otherwise it just hides the keyboard
    /// so the user can choose from the list.
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let results = viewModel.results(for: currentQuery)
        let existing = results.suggested + results.custom
        if existing.count == 1 {
            select(.category(existing[0]))
        } else if existing.isEmpty, let create = results.createOption {
            select(.create(create))
        } else {
            searchBar.resignFirstResponder()
        }
    }
}
