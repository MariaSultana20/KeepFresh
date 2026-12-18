import UIKit

/// Draws the small colored tiles with a white SF Symbol that lead each row
/// in Settings, like the iPhone Settings app. Light and Dark variants are
/// drawn up front and registered in one `UIImageAsset`, so an image view
/// switches variant by itself when the appearance changes.
@MainActor
enum IconTileRenderer {

    /// Tile side at the default text size (the iPhone Settings app's size).
    static let baseSide: CGFloat = 29
    /// Largest tile at accessibility text sizes, so the icon never crowds
    /// out the title.
    static let maximumSide: CGFloat = 40

    /// The tile side for a text size: grows with body text, never below
    /// `baseSide` (keeps rows even) or above `maximumSide`.
    static func side(for traits: UITraitCollection) -> CGFloat {
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: baseSide, compatibleWith: traits)
        return min(max(scaled, baseSide), maximumSide).rounded()
    }

    private struct Key: Hashable {
        let symbol: String
        let color: UIColor
        let side: CGFloat
        let dimmed: Bool
    }

    private static var cache: [Key: UIImage] = [:]

    /// Opacity of a dimmed tile, for a row that can't be tapped right now.
    static let dimmedAlpha: CGFloat = 0.4

    static func image(symbol: String, color: UIColor, side: CGFloat, dimmed: Bool = false) -> UIImage {
        let key = Key(symbol: symbol, color: color, side: side, dimmed: dimmed)
        if let cached = cache[key] { return cached }

        // Register each variant with the scale it was drawn at; without it
        // the asset hands back the image measured in pixels, not points.
        let format = UIGraphicsImageRendererFormat.preferred()
        let asset = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection { traits in
                traits.userInterfaceStyle = style
                traits.displayScale = format.scale
            }
            asset.register(
                draw(
                    symbol: symbol, color: color.resolvedColor(with: traits), side: side,
                    alpha: dimmed ? dimmedAlpha : 1, format: format
                ),
                with: traits
            )
        }
        let image = asset.image(with: UITraitCollection { traits in
            traits.userInterfaceStyle = UITraitCollection.current.userInterfaceStyle == .dark ? .dark : .light
            traits.displayScale = format.scale
        })
        cache[key] = image
        return image
    }

    private static func draw(
        symbol: String, color: UIColor, side: CGFloat, alpha: CGFloat, format: UIGraphicsImageRendererFormat
    ) -> UIImage {
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        let renderer = UIGraphicsImageRenderer(size: rect.size, format: format)
        return renderer.image { context in
            // Fade tile and glyph together, so the glyph doesn't show the
            // tile through it.
            context.cgContext.setAlpha(alpha)
            context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
            defer { context.cgContext.endTransparencyLayer() }
            color.setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: side * 0.225).fill()

            let configuration = UIImage.SymbolConfiguration(pointSize: side * 0.55, weight: .semibold)
            guard let glyph = UIImage(systemName: symbol, withConfiguration: configuration)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) else { return }
            // Wide symbols (e.g. the stacked cards) are shrunk to fit the
            // same box as square ones, so every glyph looks the same size.
            let box = side * 0.68
            let scale = min(1, box / max(glyph.size.width, glyph.size.height))
            let size = CGSize(width: glyph.size.width * scale, height: glyph.size.height * scale)
            glyph.draw(in: CGRect(
                x: (side - size.width) / 2, y: (side - size.height) / 2,
                width: size.width, height: size.height
            ))
        }
    }
}
