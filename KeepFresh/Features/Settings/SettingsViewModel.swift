import Foundation

/// Presentation state for the Settings tab: which sections and rows exist,
/// and the value text each row shows. UIKit-free so it can be unit-tested;
/// `SettingsViewController` renders it and forwards taps.
@MainActor
final class SettingsViewModel {

    enum SectionID: Hashable {
        case reminders, items, display, data, dangerZone, about
    }

    enum RowID: Hashable {
        case notifications, reminderTime, reminderStyle, upcomingReminders
        case defaultReminder, defaultUnit
        case appearance, expiringSoon
        case history, exportData, importBackup, deleteAllItems, eraseAllData
        case version, privacyPolicy, contactSupport, rateApp
    }

    enum RowKind: Equatable {
        /// Opens another screen (chevron).
        case navigation
        /// Leaves the screen: a web page, Mail, the App Store.
        case link
        /// Does something in place (tinted text, no chevron), e.g. Export Data.
        case action
        /// Asks for something in place: plain title, tinted value, no
        /// chevron, e.g. Notifications ▸ Turn On before permission is asked.
        case prompt
        /// Read-only value.
        case info
        /// Red text, asks for confirmation first.
        case destructive
        /// Work in progress: shows a spinner and can't be tapped.
        case busy
        /// An inline time picker (`SettingsViewModel.reminderTime`).
        case time
    }

    /// The color of a row's icon tile. Each color means one thing wherever
    /// it appears (see `icon(for:)`); there's deliberately no plain orange,
    /// which the app reserves for the Expiring Soon status.
    enum IconTint: Equatable, CaseIterable {
        /// The iOS notification permission.
        case red
        /// Anything about reminders.
        case indigo
        /// General and system settings.
        case blue
        /// Records and read-only info.
        case gray
        /// The user's data (brand color).
        case green
        /// Ratings.
        case yellow
        /// The app's Expiring Soon status color; only the Expiring Soon row.
        case expiringSoon
    }

    /// A decorative SF Symbol on a colored tile, shown before the row title.
    struct RowIcon: Equatable {
        let symbol: String
        let tint: IconTint
    }

    struct Row: Equatable {
        let id: RowID
        let title: String
        var value: String?
        let kind: RowKind
        /// Nil for destructive rows.
        let icon: RowIcon?

        init(id: RowID, title: String, value: String? = nil, kind: RowKind) {
            self.id = id
            self.title = title
            self.value = value
            self.kind = kind
            self.icon = SettingsViewModel.icon(for: id)
        }
    }

    struct Section: Equatable {
        let id: SectionID
        var header: String?
        var footer: String?
        var rows: [Row]
    }

    /// Called when in-progress state (not settings) changes, so the screen
    /// re-renders, e.g. to show the Delete All spinner.
    var onStateChange: (() -> Void)?
    /// A background job failed; the message is ready to show in an alert.
    var onError: ((_ title: String, _ message: String) -> Void)?

    private let settingsStore: SettingsStore
    private let itemRepository: ItemRepository
    private let notificationService: NotificationServiceProtocol
    private let reminderSync: ReminderSyncService
    private let permissionProvider: NotificationPermissionProvider
    private var resyncTask: Task<Void, Never>?
    private let config: AppConfig
    private let infoDictionary: [String: Any]

    init(
        settingsStore: SettingsStore,
        itemRepository: ItemRepository,
        notificationService: NotificationServiceProtocol,
        reminderSync: ReminderSyncService? = nil,
        permissionProvider: NotificationPermissionProvider,
        config: AppConfig = .current,
        infoDictionary: [String: Any] = Bundle.main.infoDictionary ?? [:]
    ) {
        self.permissionProvider = permissionProvider
        self.reminderSync = reminderSync ?? ReminderSyncService(
            itemRepository: itemRepository, notificationService: notificationService, settingsStore: settingsStore
        )
        self.settingsStore = settingsStore
        self.itemRepository = itemRepository
        self.notificationService = notificationService
        self.config = config
        self.infoDictionary = infoDictionary
    }

