import MessageUI
import SafariServices
import UIKit
import UniformTypeIdentifiers

/// Owns the Settings tab's navigation stack: the Settings list, the Account
/// screen it pushes, the Edit Profile sheet and the About links.
@MainActor
final class SettingsCoordinator: NSObject {

    /// Bubbled up to AppCoordinator.
    var onSignOut: (() -> Void)?
    var onUserUpdated: ((AuthUser) -> Void)?
    /// The account is gone; AppCoordinator returns to sign-in.
    var onAccountDeleted: (() -> Void)?
    /// Builds Item Details for a tap in Upcoming Reminders. AppCoordinator
    /// owns the actions that screen needs, so it supplies the screen.
    var makeItemDetails: ((Item) -> UIViewController?)?
    /// A backup was imported; AppCoordinator re-plans every reminder.
    var onDataImported: (() -> Void)?

    private let navigationController: UINavigationController
    private let authService: AuthServiceProtocol
    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    private let shoppingListRepository: ShoppingListRepository?
    private let notificationService: NotificationServiceProtocol
    private let settingsStore: SettingsStore
    private let permissionProvider: NotificationPermissionProvider
    private let config: AppConfig
    private let productImageService: ProductImageServiceProtocol?
    private let toastPresenter: ToastPresenter?
    private var user: AuthUser

    private weak var settingsViewController: SettingsViewController?
    /// Held so a successful Edit Profile save can refresh Account in place.
    private weak var accountViewController: AccountViewController?

    init(
        navigationController: UINavigationController,
        user: AuthUser,
        authService: AuthServiceProtocol,
        itemRepository: ItemRepository,
        eventRepository: ItemEventRepository,
        notificationService: NotificationServiceProtocol,
        settingsStore: SettingsStore,
        shoppingListRepository: ShoppingListRepository? = nil,
        productImageService: ProductImageServiceProtocol? = nil,
        toastPresenter: ToastPresenter? = nil,
        permissionProvider: NotificationPermissionProvider = SystemNotificationPermissionProvider(),
        config: AppConfig = .current
    ) {
        self.permissionProvider = permissionProvider
        self.navigationController = navigationController
        self.user = user
        self.authService = authService
        self.itemRepository = itemRepository
        self.eventRepository = eventRepository
        self.shoppingListRepository = shoppingListRepository
        self.productImageService = productImageService
        self.toastPresenter = toastPresenter
        self.notificationService = notificationService
        self.settingsStore = settingsStore
        self.config = config
    }

    func start() {
        navigationController.tabBarItem = UITabBarItem(
            title: "Settings",
            image: UIImage(systemName: "gearshape"),
            selectedImage: UIImage(systemName: "gearshape.fill")
        )
        navigationController.tabBarItem.tag = 4

        let viewModel = SettingsViewModel(
            user: user, settingsStore: settingsStore, itemRepository: itemRepository,
            notificationService: notificationService, permissionProvider: permissionProvider, config: config
        )
        let settingsViewController = SettingsViewController(viewModel: viewModel)
        settingsViewController.onRowSelected = { [weak self] row, sourceView in
            self?.handle(row, from: sourceView)
        }
        self.settingsViewController = settingsViewController
        navigationController.setViewControllers([settingsViewController], animated: false)
    }

    /// Opens Settings › Default Reminder from elsewhere in the app, on top
    /// of the Settings list.
    func showDefaultReminder() {
        guard let settingsViewController else { return }
        navigationController.popToViewController(settingsViewController, animated: false)
        showOptionList(for: .defaultReminder)
    }

    private func handleNotificationsRow() {
        guard let viewModel = settingsViewController?.viewModel else { return }
        switch viewModel.notificationsAction {
        case .requestPermission:
            Task { await viewModel.requestNotificationPermission() }
        case .openSystemSettings:
            guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
            UIApplication.shared.open(url)
        }
    }

