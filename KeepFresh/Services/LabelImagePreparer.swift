import ImageIO
import UIKit

/// Gets a photo ready for text recognition: shrinks it to at most
/// `maximumLongSide` pixels (faster, less memory, no loss for printed text)
/// and tells Vision which way up it is. A sideways photo read as if it were
/// upright is the most common reason a scan finds nothing.
enum LabelImagePreparer {

    static let maximumLongSide: CGFloat = 2000

    struct Prepared {
        let image: CGImage
        let orientation: CGImagePropertyOrientation
    }

    /// `size` scaled down to fit `maximumLongSide`, keeping its shape.
    /// Never scales up.
    static func targetSize(for size: CGSize, maximumLongSide: CGFloat = maximumLongSide) -> CGSize {
        let longSide = max(size.width, size.height)
        guard longSide > maximumLongSide, longSide > 0 else { return size }
        let scale = maximumLongSide / longSide
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    /// UIKit's orientation in Vision's terms (the raw values differ).
    static func visionOrientation(_ orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }

    /// The photo upright, shrunk like `prepare`: what the small-print
    /// read cuts into parts.
    static func prepareUpright(_ image: UIImage) -> CGImage? {
        let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard pixelSize.width >= 1, pixelSize.height >= 1 else { return nil }
        if image.imageOrientation == .up, targetSize(for: pixelSize) == pixelSize, let cgImage = image.cgImage {
            return cgImage
        }
        return render(image, size: targetSize(for: pixelSize))
    }

    // MARK: - Small print

    /// One part of the photo for the small-print read, enlarged.
    struct Tile {
        let image: CGImage
        /// Top-left corner of the part, as a fraction of the photo.
        let origin: CGPoint

        /// A Vision box in this part (normalised, origin bottom left) as a
        /// box in the whole photo.
        func boxInWhole(_ box: CGRect) -> CGRect {
            LabelImagePreparer.boxInWhole(box, tileOrigin: origin)
        }
    }

    /// Each part is this fraction of the photo's width and height.
    static let tileSide: CGFloat = 0.6
    /// The four corners and the centre: every point of the photo is in at
    /// least one part, and text near a seam is whole in another.
    static let tileOrigins: [CGPoint] = [
        CGPoint(x: 0, y: 0), CGPoint(x: 0.4, y: 0), CGPoint(x: 0, y: 0.4),
        CGPoint(x: 0.4, y: 0.4), CGPoint(x: 0.2, y: 0.2),
    ]

    static func boxInWhole(_ box: CGRect, tileOrigin: CGPoint) -> CGRect {
        CGRect(
            x: tileOrigin.x + box.minX * tileSide,
            y: (1 - tileOrigin.y - tileSide) + box.minY * tileSide,
            width: box.width * tileSide,
            height: box.height * tileSide
        )
    }

    /// The overlapping parts of an upright image, each scaled so its long
    /// side is `maximumLongSide`: small print gets more pixels per letter.
    static func tiles(of image: CGImage) -> [Tile] {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        return tileOrigins.compactMap { origin in
            let rect = CGRect(x: origin.x * width, y: origin.y * height,
                              width: tileSide * width, height: tileSide * height).integral
            guard let part = image.cropping(to: rect) else { return nil }
            let partSize = CGSize(width: part.width, height: part.height)
            let scale = maximumLongSide / max(partSize.width, partSize.height)
            let size = CGSize(width: (partSize.width * scale).rounded(), height: (partSize.height * scale).rounded())
            guard let enlarged = render(UIImage(cgImage: part), size: size) else { return nil }
            return Tile(image: enlarged, origin: origin)
        }
    }

    /// Draws `image` upright at `size` pixels.
    private static func render(_ image: UIImage, size: CGSize) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }.cgImage
    }

    /// The pixels Vision should read, or nil for an image with no bitmap.
    static func prepare(_ image: UIImage) -> Prepared? {
        let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let target = targetSize(for: pixelSize)
        guard target != pixelSize else {
            guard let cgImage = image.cgImage else { return nil }
            return Prepared(image: cgImage, orientation: visionOrientation(image.imageOrientation))
        }
        // Redrawing applies the orientation, so the result is upright.
        guard let cgImage = render(image, size: target) else { return nil }
        return Prepared(image: cgImage, orientation: .up)
    }
}
