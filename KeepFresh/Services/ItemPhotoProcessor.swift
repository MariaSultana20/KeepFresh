import UIKit

/// Turns a photo the user took or picked into the bytes stored on an item.
///
/// Camera photos are 12–48 MP and several MB each; an item only ever shows
/// its photo in a small chip or a card-width well. So the image is shrunk
/// to `maxPixelSize` on its long edge and stored as JPEG, which keeps each
/// photo around 100–200 KB, the store small and scrolling smooth.
///
/// Drawing through `UIGraphicsImageRenderer` also bakes in the photo's EXIF
/// orientation, so a portrait camera shot never shows up sideways later.
enum ItemPhotoProcessor {

    /// Long-edge size, in pixels, of a stored item photo.
    static let maxPixelSize: CGFloat = 1024
    /// JPEG quality: visually clean at display sizes, a fraction of the bytes.
    static let compressionQuality: CGFloat = 0.7

    /// Resized JPEG bytes for `image`, or nil if it has no pixels or can't
    /// be encoded. Never upscales a photo that's already small.
    static func storedPhotoData(from image: UIImage, maxPixelSize: CGFloat = maxPixelSize) -> Data? {
        let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard pixelSize.width > 0, pixelSize.height > 0 else { return nil }

        let target = targetSize(for: pixelSize, maxPixelSize: maxPixelSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1 // `target` is already in pixels
        format.opaque = true // JPEG has no alpha; skip the transparent buffer
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.jpegData(withCompressionQuality: compressionQuality) { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// `size` scaled down to fit `maxPixelSize` on its long edge, keeping
    /// the aspect ratio and rounding to whole pixels. Unchanged if it
    /// already fits.
    static func targetSize(for size: CGSize, maxPixelSize: CGFloat = maxPixelSize) -> CGSize {
        let longEdge = max(size.width, size.height)
        guard longEdge > maxPixelSize else { return size }
        let ratio = maxPixelSize / longEdge
        return CGSize(
            width: max(1, (size.width * ratio).rounded()),
            height: max(1, (size.height * ratio).rounded())
        )
    }
}
