import XCTest
import UIKit
@testable import KeepFresh

@MainActor
final class SettingsViewModelTests: XCTestCase {

    private let user = AuthUser(id: "u1", email: "aisha@example.com", displayName: "Aisha Rahman")
    private let info: [String: Any] = ["CFBundleShortVersionString": "1.2", "CFBundleVersion": "34"]

    private func makeViewModel(
        config: AppConfig = AppConfig(),
        store: SettingsStore? = nil,
        repository: ItemRepository = InMemoryItemRepository(),
        notifications: NotificationServiceProtocol? = nil,
        permission: NotificationPermissionProvider = FakeNotificationPermissionProvider()
    ) -> SettingsViewModel {
        SettingsViewModel(
            user: user, settingsStore: store ?? InMemorySettingsStore(),
            itemRepository: repository, notificationService: notifications ?? InMemoryNotificationService(),
            permissionProvider: permission, config: config, infoDictionary: info
        )
    }

    private func rowIDs(_ viewModel: SettingsViewModel) -> [[SettingsViewModel.RowID]] {
        viewModel.sections.map { $0.rows.map(\.id) }
    }

    func test_remindersSection_endsWithUpcomingReminders() {
        let reminders = makeViewModel().sections.first { $0.id == .reminders }
        XCTAssertEqual(reminders?.rows.map(\.id), [.notifications, .reminderTime, .reminderStyle, .upcomingReminders])
        XCTAssertEqual(reminders?.rows.last?.kind, .navigation)
    }

    func test_accountCardComesFirst() {
        let viewModel = makeViewModel()

        XCTAssertEqual(viewModel.sections.first?.id, .account)
        XCTAssertEqual(viewModel.accountTitle, "Aisha Rahman")
        XCTAssertEqual(viewModel.accountSubtitle, "aisha@example.com")
        XCTAssertEqual(viewModel.accountInitials, "AR")
        XCTAssertEqual(viewModel.accountAccessibilityLabel, "Aisha Rahman, aisha@example.com, Account")
    }

    func test_aboutSection_withoutConfig_showsOnlyVersion() {
        let about = makeViewModel().sections.last

        XCTAssertEqual(about?.id, .about)
        XCTAssertEqual(about?.rows.map(\.id), [.version])
        XCTAssertEqual(about?.rows.first?.value, "1.2 (34)")
    }

    func test_aboutSection_withConfig_showsEveryLink() {
        let config = AppConfig(
            privacyPolicyURL: URL(string: "https://example.com/privacy"),
            supportEmail: "help@example.com",
            appStoreID: "123"
        )
        let about = makeViewModel(config: config).sections.last

        XCTAssertEqual(about?.rows.map(\.id), [.version, .privacyPolicy, .contactSupport, .rateApp])
        XCTAssertEqual(config.writeReviewURL?.absoluteString, "itms-apps://itunes.apple.com/app/id123?action=write-review")
    }

    func test_versionText_withoutBuild() {
        let viewModel = SettingsViewModel(
            user: user, settingsStore: InMemorySettingsStore(),
            itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(),
            permissionProvider: FakeNotificationPermissionProvider(),
            infoDictionary: ["CFBundleShortVersionString": "2.0"]
        )
        XCTAssertEqual(viewModel.versionText, "2.0")
    }

