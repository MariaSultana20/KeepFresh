import XCTest
import UIKit
@testable import KeepFresh

@MainActor
final class IconTileRendererTests: XCTestCase {

    func test_image_isTheRequestedSize() {
        let image = IconTileRenderer.image(symbol: "clock.fill", color: .systemIndigo, side: 29)
        XCTAssertEqual(image.size, CGSize(width: 29, height: 29))
    }

    func test_image_isCached() {
        let first = IconTileRenderer.image(symbol: "star.fill", color: .systemYellow, side: 29)
        let second = IconTileRenderer.image(symbol: "star.fill", color: .systemYellow, side: 29)
        XCTAssertTrue(first === second)
    }

    func test_image_hasLightAndDarkVariants() throws {
        let image = IconTileRenderer.image(symbol: "bell.badge.fill", color: .systemRed, side: 29)
        let asset = try XCTUnwrap(image.imageAsset)
        let light = asset.image(with: UITraitCollection(userInterfaceStyle: .light))
        let dark = asset.image(with: UITraitCollection(userInterfaceStyle: .dark))
        XCTAssertFalse(light === dark)
    }

    func test_side_defaultTextSize_isBase() {
        let traits = UITraitCollection(preferredContentSizeCategory: .large)
        XCTAssertEqual(IconTileRenderer.side(for: traits), IconTileRenderer.baseSide)
    }

    func test_side_neverShrinksBelowBase() {
        let traits = UITraitCollection(preferredContentSizeCategory: .extraSmall)
        XCTAssertEqual(IconTileRenderer.side(for: traits), IconTileRenderer.baseSide)
    }

    func test_side_largestAccessibilitySize_isCapped() {
        let traits = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        XCTAssertEqual(IconTileRenderer.side(for: traits), IconTileRenderer.maximumSide)
    }

    func test_tileColors_mapEveryTint() {
        XCTAssertEqual(AppTheme.Color.iconTile(.expiringSoon), AppTheme.Color.expiringSoon)
        XCTAssertEqual(AppTheme.Color.iconTile(.green), AppTheme.Color.primary)
        let colors = SettingsViewModel.IconTint.allCases.map(AppTheme.Color.iconTile)
        XCTAssertEqual(Set(colors).count, colors.count, "Each tint needs its own color")
    }

    func test_image_dimmedIsADifferentImageOfTheSameSize() {
        let plain = IconTileRenderer.image(symbol: "star.fill", color: .systemYellow, side: 29)
        let dimmed = IconTileRenderer.image(symbol: "star.fill", color: .systemYellow, side: 29, dimmed: true)
        XCTAssertFalse(plain === dimmed)
        XCTAssertEqual(dimmed.size, plain.size)
    }
}
