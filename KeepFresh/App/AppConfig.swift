import Foundation

/// Public links and IDs shown in Settings ▸ About.
///
/// Each one is optional: a row whose value is `nil` is hidden instead of
/// pointing at a placeholder. Fill these in once the privacy policy is
/// hosted, a support address exists and the app has an App Store ID.
struct AppConfig: Equatable {
    var privacyPolicyURL: URL?
    var supportEmail: String?
    /// Numeric App Store ID (from App Store Connect), e.g. "6450000000".
    var appStoreID: String?

    static let current = AppConfig(
        privacyPolicyURL: nil,
        supportEmail: nil,
        appStoreID: nil
    )

    /// Opens the App Store's "Write a Review" sheet for this app.
    var writeReviewURL: URL? {
        guard let appStoreID, !appStoreID.isEmpty else { return nil }
        return URL(string: "itms-apps://itunes.apple.com/app/id\(appStoreID)?action=write-review")
    }
}
