import UIKit
import XCTest
@testable import KeepFresh

/// The Custom reminder segment reopens its editor when re-tapped, which
/// depends on `segmentIndex(at:)` finding the segment under a tap even
/// though segments are sized by their content.
@MainActor
final class ReselectableSegmentedControlTests: XCTestCase {

    private var window: UIWindow!
    private var control: ReselectableSegmentedControl!

    override func setUp() async throws {
        // Same titles and sizing as the editor's Remind Me Before control:
        // the short "1d"…"30d" segments are narrower than "On day" and "Custom".
        control = ReselectableSegmentedControl(items: ["On day", "1d", "3d", "7d", "14d", "30d", "Custom"])
        control.apportionsSegmentWidthsByContent = true
        control.frame = CGRect(x: 24, y: 100, width: 342, height: 32)
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        window.addSubview(control)
        window.isHidden = false
        control.layoutIfNeeded()
    }

    override func tearDown() async throws {
        window.isHidden = true
        window = nil
        control = nil
    }

    func test_segmentsAreNotEqualWidth() {
        // Guards the premise: with equal widths the old arithmetic was right.
        let custom = segmentFrame(6)
        XCTAssertGreaterThan(custom.width, control.bounds.width / 7 + 5)
    }

    func test_leftEdgeOfCustomIsCustom() {
        let custom = segmentFrame(6)
        XCTAssertEqual(control.segmentIndex(at: CGPoint(x: custom.minX + 2, y: 16)), 6)
        XCTAssertEqual(control.segmentIndex(at: CGPoint(x: custom.midX, y: 16)), 6)
        XCTAssertEqual(control.segmentIndex(at: CGPoint(x: control.bounds.maxX - 1, y: 16)), 6)
    }

    func test_pointJustLeftOfCustomIsThirtyDays() {
        let custom = segmentFrame(6)
        XCTAssertEqual(control.segmentIndex(at: CGPoint(x: custom.minX - 2, y: 16)), 5)
    }

    func test_firstSegmentStartsAtTheLeadingEdge() {
        XCTAssertEqual(control.segmentIndex(at: CGPoint(x: 0, y: 16)), 0)
        XCTAssertEqual(control.segmentIndex(at: CGPoint(x: segmentFrame(1).midX, y: 16)), 1)
    }

    /// A segment's frame in the control's coordinates, from its
    /// accessibility frame (screen coordinates).
    private func segmentFrame(_ index: Int, file: StaticString = #filePath, line: UInt = #line) -> CGRect {
        guard control.accessibilityElementCount() == control.numberOfSegments,
              let element = control.accessibilityElement(at: index) as? NSObject
        else {
            XCTFail("No accessibility element for segment \(index)", file: file, line: line)
            return .zero
        }
        let screenFrame = element.accessibilityFrame
        let controlOnScreen = UIAccessibility.convertToScreenCoordinates(control.bounds, in: control)
        return screenFrame.offsetBy(dx: -controlOnScreen.minX, dy: -controlOnScreen.minY)
    }
}