    private func showOptionList(for row: SettingsViewModel.RowID) {
        guard let viewModel = settingsViewController?.viewModel,
              let list = viewModel.optionList(for: row) else { return }
        let picker = SettingsOptionListViewController(list: list)
        picker.onSelect = { [weak viewModel, weak picker] index in
            viewModel?.selectOption(at: index, for: row)
            // Re-read so the checkmark reflects what was actually saved.
            if let updated = viewModel?.optionList(for: row) { picker?.update(list: updated) }
        }
        navigationController.pushViewController(picker, animated: true)
    }

    private func handle(_ row: SettingsViewModel.RowID, from sourceView: UIView) {
        switch row {
        case .account:
            showAccount()
        case .privacyPolicy:
            guard let url = config.privacyPolicyURL else { return }
            let safari = SFSafariViewController(url: url)
            safari.preferredControlTintColor = AppTheme.Color.primary
            navigationController.present(safari, animated: true)
        case .contactSupport:
            showContactSupport()
        case .rateApp:
            guard let url = config.writeReviewURL else { return }
            UIApplication.shared.open(url)
        case .notifications:
            handleNotificationsRow()
        case .upcomingReminders:
            showUpcomingReminders()
        case .history:
            navigationController.pushViewController(
                HistoryViewController(viewModel: HistoryViewModel(repository: eventRepository)), animated: true
            )
        case .exportData:
            showExportOptions(from: sourceView)
        case .importBackup:
            showBackupPicker()
        case .defaultReminder, .defaultUnit, .appearance, .expiringSoon, .reminderStyle:
            showOptionList(for: row)
        case .version, .deleteAllItems, .reminderTime:
            // Version is read-only; Reminder Time is an inline picker; Delete
            // All confirms and runs on the Settings screen itself.
            break
        }
    }

    /// What reminders are scheduled next. Used to be its own tab; it is
    /// checked rarely, so it lives with the other reminder settings.
    private func showUpcomingReminders() {
        let reminders = NotificationsViewController(
            itemRepository: itemRepository, notificationService: notificationService
        )
        reminders.navigationItem.largeTitleDisplayMode = .never
        reminders.onItemSelected = { [weak self] item in
            guard let self, let details = makeItemDetails?(item) ?? nil else { return }
            navigationController.pushViewController(details, animated: true)
        }
        navigationController.pushViewController(reminders, animated: true)
    }

    // MARK: Export

    private var exportService: DataExportService {
        DataExportService(
            itemRepository: itemRepository, eventRepository: eventRepository,
            shoppingListRepository: shoppingListRepository, settingsStore: settingsStore
        )
    }

    private func showExportOptions(from sourceView: UIView) {
        let sheet = UIAlertController(
            title: "Export Data",
            message: "A backup holds everything and can be restored in KeepFresh on any iPhone. "
                + "Spreadsheet files open in Numbers, Excel or Google Sheets.",
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: "Full Backup", style: .default) { [weak self] _ in
            self?.exportBackup(from: sourceView)
        })
        sheet.addAction(UIAlertAction(title: "Items (CSV)", style: .default) { [weak self] _ in
            self?.export(from: sourceView) { try await $0.exportItemsCSV() }
        })
        sheet.addAction(UIAlertAction(title: "History (CSV)", style: .default) { [weak self] _ in
            self?.export(from: sourceView) { try await $0.exportHistoryCSV() }
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = sourceView
        navigationController.present(sheet, animated: true)
    }

    /// Writes the file, then hands it to the share sheet (AirDrop, Mail,
    /// Save to Files). The temporary copy is removed once the sheet closes.
    private func export(from sourceView: UIView, _ makeFile: @escaping (DataExportService) async throws -> URL) {
        let service = exportService
        Task {
            do {
                let url = try await makeFile(service)
                let share = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                share.completionWithItemsHandler = { _, _, _, _ in service.discard(url) }
                share.popoverPresentationController?.sourceView = sourceView
                navigationController.present(share, animated: true)
            } catch {
                showError(title: "Couldn't Export", error: error)
            }
        }
    }

    /// Asks about photos only when there are some, and says what they cost.
    private func exportBackup(from sourceView: UIView) {
        let service = exportService
        Task {
            let backup: Backup
            do {
                backup = try await service.makeBackup()
            } catch {
                showError(title: "Couldn't Export", error: error)
                return
            }
            guard backup.userPhotoBytes > 0 else {
                export(from: sourceView) { try await $0.exportBackup(backup, includingPhotos: false) }
                return
            }
            let size = ByteCountFormatter.string(fromByteCount: Int64(backup.userPhotoBytes), countStyle: .file)
            let alert = UIAlertController(
                title: "Include Your Photos?",
                message: "Photos you took make the backup about \(size) larger.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "Include Photos", style: .default) { [weak self] _ in
                self?.export(from: sourceView) { try await $0.exportBackup(backup, includingPhotos: true) }
            })
            alert.addAction(UIAlertAction(title: "Without Photos", style: .default) { [weak self] _ in
                self?.export(from: sourceView) { try await $0.exportBackup(backup, includingPhotos: false) }
            })
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.preferredAction = alert.actions.first
            navigationController.present(alert, animated: true)
        }
    }

