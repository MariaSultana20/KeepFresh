import Foundation

/// Presentation state for the Settings tab: which sections and rows exist,
/// and the value text each row shows. UIKit-free so it can be unit-tested;
/// `SettingsViewController` renders it and forwards taps.
@MainActor
final class SettingsViewModel {

    enum SectionID: Hashable {
        case account, about
    }

    enum RowID: Hashable {
        case account
        case version, privacyPolicy, contactSupport, rateApp
    }

    enum RowKind: Equatable {
        /// The account card at the top.
        case account
        /// Opens another screen (chevron).
        case navigation
        /// Leaves the screen: a web page, Mail, the App Store.
        case link
        /// Read-only value.
        case info
    }

    struct Row: Equatable {
        let id: RowID
        let title: String
        var value: String?
        let kind: RowKind
    }

    struct Section: Equatable {
        let id: SectionID
        var header: String?
        var footer: String?
        var rows: [Row]
    }

    private let settingsStore: SettingsStore
    private let config: AppConfig
    private let infoDictionary: [String: Any]
    private var account: ProfileViewModel

    init(
        user: AuthUser,
        settingsStore: SettingsStore,
        config: AppConfig = .current,
        infoDictionary: [String: Any] = Bundle.main.infoDictionary ?? [:]
    ) {
        self.settingsStore = settingsStore
        self.config = config
        self.infoDictionary = infoDictionary
        self.account = ProfileViewModel(user: user, infoDictionary: infoDictionary)
    }

    // MARK: Account card

    func update(user: AuthUser) {
        account.update(user: user)
    }

    var accountTitle: String { account.headerTitle }
    var accountSubtitle: String? { account.headerSubtitle }
    var accountInitials: String { account.initials }
    var accountAccessibilityLabel: String {
        [account.headerTitle, account.headerSubtitle, "Account"].compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: Sections

    var sections: [Section] {
        [
            Section(id: .account, rows: [Row(id: .account, title: accountTitle, value: accountSubtitle, kind: .account)]),
            aboutSection,
        ]
    }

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
        return Section(id: .about, header: "About", rows: rows)
    }

    /// "1.2 (34)"; just "1.2" when there's no build number.
    var versionText: String {
        let version = infoDictionary["CFBundleShortVersionString"] as? String ?? "–"
        guard let build = infoDictionary["CFBundleVersion"] as? String, !build.isEmpty else { return version }
        return "\(version) (\(build))"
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
