import UIKit

/// Settings › Data › History. An inset-grouped list, one section per month;
/// swipe a row to delete that record.
final class HistoryViewController: UIViewController {

    private let viewModel: HistoryViewModel
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Date, HistoryViewModel.Row>!
    private let feedbackGenerator = UINotificationFeedbackGenerator()

    private let loadingIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .large)
        indicator.hidesWhenStopped = true
        indicator.translatesAutoresizingMaskIntoConstraints = false
        return indicator
    }()

    private lazy var emptyStateView = EmptyStateView(
        symbolName: "clock.arrow.circlepath",
        title: viewModel.emptyStateTitle,
        message: viewModel.emptyStateMessage
    )
    private lazy var emptyBackground = emptyStateView.makeCenteredContainer()

    init(viewModel: HistoryViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = viewModel.title
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = AppTheme.Color.groupedBackground
        configureCollectionView()
        configureDataSource()
        view.addSubview(loadingIndicator)
        NSLayoutConstraint.activate([
            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Task { await load() }
    }

    private func configureCollectionView() {
        var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        config.backgroundColor = .clear
        config.headerMode = .supplementary
        config.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let row = self?.dataSource.itemIdentifier(for: indexPath) else { return nil }
            let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, completion in
                self?.delete(row, completion: completion)
            }
            delete.image = UIImage(systemName: "trash")
            return UISwipeActionsConfiguration(actions: [delete])
        }
        collectionView = UICollectionView(
            frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config)
        )
        collectionView.backgroundColor = .clear
        collectionView.allowsSelection = false
        collectionView.accessibilityIdentifier = "history.list"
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
        let cellRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, HistoryViewModel.Row> {
            [weak self] cell, _, row in
            var content = UIListContentConfiguration.subtitleCell()
            content.text = row.title
            content.textProperties.font = AppTheme.Font.headline()
            content.secondaryText = row.subtitle
            content.secondaryTextProperties.font = AppTheme.Font.caption()
            content.secondaryTextProperties.color = AppTheme.Color.textSecondary
            content.image = UIImage(systemName: row.kind == .used ? "checkmark.circle.fill" : "trash.slash.fill")
            content.imageProperties.tintColor = row.kind == .used ? AppTheme.Color.primary : AppTheme.Color.expiringSoon
            content.imageProperties.reservedLayoutSize = CGSize(width: 28, height: 0)
            cell.contentConfiguration = content
            cell.accessibilityLabel = row.accessibilityLabel
            cell.accessibilityCustomActions = [
                UIAccessibilityCustomAction(name: "Delete") { _ in
                    self?.delete(row) { _ in }
                    return true
                },
            ]
        }
        let headerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            var content = UIListContentConfiguration.groupedHeader()
            content.text = self?.viewModel.sections[safe: indexPath.section]?.title
            header.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, row in
            collectionView.dequeueConfiguredReusableCell(using: cellRegistration, for: indexPath, item: row)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }
    }

    // MARK: Data

    @MainActor
    private func load() async {
        if !viewModel.hasLoaded { loadingIndicator.startAnimating() }
        do {
            try await viewModel.load()
            render(animated: false)
        } catch {
            presentError(title: "Couldn't Load History", error)
        }
        loadingIndicator.stopAnimating()
    }

    private func render(animated: Bool) {
        var snapshot = NSDiffableDataSourceSnapshot<Date, HistoryViewModel.Row>()
        for section in viewModel.sections {
            snapshot.appendSections([section.id])
            snapshot.appendItems(section.rows, toSection: section.id)
        }
        collectionView.backgroundView = viewModel.isEmpty ? emptyBackground : nil
        dataSource.apply(snapshot, animatingDifferences: animated)
    }

    private func delete(_ row: HistoryViewModel.Row, completion: @escaping (Bool) -> Void) {
        Task { @MainActor in
            do {
                try await viewModel.delete(id: row.id)
                feedbackGenerator.notificationOccurred(.success)
                completion(true)
                render(animated: true)
            } catch {
                feedbackGenerator.notificationOccurred(.error)
                completion(false)
                presentError(title: "Couldn't Delete", error)
            }
        }
    }

    private func presentError(title: String, _ error: Error) {
        let alert = UIAlertController(title: title, message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
