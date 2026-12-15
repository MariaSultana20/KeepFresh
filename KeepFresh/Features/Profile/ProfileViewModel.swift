import Foundation

/// Presentation logic for the Profile screen: what the header shows, the
/// avatar's initials, the Account rows' values and the version footer.
/// UIKit-free so every fallback (no name, no email, neither) is unit-tested
/// rather than living as `??` chains inside the view controller.
@MainActor
final class ProfileViewModel {

    private(set) var user: AuthUser
    private let infoDictionary: [String: Any]
    private let accountDeletionService: AccountDeletionService?

    /// True while a delete is in flight; the screen shows progress and
    /// blocks input, and a second request is ignored.
    private(set) var isDeletingAccount = false

    init(
        user: AuthUser,
        accountDeletionService: AccountDeletionService? = nil,
        infoDictionary: [String: Any] = Bundle.main.infoDictionary ?? [:]
    ) {
        self.user = user
        self.accountDeletionService = accountDeletionService
        self.infoDictionary = infoDictionary
    }

    // MARK: - Delete account

    static let deleteAccountConfirmationTitle = "Delete Account?"
    static let deleteAccountConfirmationMessage =
        "This permanently deletes your account and all saved items and reminders. This can't be undone."
    static let deleteAccountFooter =
        "Deleting your account permanently removes it, along with your saved items, photos and reminders on this iPhone."

    /// Deletes the account and local data. Throws so the screen can show
    /// why it failed (e.g. "sign in again") instead of failing silently.
    func deleteAccount() async throws {
        guard !isDeletingAccount else { return }
        guard let accountDeletionService else {
            throw AuthError.unknown("Account deletion isn't available right now.")
        }
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        try await accountDeletionService.deleteAccount()
    }

    func update(user: AuthUser) {
        self.user = user
    }

    /// The display name with surrounding whitespace removed, or nil when
    /// there's nothing to show — Apple sign-in often hides the name, and a
    /// blank string must not render as an empty header.
    var displayName: String? {
        let trimmed = user.displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    var email: String? {
        let trimmed = user.email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Big header line: the name, else the email, else a neutral label —
    /// never an invented name like "KeepFresh User".
    var headerTitle: String {
        displayName ?? email ?? "Your Account"
    }

    /// Small line under the header title; only shown when the title is the
    /// name (otherwise it would just repeat the email).
    var headerSubtitle: String? {
        displayName == nil ? nil : email
    }

    /// Up to two letters for the avatar: first + last word of the name,
    /// else the email's first letter. Empty means "show the person glyph".
    var initials: String {
        if let displayName {
            let words = displayName.split(whereSeparator: \.isWhitespace)
            let letters = [words.first, words.count > 1 ? words.last : nil]
                .compactMap { $0?.first }
            return String(letters).uppercased()
        }
        if let first = email?.first, first.isLetter || first.isNumber {
            return String(first).uppercased()
        }
        return ""
    }

    /// Name row value; nil means the row shows its "Add your name" prompt.
    var nameRowValue: String? { displayName }

    /// One VoiceOver phrase for the whole header, instead of three stops.
    var headerAccessibilityLabel: String {
        [headerTitle, headerSubtitle].compactMap { $0 }.joined(separator: ", ")
    }

    /// e.g. "KeepFresh 1.0 (12)"; drops the build number if it's missing.
    var versionText: String {
        let name = infoDictionary["CFBundleDisplayName"] as? String
            ?? infoDictionary["CFBundleName"] as? String
            ?? "KeepFresh"
        guard let version = infoDictionary["CFBundleShortVersionString"] as? String else { return name }
        guard let build = infoDictionary["CFBundleVersion"] as? String, !build.isEmpty else {
            return "\(name) \(version)"
        }
        return "\(name) \(version) (\(build))"
    }
}