    // MARK: Sections

    var sections: [Section] {
        [
            remindersSection,
            itemsSection,
            displaySection,
            dataSection,
            dangerZoneSection,
            aboutSection,
        ]
    }

    private var remindersSection: Section {
        let footer = permissionStatus == .off
            ? "Notifications are off, so you won't get reminders. Tap Notifications to turn them on in the Settings app."
            : "Reminders arrive at this time on their reminder day. "
                + "Only the next \(ReminderPlanner.maxRegularReminders) reminders are scheduled; more are added as days pass."
        return Section(
            id: .reminders,
            header: "Reminders",
            footer: footer,
            rows: [
                Row(id: .notifications, title: "Notifications", value: permissionText, kind: notificationsRowKind),
                Row(id: .reminderTime, title: "Reminder Time",
                    value: isResyncingReminders ? "Updating…" : nil, kind: .time),
                Row(id: .reminderStyle, title: "Reminder Style",
                    value: Self.reminderStyleTitle(settingsStore.settings.reminderStyle), kind: .navigation),
                Row(id: .upcomingReminders, title: "Upcoming Reminders", kind: .navigation),
            ]
        )
    }

    private var itemsSection: Section {
        let settings = settingsStore.settings
        return Section(
            id: .items,
            header: "New Items",
            footer: "Used when you add an item. You can still change them per item.",
            rows: [
                Row(id: .defaultReminder, title: "Default Reminder",
                    value: Self.reminderTitle(daysBefore: settings.defaultReminderDaysBefore), kind: .navigation),
                Row(id: .defaultUnit, title: "Default Unit",
                    value: Self.unitTitle(settings.defaultUnit), kind: .navigation),
            ]
        )
    }

    private var displaySection: Section {
        Section(id: .display, header: "Display", rows: [
            Row(id: .appearance, title: "Appearance",
                value: Self.appearanceTitle(settingsStore.settings.appearance), kind: .navigation),
            Row(id: .expiringSoon, title: "Expiring Soon",
                value: Self.daysTitle(settingsStore.settings.expiringSoonDays), kind: .navigation),
        ])
    }

    private var dataSection: Section {
        Section(id: .data, header: "Data", rows: [
            Row(id: .history, title: "History", kind: .navigation),
            Row(id: .exportData, title: "Export Data", kind: .action),
            isImporting
                ? Row(id: .importBackup, title: "Importing…", kind: .busy)
                : Row(id: .importBackup, title: "Import Backup", kind: .action),
        ])
    }

    /// The destructive rows sit on their own, away from the safe
    /// Export/Import rows, the way iOS separates Reset from the rest.
    private var dangerZoneSection: Section {
        let deleteAll = isDeletingAllItems
            ? Row(id: .deleteAllItems, title: "Deleting Items…", kind: .busy)
            : Row(id: .deleteAllItems, title: "Delete All Items", kind: .destructive)
        let eraseAll = isErasingAllData
            ? Row(id: .eraseAllData, title: "Erasing…", kind: .busy)
            : Row(id: .eraseAllData, title: "Erase All Data", kind: .destructive)
        return Section(
            id: .dangerZone,
            footer: "Delete All Items keeps your history and settings. Erase All Data removes everything "
                + "KeepFresh stored on this device. Neither can be undone.",
            rows: [deleteAll, eraseAll]
        )
    }

    // MARK: Row icons

