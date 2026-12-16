import Foundation

/// The user-adjustable part of the expiry rules. The rules themselves stay
/// in `ExpiryStatusCalculator`; this only carries the numbers they use.
struct ExpiryPolicy: Equatable {
    /// Items expiring within this many days (inclusive, today = 0) count as
    /// Expiring Soon.
    var expiringSoonDays: Int

    static let `default` = ExpiryPolicy(expiringSoonDays: 7)
}

/// Reads the current policy each time a screen renders, so a change in
/// Settings shows up the next time another tab appears.
typealias ExpiryPolicyProvider = @MainActor () -> ExpiryPolicy

extension AppSettings {
    var expiryPolicy: ExpiryPolicy { ExpiryPolicy(expiringSoonDays: expiringSoonDays) }
}
