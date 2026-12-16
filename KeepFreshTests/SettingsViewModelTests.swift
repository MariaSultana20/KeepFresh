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
}
