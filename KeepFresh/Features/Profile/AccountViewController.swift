import UIKit

/// Account: an inset-grouped list in the style of Settings — a centred
/// header (initials avatar, name, email), an Account section whose Name
/// row opens Edit Profile, Sign Out on its own row, and Delete Account at
/// the bottom (required in-app by App Store rule 5.1.1(v)). A list instead of
/// a free-floating stack means it scrolls at large text sizes, rows follow
/// Dynamic Type, and the screen reads as an iOS account page rather than
/// a web one.
final class AccountViewController: UIViewController {

    var onSignOutTapped: (() -> Void)?
    var onEditProfileTapped: (() -> Void)?
    var onAccountDeleted: (() -> Void)?
    /// When set, Delete Account's confirmation offers to save a full
    /// backup first (the sheet's source view anchors the share sheet).
    var onExportDataFirst: ((UIView) -> Void)?

    private enum Section: Int, CaseIterable {
        case account
        case signOut
        case deleteAccount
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
        title = "Account"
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

    private func confirmDeleteAccount(from sourceView: UIView) {
        let alert = UIAlertController(
            title: ProfileViewModel.deleteAccountConfirmationTitle,
            message: ProfileViewModel.deleteAccountConfirmationMessage,
            preferredStyle: .actionSheet
        )
        if let onExportDataFirst {
            alert.addAction(UIAlertAction(title: "Export Data First", style: .default) { _ in
                onExportDataFirst(sourceView)
            })
        }
        alert.addAction(UIAlertAction(title: "Delete Account", style: .destructive) { [weak self] _ in
            self?.deleteAccount()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.popoverPresentationController?.sourceView = sourceView
        present(alert, animated: true)
    }

    private func deleteAccount() {
        Task { [weak self] in
            guard let self else { return }
            setDeletingAccount(true)
            do {
                try await viewModel.deleteAccount()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onAccountDeleted?()
            } catch {
                setDeletingAccount(false)
                presentDeleteAccountError(error)
            }
        }
    }

    /// While deleting, the row shows a spinner and the whole tab UI ignores
    /// touches, so the user can't edit items that are about to be wiped.
    private func setDeletingAccount(_ isDeleting: Bool) {
        (tabBarController?.view ?? view).isUserInteractionEnabled = !isDeleting
        tableView.reloadSections(IndexSet(integer: Section.deleteAccount.rawValue), with: .none)
        if isDeleting {
            UIAccessibility.post(notification: .announcement, argument: "Deleting account")
        }
    }

    private func presentDeleteAccountError(_ error: Error) {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        let message = (error as? AuthError)?.errorDescription ?? error.localizedDescription
        let alert = UIAlertController(title: "Couldn't Delete Account", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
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

extension AccountViewController: UITableViewDataSource {

    func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .account: accountRows.count
        case .signOut, .deleteAccount: 1
        case nil: 0
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.cellIdentifier, for: indexPath)
        cell.accessibilityIdentifier = nil
        cell.accessibilityTraits = []
        cell.accessibilityHint = nil
        cell.accessoryType = .none
        cell.accessoryView = nil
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
        case .deleteAccount:
            var content = UIListContentConfiguration.cell()
            content.textProperties.color = AppTheme.Color.expired
            content.textProperties.alignment = .center
            if viewModel.isDeletingAccount {
                content.text = "Deleting Account…"
                content.textProperties.color = AppTheme.Color.textSecondary
                let spinner = UIActivityIndicatorView(style: .medium)
                spinner.startAnimating()
                cell.accessoryView = spinner
                cell.selectionStyle = .none
            } else {
                content.text = "Delete Account"
            }
            cell.contentConfiguration = content
            cell.accessibilityTraits = .button
            cell.accessibilityIdentifier = "delete-account-button"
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
        guard Section(rawValue: section) == .deleteAccount else { return nil }
        return ProfileViewModel.deleteAccountFooter + "\n\n" + viewModel.versionText
    }
}

// MARK: - UITableViewDelegate

extension AccountViewController: UITableViewDelegate {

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
            // Edit Profile is a sheet, so Profile never gets viewWillAppear
            // when it closes; deselect now or the row stays highlighted
            // after Cancel.
            tableView.deselectRow(at: indexPath, animated: true)
            onEditProfileTapped?()
        case .signOut:
            tableView.deselectRow(at: indexPath, animated: true)
            let sourceView = tableView.cellForRow(at: indexPath) ?? tableView
            confirmSignOut(from: sourceView)
        case .deleteAccount:
            tableView.deselectRow(at: indexPath, animated: true)
            guard !viewModel.isDeletingAccount else { return }
            let sourceView = tableView.cellForRow(at: indexPath) ?? tableView
            confirmDeleteAccount(from: sourceView)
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
