import ImageIO
import UIKit
import XCTest
@testable import KeepFresh

final class LabelImagePreparerTests: XCTestCase {

    func test_largePhoto_shrinksToLongSide_keepingShape() {
        XCTAssertEqual(LabelImagePreparer.targetSize(for: CGSize(width: 4032, height: 3024)), CGSize(width: 2000, height: 1500))
        XCTAssertEqual(LabelImagePreparer.targetSize(for: CGSize(width: 3024, height: 4032)), CGSize(width: 1500, height: 2000))
    }

    func test_tileBox_mapsBackToWholePhoto() {
        // Bottom-left corner of the top-left part: 40% up from the bottom.
        let corner = LabelImagePreparer.boxInWhole(CGRect(x: 0, y: 0, width: 1, height: 1), tileOrigin: .zero)
        XCTAssertEqual(corner.minX, 0, accuracy: 1e-9)
        XCTAssertEqual(corner.minY, 0.4, accuracy: 1e-9)
        XCTAssertEqual(corner.width, 0.6, accuracy: 1e-9)
        // The centre of the bottom-right part is 70% across, 30% up.
        let centre = LabelImagePreparer.boxInWhole(CGRect(x: 0.5, y: 0.5, width: 0, height: 0),
                                                   tileOrigin: CGPoint(x: 0.4, y: 0.4))
        XCTAssertEqual(centre.minX, 0.7, accuracy: 1e-9)
        XCTAssertEqual(centre.minY, 0.3, accuracy: 1e-9)
    }

    func test_tiles_fivePartsEnlarged() throws {
        let photo = try XCTUnwrap(Self.image(size: CGSize(width: 1000, height: 500)).cgImage)
        let tiles = LabelImagePreparer.tiles(of: photo)
        XCTAssertEqual(tiles.count, 5)
        XCTAssertEqual(tiles.map(\.image.width), Array(repeating: 2000, count: 5))
        XCTAssertEqual(tiles.map(\.image.height), Array(repeating: 1000, count: 5))
    }

    func test_prepareUpright_appliesOrientation() throws {
        let upright = Self.image(size: CGSize(width: 100, height: 50))
        let sideways = UIImage(cgImage: try XCTUnwrap(upright.cgImage), scale: 1, orientation: .right)
        let prepared = try XCTUnwrap(LabelImagePreparer.prepareUpright(sideways))
        XCTAssertEqual(prepared.width, 50)
        XCTAssertEqual(prepared.height, 100)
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
