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

    /// The pixels Vision should read, or nil for an image with no bitmap.
    static func prepare(_ image: UIImage) -> Prepared? {
        let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let target = targetSize(for: pixelSize)
        guard target != pixelSize else {
            guard let cgImage = image.cgImage else { return nil }
            return Prepared(image: cgImage, orientation: visionOrientation(image.imageOrientation))
        }
        // Redrawing applies the orientation, so the result is upright.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let cgImage = resized.cgImage else { return nil }
        return Prepared(image: cgImage, orientation: .up)
    }
}
