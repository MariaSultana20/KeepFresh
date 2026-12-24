import ImageIO
import UIKit
import XCTest
@testable import KeepFresh

final class LabelImagePreparerTests: XCTestCase {

    func test_largePhoto_shrinksToLongSide_keepingShape() {
        XCTAssertEqual(LabelImagePreparer.targetSize(for: CGSize(width: 4032, height: 3024)), CGSize(width: 2000, height: 1500))
        XCTAssertEqual(LabelImagePreparer.targetSize(for: CGSize(width: 3024, height: 4032)), CGSize(width: 1500, height: 2000))
    }

    func test_smallPhoto_neverScaledUp() {
        XCTAssertEqual(LabelImagePreparer.targetSize(for: CGSize(width: 800, height: 600)), CGSize(width: 800, height: 600))
    }

    func test_orientationMapsByMeaningNotRawValue() {
        XCTAssertEqual(LabelImagePreparer.visionOrientation(.up), .up)
        XCTAssertEqual(LabelImagePreparer.visionOrientation(.right), .right)
        XCTAssertEqual(LabelImagePreparer.visionOrientation(.left), .left)
        XCTAssertEqual(LabelImagePreparer.visionOrientation(.downMirrored), .downMirrored)
    }

    func test_smallImage_keepsItsOrientation() throws {
        let upright = Self.image(size: CGSize(width: 100, height: 50))
        let sideways = UIImage(cgImage: try XCTUnwrap(upright.cgImage), scale: 1, orientation: .right)
        let prepared = try XCTUnwrap(LabelImagePreparer.prepare(sideways))
        XCTAssertEqual(prepared.orientation, .right)
        XCTAssertEqual(prepared.image.width, 100)
    }

    func test_largeImage_isRedrawnUpright() throws {
        let upright = Self.image(size: CGSize(width: 4000, height: 1000))
        let sideways = UIImage(cgImage: try XCTUnwrap(upright.cgImage), scale: 1, orientation: .right)
        let prepared = try XCTUnwrap(LabelImagePreparer.prepare(sideways))
        XCTAssertEqual(prepared.orientation, .up)
        // Shown sideways the photo is 1000 × 4000, so upright it's 500 × 2000.
        XCTAssertEqual(prepared.image.width, 500)
        XCTAssertEqual(prepared.image.height, 2000)
    }

    static func image(size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}