    /// The one place that decides each row's icon. Colors mean the same
    /// thing in every section: all reminder rows are indigo (Default
    /// Reminder included), and only Expiring Soon uses the status orange.
    nonisolated static func icon(for id: RowID) -> RowIcon? {
        switch id {
        case .deleteAllItems, .eraseAllData: nil
        case .notifications: RowIcon(symbol: "bell.badge.fill", tint: .red)
        case .reminderTime: RowIcon(symbol: "clock.fill", tint: .indigo)
        case .reminderStyle: RowIcon(symbol: "rectangle.stack.fill", tint: .indigo)
        case .upcomingReminders: RowIcon(symbol: "list.bullet.rectangle.fill", tint: .indigo)
        case .defaultReminder: RowIcon(symbol: "calendar.badge.clock", tint: .indigo)
        case .defaultUnit: RowIcon(symbol: "scalemass.fill", tint: .blue)
        case .appearance: RowIcon(symbol: "circle.lefthalf.filled", tint: .blue)
        case .expiringSoon: RowIcon(symbol: "hourglass", tint: .expiringSoon)
        case .history: RowIcon(symbol: "clock.arrow.circlepath", tint: .gray)
        case .exportData: RowIcon(symbol: "square.and.arrow.up", tint: .green)
        case .importBackup: RowIcon(symbol: "square.and.arrow.down", tint: .green)
        case .version: RowIcon(symbol: "info.circle.fill", tint: .gray)
        case .privacyPolicy: RowIcon(symbol: "hand.raised.fill", tint: .blue)
        case .contactSupport: RowIcon(symbol: "envelope.fill", tint: .blue)
        case .rateApp: RowIcon(symbol: "star.fill", tint: .yellow)
        }
    }

    /// Pixabay's license needs no attribution, but crediting the source
    /// of the bundled product photos is good practice.
    static let photoCredit = "Product photos from Pixabay."

    private var aboutSection: Section {
        var rows = [Row(id: .version, title: "Version", value: versionText, kind: .info)]
        if config.privacyPolicyURL != nil {
            rows.append(Row(id: .privacyPolicy, title: "Privacy Policy", kind: .link))
        }
        if config.supportEmail != nil {
            rows.append(Row(id: .contactSupport, title: "Contact Support", kind: .link))
        }
        if config.writeReviewURL != nil {
            rows.append(Row(id: .rateApp, title: "Rate KeepFresh", kind: .link))
        }
        return Section(id: .about, header: "About", footer: Self.photoCredit, rows: rows)
    }

    /// "1.2 (34)"; just "1.2" when there's no build number.
    var versionText: String {
        let version = infoDictionary["CFBundleShortVersionString"] as? String ?? "–"
        guard let build = infoDictionary["CFBundleVersion"] as? String, !build.isEmpty else { return version }
        return "\(version) (\(build))"
    }

    // MARK: Notification permission

    /// Nil until the first `refreshPermission()` finishes.
    private(set) var permissionStatus: NotificationPermissionStatus? {
        didSet { if oldValue != permissionStatus { onStateChange?() } }
    }

    private var permissionText: String? {
        switch permissionStatus {
        case .on: "On"
        case .off: "Off"
        case .notSetUp: "Turn On"
        case nil: nil
        }
    }

    /// The row says where a tap goes: before iOS has asked, the prompt
    /// appears right here; after that, only the Settings app can change it,
    /// so the row is marked as leaving KeepFresh.
    private var notificationsRowKind: RowKind {
        permissionStatus == .notSetUp ? .prompt : .link
    }

    /// What tapping the Notifications row should do.
    enum NotificationsAction: Equatable {
        /// Show the system prompt (never asked before).
        case requestPermission
        /// Only the Settings app can change it.
        case openSystemSettings
    }

    var notificationsAction: NotificationsAction {
        permissionStatus == .notSetUp ? .requestPermission : .openSystemSettings
    }

    /// Re-reads the status, e.g. on appear and when returning from the
    /// Settings app.
    func refreshPermission() async {
        permissionStatus = await permissionProvider.status()
    }

    func requestNotificationPermission() async {
        permissionStatus = await permissionProvider.requestPermission()
        // iOS may have refused reminders planned before it was allowed.
        if permissionStatus == .on { reminderSync.requestSync() }
    }

    // MARK: Reminder time

    var reminderTime: ReminderTime { settingsStore.settings.reminderTime }

