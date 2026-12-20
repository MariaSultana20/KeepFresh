import Foundation

/// Public links and IDs shown in Settings ▸ About.
///
/// Each one is optional: a row whose value is `nil` is hidden instead of
/// pointing at a placeholder.
struct AppConfig: Equatable {
    var privacyPolicyURL: URL?
    var supportEmail: String?
    /// Numeric App Store ID (from App Store Connect), e.g. "6450000000".
    var appStoreID: String?

    /// The policy is served by GitHub Pages from the repo's `gh-pages`
    /// branch (source: `docs/privacy/index.html`). `appStoreID` stays nil
    /// until the App Store Connect record exists.
    static let current = AppConfig(
        privacyPolicyURL: URL(string: "https://mariasultana20.github.io/KeepFresh/privacy/"),
        supportEmail: "mariarifa2018@gmail.com",
        appStoreID: nil
    )

    /// Opens the App Store's "Write a Review" sheet for this app.
    var writeReviewURL: URL? {
        guard let appStoreID, !appStoreID.isEmpty else { return nil }
        return URL(string: "itms-apps://itunes.apple.com/app/id\(appStoreID)?action=write-review")
    }
}
