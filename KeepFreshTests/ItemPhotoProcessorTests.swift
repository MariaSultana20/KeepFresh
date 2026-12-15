import UIKit
import XCTest
@testable import KeepFresh

final class ItemPhotoProcessorTests: XCTestCase {

    private func solidImage(width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.systemGreen.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    func test_targetSize_shrinksLandscapeToMaxOnLongEdge() {
        XCTAssertEqual(ItemPhotoProcessor.targetSize(for: CGSize(width: 4032, height: 3024)), CGSize(width: 1024, height: 768))
    }

    func test_targetSize_shrinksPortraitToMaxOnLongEdge() {
        XCTAssertEqual(ItemPhotoProcessor.targetSize(for: CGSize(width: 3024, height: 4032)), CGSize(width: 768, height: 1024))
    }

    func test_targetSize_neverUpscales() {
        XCTAssertEqual(ItemPhotoProcessor.targetSize(for: CGSize(width: 300, height: 200)), CGSize(width: 300, height: 200))
    }

    func test_storedPhotoData_isJPEGAtTheShrunkSize() throws {
        let data = try XCTUnwrap(ItemPhotoProcessor.storedPhotoData(from: solidImage(width: 2048, height: 1536)))

        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8]) // JPEG start-of-image marker
        let decoded = try XCTUnwrap(UIImage(data: data))
        XCTAssertEqual(decoded.size.width * decoded.scale, 1024)
        XCTAssertEqual(decoded.size.height * decoded.scale, 768)
    }

    func test_storedPhotoData_emptyImage_isNil() {
        XCTAssertNil(ItemPhotoProcessor.storedPhotoData(from: UIImage()))
    }
}
