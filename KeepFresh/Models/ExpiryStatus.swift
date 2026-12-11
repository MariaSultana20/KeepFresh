import UIKit

/// An item's freshness state, derived from its expiry date — never stored,
/// always computed (see `ExpiryStatusCalculator`, added in the next commit).
/// Screens render status through `color`/`label` here rather than
/// re-deriving the red/orange/green traffic-light system or its wording.
enum ExpiryStatus: String, Codable, CaseIterable {
    case expired
    case expiringSoon
    case good

    var color: UIColor {
        switch self {
        case .expired: return AppTheme.Color.expired
        case .expiringSoon: return AppTheme.Color.expiringSoon
        case .good: return AppTheme.Color.good
        }
    }

    /// For status text (badges, captions): `color`, except for "expiring
    /// soon", whose bright orange is too faint as text in light mode.
    var textColor: UIColor {
        switch self {
        case .expiringSoon: return AppTheme.Color.expiringSoonText
        case .expired, .good: return color
        }
    }

    /// Translucent fill paired with `textColor` as the text, for status chips
    /// and badges — the soft-tinted look rather than a solid pill. Lives
    /// here so the row and Item Details can't drift on how a badge is tinted.
    var softColor: UIColor {
        switch self {
        case .expired: return AppTheme.Color.expiredSoft
        case .expiringSoon: return AppTheme.Color.expiringSoonSoft
        case .good: return AppTheme.Color.goodSoft
        }
    }

    var label: String {
        switch self {
        case .expired: return "Expired"
        case .expiringSoon: return "Expiring Soon"
        case .good: return "Good"
        }
    }
}
