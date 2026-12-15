import UIKit

/// Profile: an inset-grouped list in the style of Settings — a centred
/// header (initials avatar, name, email), an Account section whose Name
/// row opens Edit Profile, and Sign Out on its own row. A list instead of
/// a free-floating stack means it scrolls at large text sizes, rows follow
/// Dynamic Type, and the screen reads as an iOS account page rather than
/// a web one.
final class ProfileViewController: UIViewController {

    var onSignOutTapped: (() -> Void)?
    var onEditProfileTapped: (() -> Void)?

    private enum Section: Int, CaseIterable {
        case account
        case signOut
    }

    private enum AccountRow {
        case name
        case email
    }

    private static let cellIdentifier = "ProfileCell"

    private let viewModel: ProfileViewModel
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let headerView = ProfileHeaderView()

    private var accountRows: [AccountRow] {
        viewModel.email == nil ? [.name] : [.name, .email]
    }

    init(viewModel: ProfileViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    /// Convenience for previews/screenshot routes that only have a user.
    convenience init(user: AuthUser) {
        self.init(viewModel: ProfileViewModel(user: user))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Profile"
        view.backgroundColor = AppTheme.Color.groupedBackground
        configureTableView()
        headerView.configure(with: viewModel)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let selected = tableView.indexPathForSelectedRow {
            tableView.deselectRow(at: selected, animated: animated)
        }
    }

    private func configureTableView() {
        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = AppTheme.Color.groupedBackground
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: Self.cellIdentifier)
        tableView.sectionHeaderHeight = UITableView.automaticDimension
        tableView.estimatedSectionHeaderHeight = 180
        tableView.sectionFooterHeight = UITableView.automaticDimension
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    /// Called by the coordinator after Edit Profile saves successfully, so
    /// this screen reflects the change immediately rather than requiring a
    /// re-fetch or a fresh sign-in.
    func update(user: AuthUser) {
        viewModel.update(user: user)
        guard isViewLoaded else { return }
        headerView.configure(with: viewModel)
        tableView.reloadData()
    }

    private func confirmSignOut(from sourceView: UIView) {
        // Sessions persist across launches, so a mistaken tap here costs a
        // real re-authentication. Confirm first, like Settings does.
        let alert = UIAlertController(
            title: "Sign Out?",
            message: "You'll need to sign in again to use KeepFresh.",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: "Sign Out", style: .destructive) { [weak self] _ in
            self?.onSignOutTapped?()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.popoverPresentationController?.sourceView = sourceView
        present(alert, animated: true)
    }
}

// MARK: - UITableViewDataSource

extension ProfileViewController: UITableViewDataSource {

    func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .account: accountRows.count
        case .signOut: 1
        case nil: 0
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.cellIdentifier, for: indexPath)
        cell.accessibilityIdentifier = nil
        cell.accessibilityTraits = []
        cell.accessibilityHint = nil
        cell.accessoryType = .none
        cell.selectionStyle = .default

        switch Section(rawValue: indexPath.section) {
        case .account:
            configureAccountCell(cell, row: accountRows[indexPath.row])
        case .signOut:
            var content = UIListContentConfiguration.cell()
            content.text = "Sign Out"
            content.textProperties.color = AppTheme.Color.expired
            content.textProperties.alignment = .center
            cell.contentConfiguration = content
            cell.accessibilityTraits = .button
            cell.accessibilityIdentifier = "sign-out-button"
        case nil:
            break
        }
        return cell
    }

    private func configureAccountCell(_ cell: UITableViewCell, row: AccountRow) {
        var content = UIListContentConfiguration.valueCell()
        switch row {
        case .name:
            content.text = "Name"
            if let name = viewModel.nameRowValue {
                content.secondaryText = name
            } else {
                content.secondaryText = "Add your name"
                content.secondaryTextProperties.color = AppTheme.Color.primary
            }
            cell.accessoryType = .disclosureIndicator
            cell.accessibilityIdentifier = "edit-profile-button"
            cell.accessibilityHint = "Edits your display name."
        case .email:
            content.text = "Email"
            content.secondaryText = viewModel.email
            cell.selectionStyle = .none
        }
        cell.contentConfiguration = content
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        Section(rawValue: section) == .signOut ? viewModel.versionText : nil
    }
}

