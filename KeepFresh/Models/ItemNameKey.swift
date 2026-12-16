import Foundation

/// Normalises item names so "  Greek  Yogurt", "greek yogurt" and "Grèek Yogurt"
/// compare equal. Used to match history and per-product preferences by name.
///
/// Deliberately not plural-aware ("egg" ≠ "eggs"): people name the same
/// product consistently, and guessing plurals causes false matches.
enum ItemNameKey {
    static func key(for name: String, locale: Locale = .current) -> String {
        name
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale)
    }
}