    // MARK: Import

    private func showBackupPicker() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [BackupCoder.contentType], asCopy: true)
        picker.delegate = self
        navigationController.present(picker, animated: true)
    }

    /// Reads a backup file and asks how to bring it in. Also the way in
    /// for a backup opened from Files, Mail or AirDrop.
    func importBackup(from url: URL) {
        guard let settingsViewController, settingsViewController.viewModel.isImporting == false else { return }
        navigationController.popToViewController(settingsViewController, animated: false)
        Task {
            do {
                let backup = try await Self.readBackup(at: url)
                confirmImport(of: backup)
            } catch {
                showError(title: "Couldn't Open Backup", error: error)
            }
        }
    }

    /// Off the main actor: a backup with photos can be large.
    nonisolated private static func readBackup(at url: URL) async throws -> Backup {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
            // iOS copies a file opened from another app into Documents/Inbox;
            // once read, that copy is just clutter.
            if url.deletingLastPathComponent().lastPathComponent == "Inbox" {
                try? FileManager.default.removeItem(at: url)
            }
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BackupError.notABackup
        }
        return try await BackupCoder.decode(data)
    }

    private func confirmImport(of backup: Backup) {
        let alert = UIAlertController(
            title: "Import Backup?",
            message: Self.describe(backup) + "\n\nMerge adds what's in the backup and keeps everything on this iPhone. "
                + "Replace All makes this iPhone match the backup.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Merge", style: .default) { [weak self] _ in
            self?.runImport(backup, mode: .merge)
        })
        alert.addAction(UIAlertAction(title: "Replace All…", style: .destructive) { [weak self] _ in
            self?.confirmReplace(with: backup)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.preferredAction = alert.actions.first
        presentFromTop(alert)
    }

    private func confirmReplace(with backup: Backup) {
        let alert = UIAlertController(
            title: "Replace Everything?",
            message: "Items, history, the shopping list and settings on this iPhone will be replaced by the backup. "
                + "This can't be undone.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Replace All", style: .destructive) { [weak self] _ in
            self?.runImport(backup, mode: .replace)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        presentFromTop(alert)
    }

    private func runImport(_ backup: Backup, mode: BackupImporter.Mode) {
        guard let viewModel = settingsViewController?.viewModel else { return }
        let importer = BackupImporter(
            itemRepository: itemRepository, eventRepository: eventRepository,
            shoppingListRepository: shoppingListRepository, settingsStore: settingsStore,
            productImageService: productImageService
        )
        viewModel.isImporting = true
        Task {
            defer { viewModel.isImporting = false }
            do {
                let result = try await importer.importBackup(backup, mode: mode)
                onDataImported?()
                if let toastPresenter {
                    toastPresenter.show(message: result.summary)
                } else {
                    let alert = UIAlertController(title: result.summary, message: nil, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    presentFromTop(alert)
                }
            } catch {
                onDataImported?()
                showError(title: "Import Didn't Finish", error: error)
            }
        }
    }

    /// "Backup from Dec 16, 2026 · 42 items · 120 history entries · 8 shopping items".
    static func describe(_ backup: Backup) -> String {
        func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
        return [
            "Backup from \(backup.exportedAt.formatted(date: .abbreviated, time: .omitted))",
            count(backup.items.count, "item", "items"),
            count(backup.events.count, "history entry", "history entries"),
            count(backup.shoppingList.count, "shopping item", "shopping items"),
        ].joined(separator: " · ")
    }

    /// Presents over whatever is on screen (a share sheet may still be up).
    private func presentFromTop(_ viewController: UIViewController) {
        var top: UIViewController = navigationController
        while let presented = top.presentedViewController, !presented.isBeingDismissed { top = presented }
        top.present(viewController, animated: true)
    }

    private func showError(title: String, error: Error) {
        let alert = UIAlertController(title: title, message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        presentFromTop(alert)
    }

    // MARK: Account

    private func showAccount() {
        let accountDeletionService = AccountDeletionService(
            authService: authService,
            itemRepository: itemRepository,
            notificationService: notificationService,
            settingsStore: settingsStore,
            eventRepository: eventRepository,
            shoppingListRepository: shoppingListRepository
        )
        let accountViewController = AccountViewController(
            viewModel: ProfileViewModel(user: user, accountDeletionService: accountDeletionService)
        )
        accountViewController.navigationItem.largeTitleDisplayMode = .never
        accountViewController.onSignOutTapped = { [weak self] in
            self?.onSignOut?()
        }
        accountViewController.onEditProfileTapped = { [weak self] in
            self?.showEditProfile()
        }
        accountViewController.onAccountDeleted = { [weak self] in
            self?.onAccountDeleted?()
        }
        // Last chance to keep a copy: the full backup, then back here to
        // delete (or not).
        accountViewController.onExportDataFirst = { [weak self] sourceView in
            self?.exportBackup(from: sourceView)
        }
        self.accountViewController = accountViewController
        navigationController.pushViewController(accountViewController, animated: true)
    }

    /// Edit Profile is a sheet with Cancel/Save, like the Item Editor: a
    /// short task that ends, rather than a place to navigate to.
    private func showEditProfile() {
        let viewModel = EditProfileViewModel(authService: authService, user: user)
        viewModel.onSaved = { [weak self] updatedUser in
            guard let self else { return }
            user = updatedUser
            accountViewController?.update(user: updatedUser)
            settingsViewController?.update(user: updatedUser)
            onUserUpdated?(updatedUser)
            navigationController.dismiss(animated: true)
        }
        let editProfileViewController = EditProfileViewController(viewModel: viewModel)
        editProfileViewController.onCancel = { [weak self] in
            self?.navigationController.dismiss(animated: true)
        }
        let sheet = UINavigationController(rootViewController: editProfileViewController)
        sheet.modalPresentationStyle = .pageSheet
        navigationController.present(sheet, animated: true)
    }

    // MARK: Contact Support

    private func showContactSupport() {
        guard let viewModel = settingsViewController?.viewModel, let email = config.supportEmail else { return }
        let systemVersion = UIDevice.current.systemVersion
        if MFMailComposeViewController.canSendMail() {
            let mail = MFMailComposeViewController()
            mail.mailComposeDelegate = self
            mail.setToRecipients([email])
            mail.setSubject(viewModel.supportEmailSubject)
            mail.setMessageBody(viewModel.supportEmailBody(systemVersion: systemVersion), isHTML: false)
            navigationController.present(mail, animated: true)
        } else if let url = viewModel.supportMailtoURL(systemVersion: systemVersion) {
            // No Mail account: hand off to whichever mail app is the default.
            UIApplication.shared.open(url)
        }
    }
}

extension SettingsCoordinator: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        importBackup(from: url)
    }
}

extension SettingsCoordinator: MFMailComposeViewControllerDelegate {
    nonisolated func mailComposeController(
        _ controller: MFMailComposeViewController,
        didFinishWith result: MFMailComposeResult,
        error: Error?
    ) {
        Task { @MainActor in
            controller.dismiss(animated: true)
        }
    }
}
