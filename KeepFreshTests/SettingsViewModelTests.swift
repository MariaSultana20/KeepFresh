import XCTest
@testable import KeepFresh

@MainActor
final class SettingsViewModelTests: XCTestCase {

    private let user = AuthUser(id: "u1", email: "aisha@example.com", displayName: "Aisha Rahman")
    private let info: [String: Any] = ["CFBundleShortVersionString": "1.2", "CFBundleVersion": "34"]

    private func makeViewModel(
        config: AppConfig = AppConfig(),
        store: SettingsStore? = nil,
        repository: ItemRepository = InMemoryItemRepository(),
        notifications: NotificationServiceProtocol? = nil
    ) -> SettingsViewModel {
        SettingsViewModel(
            user: user, settingsStore: store ?? InMemorySettingsStore(),
            itemRepository: repository, notificationService: notifications ?? InMemoryNotificationService(),
            config: config, infoDictionary: info
        )
    }

    private func rowIDs(_ viewModel: SettingsViewModel) -> [[SettingsViewModel.RowID]] {
        viewModel.sections.map { $0.rows.map(\.id) }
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

    func test_dataSection_hasDeleteAll() {
        let data = makeViewModel().sections.first { $0.id == .data }
        XCTAssertEqual(data?.rows.map(\.id), [.deleteAllItems])
        XCTAssertEqual(data?.rows.first?.kind, .destructive)
    }

    func test_deleteAllItems_removesItemsAndReminders() async throws {
        let items = [makeItem("Milk"), makeItem("Yogurt")]
        let repository = InMemoryItemRepository(seedItems: items)
        let notifications = InMemoryNotificationService()
        for item in items { _ = await notifications.reschedule(for: item) }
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
        XCTAssertEqual(notifications.rescheduleCallCount, 2)
        XCTAssertFalse(viewModel.isResyncingReminders)
    }

    func test_setReminderTime_sameTime_doesNothing() async {
        let notifications = InMemoryNotificationService()
        let viewModel = makeViewModel(repository: InMemoryItemRepository(seedItems: [makeItem("Milk")]), notifications: notifications)

        viewModel.setReminderTime(hour: 9, minute: 0)
        await viewModel.waitForReminderResync()

        XCTAssertEqual(notifications.rescheduleCallCount, 0)
        XCTAssertFalse(viewModel.isResyncingReminders)
    }
}