// MARK: - UITableViewDelegate

extension ProfileViewController: UITableViewDelegate {

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        Section(rawValue: section) == .account ? headerView : nil
    }

    func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? {
        if Section(rawValue: indexPath.section) == .account, accountRows[indexPath.row] == .email {
            return nil
        }
        return indexPath
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        switch Section(rawValue: indexPath.section) {
        case .account:
            onEditProfileTapped?()
        case .signOut:
            tableView.deselectRow(at: indexPath, animated: true)
            let sourceView = tableView.cellForRow(at: indexPath) ?? tableView
            confirmSignOut(from: sourceView)
        case nil:
            break
        }
    }
}

// MARK: - Header

/// Centred avatar + name + email above the Account section. One
/// accessibility element so VoiceOver reads "Maria, maria@example.com"
/// in a single stop instead of three.
private final class ProfileHeaderView: UITableViewHeaderFooterView {

    private static let avatarSize: CGFloat = 72

    private let avatarView: UIView = {
        let view = UIView()
        view.backgroundColor = AppTheme.Color.softTint(AppTheme.Color.primary)
        view.layer.cornerRadius = ProfileHeaderView.avatarSize / 2
        view.layer.cornerCurve = .circular
        return view
    }()

    private let initialsLabel: UILabel = {
        let label = UILabel()
        // Fixed size on purpose: the letters sit inside a fixed circle, and
        // the name below already scales with Dynamic Type.
        label.font = .systemFont(ofSize: 28, weight: .semibold)
        label.textColor = AppTheme.Color.primary
        label.textAlignment = .center
        return label
    }()

    private let glyphView: UIImageView = {
        let imageView = UIImageView(image: UIImage(systemName: "person.fill"))
        imageView.tintColor = AppTheme.Color.primary
        imageView.contentMode = .scaleAspectFit
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 30, weight: .medium)
        return imageView
    }()

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.title()
        label.textColor = AppTheme.Color.textPrimary
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.accessibilityIdentifier = "profile-name-label"
        return label
    }()

    private let subtitleLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.body()
        label.textColor = AppTheme.Color.textSecondary
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        // One line that shrinks rather than breaking an address mid-word;
        // the Email row below always shows it in full at any text size.
        label.numberOfLines = 1
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        label.accessibilityIdentifier = "profile-email-label"
        return label
    }()

    init() {
        super.init(reuseIdentifier: nil)

        [initialsLabel, glyphView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            avatarView.addSubview($0)
            NSLayoutConstraint.activate([
                $0.centerXAnchor.constraint(equalTo: avatarView.centerXAnchor),
                $0.centerYAnchor.constraint(equalTo: avatarView.centerYAnchor),
            ])
        }
        initialsLabel.widthAnchor.constraint(lessThanOrEqualTo: avatarView.widthAnchor, constant: -8).isActive = true
        initialsLabel.adjustsFontSizeToFitWidth = true
        initialsLabel.minimumScaleFactor = 0.6

        let stack = UIStackView(arrangedSubviews: [avatarView, titleLabel, subtitleLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = AppTheme.Spacing.xs
        stack.setCustomSpacing(AppTheme.Spacing.md, after: avatarView)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            avatarView.widthAnchor.constraint(equalToConstant: Self.avatarSize),
            avatarView.heightAnchor.constraint(equalToConstant: Self.avatarSize),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: AppTheme.Spacing.sm),
            stack.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
        ])
        // Below required so the table's first sizing pass (before it knows
        // the real width) can't produce a conflict log.
        let bottom = stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -AppTheme.Spacing.xl)
        bottom.priority = .init(999)
        bottom.isActive = true

        isAccessibilityElement = true
        accessibilityTraits = .header
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @MainActor
    func configure(with viewModel: ProfileViewModel) {
        let initials = viewModel.initials
        initialsLabel.text = initials
        initialsLabel.isHidden = initials.isEmpty
        glyphView.isHidden = !initials.isEmpty

        titleLabel.text = viewModel.headerTitle
        subtitleLabel.text = viewModel.headerSubtitle
        subtitleLabel.isHidden = viewModel.headerSubtitle == nil
        accessibilityLabel = viewModel.headerAccessibilityLabel
    }
}
