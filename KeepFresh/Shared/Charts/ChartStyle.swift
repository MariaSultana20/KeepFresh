import SwiftUI

/// AppTheme colors bridged to SwiftUI for the stats views, so Home's
/// hosted cards and Insights use the same traffic-light palette as the
/// UIKit screens (and follow Dark Mode the same way).
extension Color {
    static let statUsed = Color(uiColor: AppTheme.Color.good)
    static let statDiscarded = Color(uiColor: AppTheme.Color.expired)
    static let statCard = Color(uiColor: AppTheme.Color.cardBackground)
    static let statEmptyTrack = Color(uiColor: .tertiarySystemFill)

    static func status(_ status: ExpiryStatus) -> Color { Color(uiColor: status.color) }
    static func statusText(_ status: ExpiryStatus) -> Color { Color(uiColor: status.textColor) }
    static func statusSoft(_ status: ExpiryStatus) -> Color { Color(uiColor: status.softColor) }
}

enum StatFormat {
    /// "1 item" / "3 items"
    static func count(_ count: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(count) \(count == 1 ? singular : (plural ?? singular + "s"))"
    }
}

extension View {
    /// The card surface used by the Home stat cards.
    func statCardBackground() -> some View {
        background(Color.statCard, in: RoundedRectangle(cornerRadius: AppTheme.Metrics.cardCornerRadius, style: .continuous))
    }
}
