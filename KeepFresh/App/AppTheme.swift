import UIKit

/// Central design tokens for KeepFresh.
///
/// Every screen should pull colors, spacing, and corner radii from here
/// rather than hard-coding literals — this is the single place the
/// "bright, minimal, traffic-light" visual language from the design spec
/// is defined. In particular, `ExpiryStatus` colors (see the data layer,
/// added when Items/Home get real data) must reuse `AppTheme.Color.*`
/// rather than restating the hex values.
enum AppTheme {

    enum Color {
        /// Primary action color — buttons, selected tab, accent.
        static let primary = UIColor(hex: 0x16A34A)
        /// "Expired" status color.
        static let expired = UIColor(hex: 0xFF3B30)
        /// "Expiring soon" status color.
        static let expiringSoon = UIColor(hex: 0xFF9500)
        /// "Expiring soon" for text. `expiringSoon` on its soft tint is
        /// 1.8:1 in light mode, far below the 4.5:1 WCAG AA asks for small
        /// text; this darker orange is 4.9:1 there. Dark Mode keeps the
        /// bright orange, which already reads at 4.7:1 on the dark tint.
        static let expiringSoonText = UIColor { traits in
            traits.userInterfaceStyle == .dark ? expiringSoon : UIColor(hex: 0xA34700)
        }
        /// "Good" status color (same hue as primary, kept distinct for clarity at call sites).
        static let good = primary
        /// "Expired" for small text on `opaqueSoftTint(expired)`: 4.9:1 in
        /// light mode and 5.3:1 in dark (the bright red is 2.9:1 and 4.2:1).
        static let expiredText = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: 0xFF6961) : UIColor(hex: 0xC4161C)
        }
        /// "Good" for small text on `opaqueSoftTint(good)`: 6.0:1 in light
        /// mode and 7.1:1 in dark (the brand green is 2.8:1 and 4.4:1).
        static let goodText = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: 0x30D158) : UIColor(hex: 0x166534)
        }

        /// Translucent "tinted" version of a status color, for chip/badge
        /// backgrounds — the modern iOS look (soft fill + full-strength
        /// colored text) rather than a solid white-on-color pill. Returned
        /// as a dynamic color so the fill is stronger in Dark Mode, where a
        /// light tint would wash out against a near-black card.
        static func softTint(_ color: UIColor) -> UIColor {
            UIColor { traits in
                let alpha: CGFloat = traits.userInterfaceStyle == .dark ? 0.26 : 0.15
                return color.withAlphaComponent(alpha)
            }
        }
        /// `softTint` mixed onto the page colour, so it reads the same on
        /// any surface: a chip on a grey control, not only on a white card.
        static func opaqueSoftTint(_ color: UIColor) -> UIColor {
            UIColor { traits in
                let isDark = traits.userInterfaceStyle == .dark
                let alpha: CGFloat = isDark ? 0.30 : 0.15
                let base: CGFloat = isDark ? 0 : 1
                var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
                color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: nil)
                return UIColor(
                    red: red * alpha + base * (1 - alpha),
                    green: green * alpha + base * (1 - alpha),
                    blue: blue * alpha + base * (1 - alpha),
                    alpha: 1
                )
            }
        }
        /// The track of a segmented switch.
        static let segmentTrack = UIColor.tertiarySystemFill
        /// The selected segment's pill: white on the grey track in light
        /// mode, a raised grey in dark mode (as `UISegmentedControl` draws it).
        static let segmentPill = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor.systemGray2.resolvedColor(with: traits) : .white
        }
        static let expiredSoft = softTint(expired)
        static let expiringSoonSoft = softTint(expiringSoon)
        static let goodSoft = softTint(good)

        // Dynamic system colors rather than fixed hex values, so screens
        // built from these tokens adapt to Dark Mode automatically. The
        // brand/status colors above stay constant in both appearances —
        // they carry meaning (traffic-light system) and already have
        // enough contrast against both a white and a dark background.
        static let background = UIColor.systemBackground
        static let cardBackground = UIColor.secondarySystemBackground
        static let inputBackground = UIColor.secondarySystemBackground
        static let textPrimary = UIColor.label
        static let textSecondary = UIColor.secondaryLabel
        static let separator = UIColor.separator
        /// Grouped-form surfaces (Add/Edit Item): a grey page behind white
        /// cards in Light Mode, near-black behind raised grey in Dark Mode.
        static let groupedBackground = UIColor.systemGroupedBackground
        static let groupedCardBackground = UIColor.secondarySystemGroupedBackground

        /// Fill for a Settings icon tile. System colors (they adapt to Dark
        /// Mode), except the brand green for data rows and the app's own
        /// Expiring Soon orange, so that setting matches the badges it controls.
        static func iconTile(_ tint: SettingsViewModel.IconTint) -> UIColor {
            switch tint {
            case .red: .systemRed
            case .indigo: .systemIndigo
            case .blue: .systemBlue
            case .gray: .systemGray
            case .green: primary
            case .yellow: .systemYellow
            case .expiringSoon: expiringSoon
            }
        }
    }

    /// A single spacing scale so gaps/margins across screens stay on a
    /// consistent rhythm instead of each screen inventing its own 12/14/24.
    /// Values map to the existing `Metrics` (e.g. `xl` == `screenMargin`).
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 28
    }

    enum Metrics {
        static let cardCornerRadius: CGFloat = 16
        /// Corner radius for a list row card — kept as its own token (vs.
        /// `cardCornerRadius`) so rows and large cards can diverge later
        /// without a find-and-replace.
        static let rowCornerRadius: CGFloat = 16
        static let buttonCornerRadius: CGFloat = 14
        /// Corner radius for small controls and chips (segmented pickers,
        /// status badges) — tighter than a card so the curve reads right at
        /// a small size.
        static let controlCornerRadius: CGFloat = 12
        static let chipCornerRadius: CGFloat = 10
        static let buttonHeight: CGFloat = 52
        static let screenMargin: CGFloat = 20
        /// Minimum height of a row in a grouped form card.
        static let formRowHeight: CGFloat = 52
        static let stackSpacing: CGFloat = 16
        /// A thin rule/divider width that stays crisp without hairline math
        /// at each call site.
        static let hairline: CGFloat = 0.5
        /// Horizontal/vertical padding for a filled "chip"/"pill" label —
        /// see `InsetLabel`. Centralized here rather than restated at each
        /// call site, same as every other spacing value in this enum.
        static let chipTextInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
    }

    enum Font {
        /// Returns a scaled font that grows with the user's preferred text
        /// size. Pass `maximumPointSize` to cap runaway growth on screens
        /// that show many items at once (e.g. table rows).
        /// Oversized header for first-impression screens (auth, Home
        /// greeting) — larger than `title` and still Dynamic-Type aware.
        static func largeTitle(maximumPointSize: CGFloat? = nil) -> UIFont {
            scaled(.systemFont(ofSize: 34, weight: .bold), textStyle: .largeTitle, maximum: maximumPointSize)
        }
        static func title(maximumPointSize: CGFloat? = nil) -> UIFont {
            scaled(.systemFont(ofSize: 28, weight: .bold), textStyle: .title1, maximum: maximumPointSize)
        }
        /// The big number on a summary/stat card. Rounded design gives the
        /// count a friendlier, more "dashboard" feel than the default face,
        /// and it still scales with the user's text size.
        static func statLabel(maximumPointSize: CGFloat? = 34) -> UIFont {
            let base = UIFont.systemFont(ofSize: 24, weight: .bold)
            let rounded = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 24) } ?? base
            return scaled(rounded, textStyle: .title2, maximum: maximumPointSize)
        }
        static func headline(maximumPointSize: CGFloat? = nil) -> UIFont {
            scaled(.systemFont(ofSize: 17, weight: .semibold), textStyle: .headline, maximum: maximumPointSize)
        }
        static func body(maximumPointSize: CGFloat? = nil) -> UIFont {
            scaled(.systemFont(ofSize: 15, weight: .regular), textStyle: .body, maximum: maximumPointSize)
        }
        static func caption(maximumPointSize: CGFloat? = nil) -> UIFont {
            scaled(.systemFont(ofSize: 13, weight: .medium), textStyle: .caption1, maximum: maximumPointSize)
        }

        private static func scaled(_ font: UIFont, textStyle: UIFont.TextStyle, maximum: CGFloat?) -> UIFont {
            let metrics = UIFontMetrics(forTextStyle: textStyle)
            if let maximum {
                return metrics.scaledFont(for: font, maximumPointSize: maximum)
            }
            return metrics.scaledFont(for: font)
        }
    }

    /// Shared surface styling so every "card" (summary tiles, item rows,
    /// empty states) picks up the same fill, continuous-curve corners, and
    /// subtle elevation from one place instead of each view restating the
    /// layer setup.
    ///
    /// Uses `masksToBounds = false` so the shadow is visible — callers that
    /// need to clip their own content (e.g. a rounded thumbnail) should clip
    /// that subview, not the card. The shadow is intentionally faint and all
    /// but disappears in Dark Mode, where the card's lighter fill already
    /// separates it from the background.
    static func applyCardStyle(to view: UIView, cornerRadius: CGFloat = Metrics.cardCornerRadius) {
        view.backgroundColor = Color.cardBackground
        view.layer.cornerRadius = cornerRadius
        view.layer.cornerCurve = .continuous
        view.layer.masksToBounds = false
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowOpacity = 0.06
        view.layer.shadowRadius = 8
        view.layer.shadowOffset = CGSize(width: 0, height: 2)
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let red = CGFloat((hex >> 16) & 0xFF) / 255.0
        let green = CGFloat((hex >> 8) & 0xFF) / 255.0
        let blue = CGFloat(hex & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue, alpha: alpha)
    }
}