    func test_supportMailto_includesVersionAndIOS() throws {
        let viewModel = makeViewModel(config: AppConfig(supportEmail: "help@example.com"))

        let url = try XCTUnwrap(viewModel.supportMailtoURL(systemVersion: "18.2"))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))

        XCTAssertEqual(components.scheme, "mailto")
        XCTAssertEqual(components.path, "help@example.com")
        let body = components.queryItems?.first { $0.name == "body" }?.value ?? ""
        XCTAssertTrue(body.contains("KeepFresh 1.2 (34)"))
        XCTAssertTrue(body.contains("iOS 18.2"))
    }

    func test_updateUser_refreshesAccountCard() {
        let viewModel = makeViewModel()
        viewModel.update(user: AuthUser(id: "u1", email: "aisha@example.com", displayName: "Aisha"))

        XCTAssertEqual(viewModel.accountTitle, "Aisha")
        XCTAssertEqual(viewModel.accountInitials, "A")
    }

    // MARK: Delete All Items

    private func makeItem(_ name: String) -> Item {
        Item(name: name, category: "Dairy", expiryDate: Date().addingTimeInterval(10 * 86_400), reminderDaysBefore: 1)
    }

    func test_dataSection_hasHistoryExportAndImport() {
        let data = makeViewModel().sections.first { $0.id == .data }
        XCTAssertEqual(data?.rows.map(\.id), [.history, .exportData, .importBackup])
        XCTAssertEqual(data?.rows.map(\.kind), [.navigation, .action, .action])
    }

    func test_deleteAll_isAloneInItsOwnSectionAfterData() {
        let sections = makeViewModel().sections
        let dataIndex = sections.firstIndex { $0.id == .data }
        let dangerIndex = sections.firstIndex { $0.id == .dangerZone }

        XCTAssertEqual(dangerIndex, dataIndex.map { $0 + 1 })
        let danger = dangerIndex.map { sections[$0] }
        XCTAssertEqual(danger?.rows.map(\.id), [.deleteAllItems])
        XCTAssertEqual(danger?.rows.first?.kind, .destructive)
        XCTAssertNil(danger?.header)
        XCTAssertNotNil(danger?.footer)
    }

    func test_deleteAllItems_removesItemsAndReminders() async throws {
        let items = [makeItem("Milk"), makeItem("Yogurt")]
        let repository = InMemoryItemRepository(seedItems: items)
        let notifications = InMemoryNotificationService()
        notifications.preload(items)
        let viewModel = makeViewModel(repository: repository, notifications: notifications)

        let deleted = try await viewModel.deleteAllItems()

        XCTAssertEqual(deleted, 2)
        let remaining = try await repository.fetchAll()
        XCTAssertTrue(remaining.isEmpty)
        XCTAssertTrue(notifications.scheduled.isEmpty)
        XCTAssertFalse(viewModel.isDeletingAllItems)
    }

    func test_deleteAllItems_whenEmpty_returnsZero() async throws {
        let deleted = try await makeViewModel().deleteAllItems()
        XCTAssertEqual(deleted, 0)
    }

    // MARK: Defaults for new items

    func test_itemsSection_showsCurrentDefaults() {
        var settings = AppSettings()
        settings.defaultReminderDaysBefore = 1
        settings.defaultUnit = .gram
        let items = makeViewModel(store: InMemorySettingsStore(settings: settings)).sections.first { $0.id == .items }
        XCTAssertEqual(items?.rows.map(\.value), ["1 Day Before", "Grams (g)"])
    }

    func test_selectOption_savesDefaultReminder() {
        let store = InMemorySettingsStore()
        let viewModel = makeViewModel(store: store)
        let index = AppSettings.defaultReminderOptions.firstIndex(of: 0)!

        viewModel.selectOption(at: index, for: .defaultReminder)

        XCTAssertEqual(store.settings.defaultReminderDaysBefore, 0)
        XCTAssertEqual(viewModel.optionList(for: .defaultReminder)?.selectedIndex, index)
    }

    func test_selectOption_savesDefaultUnit() {
        let store = InMemorySettingsStore()
        let viewModel = makeViewModel(store: store)
        let index = Item.Unit.allCases.firstIndex(of: .liter)!

        viewModel.selectOption(at: index, for: .defaultUnit)

        XCTAssertEqual(store.settings.defaultUnit, .liter)
    }

    func test_selectOption_ignoresOutOfRangeIndex() {
        let store = InMemorySettingsStore()
        makeViewModel(store: store).selectOption(at: 99, for: .defaultUnit)
        XCTAssertEqual(store.settings, AppSettings())
    }

    func test_reminderTitles() {
        XCTAssertEqual(SettingsViewModel.reminderTitle(daysBefore: 0), "On the Day")
        XCTAssertEqual(SettingsViewModel.reminderTitle(daysBefore: 1), "1 Day Before")
        XCTAssertEqual(SettingsViewModel.reminderTitle(daysBefore: 14), "14 Days Before")
    }

    // MARK: Reminder time

    func test_setReminderTime_savesAndReschedulesEveryItem() async {
        let store = InMemorySettingsStore()
        let notifications = InMemoryNotificationService()
        let repository = InMemoryItemRepository(seedItems: [makeItem("Milk"), makeItem("Eggs")])
        let viewModel = makeViewModel(store: store, repository: repository, notifications: notifications)

        viewModel.setReminderTime(hour: 18, minute: 15)
        XCTAssertTrue(viewModel.isResyncingReminders)
        await viewModel.waitForReminderResync()

        XCTAssertEqual(store.settings.reminderTime, ReminderTime(hour: 18, minute: 15))
        XCTAssertEqual(notifications.syncCallCount, 1, "One sync plans every item")
        let pending = await notifications.pendingReminders()
        XCTAssertEqual(pending.count, 2)
        for reminder in pending {
            let time = Calendar.current.dateComponents([.hour, .minute], from: reminder.fireDate)
            XCTAssertEqual(time.hour, 18)
            XCTAssertEqual(time.minute, 15)
        }
        XCTAssertFalse(viewModel.isResyncingReminders)
    }

    func test_setReminderTime_sameTime_doesNothing() async {
        let notifications = InMemoryNotificationService()
        let viewModel = makeViewModel(repository: InMemoryItemRepository(seedItems: [makeItem("Milk")]), notifications: notifications)

        viewModel.setReminderTime(hour: 9, minute: 0)
        await viewModel.waitForReminderResync()

        XCTAssertEqual(notifications.syncCallCount, 0)
        XCTAssertFalse(viewModel.isResyncingReminders)
    }

    // MARK: Notification permission

    private func notificationsRow(_ viewModel: SettingsViewModel) -> SettingsViewModel.Row? {
        viewModel.sections.flatMap(\.rows).first { $0.id == .notifications }
    }

    func test_permission_showsStatusAfterRefresh() async {
        let viewModel = makeViewModel(permission: FakeNotificationPermissionProvider(current: .on))
        XCTAssertNil(notificationsRow(viewModel)?.value)

        await viewModel.refreshPermission()

        XCTAssertEqual(notificationsRow(viewModel)?.value, "On")
        XCTAssertEqual(viewModel.notificationsAction, .openSystemSettings)
    }

    func test_permission_notSetUp_requestsOnTap() async {
        let provider = FakeNotificationPermissionProvider(current: .notSetUp, grantsOnRequest: true)
        let viewModel = makeViewModel(permission: provider)
        await viewModel.refreshPermission()
        XCTAssertEqual(notificationsRow(viewModel)?.value, "Turn On")
        XCTAssertEqual(viewModel.notificationsAction, .requestPermission)

        await viewModel.requestNotificationPermission()

        XCTAssertEqual(provider.requestCount, 1)
        XCTAssertEqual(notificationsRow(viewModel)?.value, "On")
    }

    func test_permission_rowKind_saysWhereTheTapGoes() async {
        let expected: [(NotificationPermissionStatus, SettingsViewModel.RowKind)] = [
            (.notSetUp, .prompt), // the system prompt appears here
            (.off, .link),        // only the Settings app can turn it on
            (.on, .link),
        ]
        for (status, kind) in expected {
            let viewModel = makeViewModel(permission: FakeNotificationPermissionProvider(current: status))
            await viewModel.refreshPermission()
            XCTAssertEqual(notificationsRow(viewModel)?.kind, kind, "\(status)")
        }
    }

    func test_permission_off_explainsInFooter() async {
        let viewModel = makeViewModel(permission: FakeNotificationPermissionProvider(current: .off))
        await viewModel.refreshPermission()

        let reminders = viewModel.sections.first { $0.id == .reminders }
        XCTAssertEqual(notificationsRow(viewModel)?.value, "Off")
        XCTAssertTrue(reminders?.footer?.contains("Notifications are off") == true)
    }

    // MARK: Appearance

    func test_selectOption_savesAppearance() {
        let store = InMemorySettingsStore()
        let viewModel = makeViewModel(store: store)
        let list = viewModel.optionList(for: .appearance)
        XCTAssertEqual(list?.options, ["Automatic", "Light", "Dark"])
        XCTAssertEqual(list?.selectedIndex, 0)

        viewModel.selectOption(at: 2, for: .appearance)

        XCTAssertEqual(store.settings.appearance, .dark)
        let row = viewModel.sections.flatMap(\.rows).first { $0.id == .appearance }
        XCTAssertEqual(row?.value, "Dark")
    }

    // MARK: Reminder style

    func test_selectOption_savesReminderStyle_andFooterFollowsIt() {
        let store = InMemorySettingsStore()
        let viewModel = makeViewModel(store: store)
        let list = viewModel.optionList(for: .reminderStyle)
        XCTAssertEqual(list?.options, ["Per Item", "Daily Summary"])
        XCTAssertEqual(list?.selectedIndex, 0)
        XCTAssertEqual(list?.footer, "One notification for each item, on its own reminder day.")

        viewModel.selectOption(at: 1, for: .reminderStyle)

        XCTAssertEqual(store.settings.reminderStyle, .dailySummary)
        XCTAssertEqual(viewModel.optionList(for: .reminderStyle)?.footer,
                       "One notification a day, listing every item whose reminder falls on that day.")
        let row = viewModel.sections.flatMap(\.rows).first { $0.id == .reminderStyle }
        XCTAssertEqual(row?.value, "Daily Summary")
        XCTAssertEqual(row?.kind, .navigation)
    }

    // MARK: Expiring Soon window

    func test_selectOption_savesExpiringSoonWindow() {
        let store = InMemorySettingsStore()
        let viewModel = makeViewModel(store: store)
        XCTAssertEqual(viewModel.optionList(for: .expiringSoon)?.options, ["3 Days", "5 Days", "7 Days", "14 Days"])

        viewModel.selectOption(at: 0, for: .expiringSoon)

        XCTAssertEqual(store.settings.expiringSoonDays, 3)
        XCTAssertEqual(store.settings.expiryPolicy, ExpiryPolicy(expiringSoonDays: 3))
        let row = viewModel.sections.flatMap(\.rows).first { $0.id == .expiringSoon }
        XCTAssertEqual(row?.value, "3 Days")
    }

    // MARK: Row icons

    private var fullConfig: AppConfig {
        AppConfig(
            privacyPolicyURL: URL(string: "https://example.com/privacy"),
            supportEmail: "help@example.com",
            appStoreID: "123"
        )
    }

    private func allRows() -> [SettingsViewModel.Row] {
        makeViewModel(config: fullConfig).sections.flatMap(\.rows)
    }

    func test_icons_everyRowButAccountAndDeleteAllHasOne() {
        for row in allRows() {
            switch row.id {
            case .account, .deleteAllItems:
                XCTAssertNil(row.icon, "\(row.id)")
            default:
                XCTAssertNotNil(row.icon, "\(row.id)")
            }
        }
    }

    func test_icons_noTwoRowsShareASymbol() {
        let symbols = allRows().compactMap(\.icon?.symbol)
        XCTAssertEqual(Set(symbols).count, symbols.count)
    }

    func test_icons_symbolsExist() {
        for icon in allRows().compactMap(\.icon) {
            XCTAssertNotNil(UIImage(systemName: icon.symbol), icon.symbol)
        }
    }

    func test_icons_everyReminderRowSharesOneTint() {
        let reminderRows: [SettingsViewModel.RowID] = [.reminderTime, .reminderStyle, .upcomingReminders, .defaultReminder]
        let tints = Set(reminderRows.compactMap { SettingsViewModel.icon(for: $0)?.tint })
        XCTAssertEqual(tints, [.indigo])
    }

    func test_icons_onlyExpiringSoonUsesTheStatusColor() {
        let users = allRows().filter { $0.icon?.tint == .expiringSoon }.map(\.id)
        XCTAssertEqual(users, [.expiringSoon])
    }

    func test_icons_busyImportRowKeepsItsIcon() {
        XCTAssertEqual(
            SettingsViewModel.Row(id: .importBackup, title: "Importing…", kind: .busy).icon,
            SettingsViewModel.icon(for: .importBackup)
        )
    }
}
