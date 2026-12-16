import Foundation

/// The user-adjustable part of the expiry rules. The rules themselves stay
/// in `ExpiryStatusCalculator`; this only carries the numbers they use.
struct ExpiryPolicy: Equatable {
    /// Items expiring within this many days (inclusive, today = 0) count as
    /// Expiring Soon.
    var expiringSoonDays: Int

    static let `default` = ExpiryPolicy(expiringSoonDays: 7)
}