    private(set) var isResyncingReminders = false {
        didSet { if oldValue != isResyncingReminders { onStateChange?() } }
    }

    /// Saves the new time, then re-plans every reminder for it. Spinning
    /// the picker fires many changes; each one cancels the previous resync,
    /// and each sync plans from the current setting, so the last time wins.
    func setReminderTime(hour: Int, minute: Int) {
        let time = ReminderTime(hour: hour, minute: minute)
        guard time != reminderTime else { return }
        settingsStore.update { $0.reminderTime = time }

        resyncTask?.cancel()
        isResyncingReminders = true
        resyncTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await reminderSync.syncNow()
            } catch {
                onError?("Couldn't Update Reminders", error.localizedDescription)
            }
            guard !Task.isCancelled else { return }
            isResyncingReminders = false
        }
    }

    /// Waits for the current resync, if any (tests).
    func waitForReminderResync() async {
        await resyncTask?.value
    }

    // MARK: Option lists

    /// A "pick one" screen pushed from a navigation row.
    struct OptionList: Equatable {
        let title: String
        let footer: String?
        let options: [String]
        let selectedIndex: Int?
    }

    /// The pick-one list behind `row`, or nil when the row doesn't open one.
    func optionList(for row: RowID) -> OptionList? {
        let settings = settingsStore.settings
        switch row {
        case .defaultReminder:
            let options = AppSettings.defaultReminderOptions
            return OptionList(
                title: "Default Reminder",
                footer: "When new items remind you, at your reminder time.",
                options: options.map { Self.reminderTitle(daysBefore: $0) },
                selectedIndex: options.firstIndex(of: settings.defaultReminderDaysBefore)
            )
        case .defaultUnit:
            let units = Item.Unit.allCases
            return OptionList(
                title: "Default Unit",
                footer: nil,
                options: units.map(Self.unitTitle),
                selectedIndex: units.firstIndex(of: settings.defaultUnit)
            )
        case .expiringSoon:
            let options = AppSettings.expiringSoonOptions
            return OptionList(
                title: "Expiring Soon",
                footer: "Items expiring within this many days show as Expiring Soon.",
                options: options.map(Self.daysTitle),
                selectedIndex: options.firstIndex(of: settings.expiringSoonDays)
            )
        case .reminderStyle:
            let options = AppSettings.ReminderStyle.allCases
            return OptionList(
                title: "Reminder Style",
                footer: Self.reminderStyleFooter(settings.reminderStyle),
                options: options.map(Self.reminderStyleTitle),
                selectedIndex: options.firstIndex(of: settings.reminderStyle)
            )
        case .appearance:
            let options = AppSettings.Appearance.allCases
            return OptionList(
                title: "Appearance",
                footer: "Automatic follows your device's Light or Dark setting.",
                options: options.map(Self.appearanceTitle),
                selectedIndex: options.firstIndex(of: settings.appearance)
            )
        default:
            return nil
        }
    }

    /// Saves the option picked on `row`'s list. Out-of-range indexes are ignored.
    func selectOption(at index: Int, for row: RowID) {
        switch row {
        case .defaultReminder:
            let options = AppSettings.defaultReminderOptions
            guard options.indices.contains(index) else { return }
            settingsStore.update { $0.defaultReminderDaysBefore = options[index] }
        case .defaultUnit:
            let units = Item.Unit.allCases
            guard units.indices.contains(index) else { return }
            settingsStore.update { $0.defaultUnit = units[index] }
        case .expiringSoon:
            let options = AppSettings.expiringSoonOptions
            guard options.indices.contains(index) else { return }
            settingsStore.update { $0.expiringSoonDays = options[index] }
        case .reminderStyle:
            let options = AppSettings.ReminderStyle.allCases
            guard options.indices.contains(index) else { return }
            settingsStore.update { $0.reminderStyle = options[index] }
        case .appearance:
            let options = AppSettings.Appearance.allCases
            guard options.indices.contains(index) else { return }
            settingsStore.update { $0.appearance = options[index] }
        default:
            return
        }
    }

    static func reminderTitle(daysBefore days: Int) -> String {
        switch days {
        case 0: "On the Day"
        case 1: "1 Day Before"
        default: "\(days) Days Before"
        }
    }

    static func daysTitle(_ days: Int) -> String {
        days == 1 ? "1 Day" : "\(days) Days"
    }

    static func reminderStyleTitle(_ style: AppSettings.ReminderStyle) -> String {
        switch style {
        case .perItem: "Per Item"
        case .dailySummary: "Daily Summary"
        }
    }

    /// Explains the selected style (the list refreshes on each pick).
    static func reminderStyleFooter(_ style: AppSettings.ReminderStyle) -> String {
        switch style {
        case .perItem:
            "One notification for each item, on its own reminder day."
        case .dailySummary:
            "One notification a day, listing every item whose reminder falls on that day."
        }
    }

    static func appearanceTitle(_ appearance: AppSettings.Appearance) -> String {
        switch appearance {
        case .system: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    static func unitTitle(_ unit: Item.Unit) -> String {
        switch unit {
        case .piece: "Pieces (pcs)"
        case .gram: "Grams (g)"
        case .kilogram: "Kilograms (kg)"
        case .milliliter: "Milliliters (mL)"
        case .liter: "Liters (L)"
        case .pack: "Packs"
        case .box: "Boxes"
        }
    }

    // MARK: Delete All Items

    static let deleteAllConfirmationTitle = "Delete All Items?"
    static let deleteAllConfirmationMessage =
        "This removes every item, its photo and reminders. Your history and settings stay."
    static let nothingToDeleteMessage = "No items to delete."

    // MARK: Erase All Data

    static let eraseAllConfirmationTitle = "Erase All Data?"
    static let eraseAllConfirmationMessage =
        "This erases every item and photo, your history, shopping list, reminders and settings "
        + "from this device. It can't be undone. Export a backup first to keep a copy."

    /// Set by the coordinator while Erase All Data runs.
    var isErasingAllData = false {
        didSet { if isErasingAllData != oldValue { onStateChange?() } }
    }

    private(set) var isDeletingAllItems = false {
        didSet { onStateChange?() }
    }

    /// Set by the coordinator while a backup is being imported.
    var isImporting = false {
        didSet { if isImporting != oldValue { onStateChange?() } }
    }

    /// Deletes every item, then its reminders. Returns how many items were
    /// deleted (0 = there was nothing to delete, nothing was touched).
    /// Reminders are only cancelled once the items are gone, so a failed
    /// delete never leaves items without their reminders.
    @discardableResult
    func deleteAllItems() async throws -> Int {
        guard !isDeletingAllItems else { return 0 }
        isDeletingAllItems = true
        defer { isDeletingAllItems = false }

        let count = try await itemRepository.fetchAll().count
        guard count > 0 else { return 0 }
        try await itemRepository.deleteAll()
        notificationService.cancelAll()
        return count
    }

    // MARK: About links

    var privacyPolicyURL: URL? { config.privacyPolicyURL }
    var supportEmail: String? { config.supportEmail }
    var writeReviewURL: URL? { config.writeReviewURL }

    let supportEmailSubject = "KeepFresh Support"

    /// Pre-filled below the user's message so support knows the setup.
    func supportEmailBody(systemVersion: String) -> String {
        "\n\n\n—\nKeepFresh \(versionText)\niOS \(systemVersion)"
    }

    /// `mailto:` fallback for when Mail isn't set up on the device.
    func supportMailtoURL(systemVersion: String) -> URL? {
        guard let supportEmail else { return nil }
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: supportEmailSubject),
            URLQueryItem(name: "body", value: supportEmailBody(systemVersion: systemVersion)),
        ]
        return components.url
    }

    // MARK: Observation

    func settingsChanges() -> AsyncStream<AppSettings> {
        settingsStore.changes()
    }
}
