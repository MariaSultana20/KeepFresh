import UIKit
import XCTest
@testable import KeepFresh

@MainActor
final class AdaptiveSegmentedControlTests: XCTestCase {

    private let titles = ["All", "Expired", "Expiring Soon", "Good"]

    private func makeControl(width: CGFloat) -> AdaptiveSegmentedControl {
        let control = AdaptiveSegmentedControl(titles: titles, menuLabel: "Status")
        control.frame = CGRect(x: 0, y: 0, width: width, height: 44)
        control.layoutIfNeeded()
        return control
    }

    // MARK: Segments vs. menu

    func test_showsSegments_whenTitlesFit() {
        let control = makeControl(width: 600)
        XCTAssertFalse(control.isShowingMenu)
        XCTAssertFalse(control.segmentedControl.isHidden)
        XCTAssertTrue(control.menuButton.isHidden)
    }

    func test_showsMenu_whenTitlesDontFit() {
        let control = makeControl(width: 120)
        XCTAssertTrue(control.isShowingMenu)
        XCTAssertTrue(control.segmentedControl.isHidden)
        XCTAssertFalse(control.menuButton.isHidden)
    }

    func test_switchesBackToSegments_whenWidthGrows() {
        let control = makeControl(width: 120)
        control.frame.size.width = 600
        control.layoutIfNeeded()
        XCTAssertFalse(control.isShowingMenu)
    }

    // MARK: Selection

    func test_userSelection_updatesBothAndSendsValueChanged() {
        let control = makeControl(width: 120)
        let recorder = EventRecorder()
        control.addTarget(recorder, action: #selector(EventRecorder.record), for: .valueChanged)

        control.selectFromUser(2)

        XCTAssertEqual(recorder.count, 1)
        XCTAssertEqual(control.segmentedControl.selectedSegmentIndex, 2)
        XCTAssertEqual(control.menuButton.configuration?.title, "Status: Expiring Soon")
        let states = control.menuButton.menu?.children.compactMap { ($0 as? UIAction)?.state }
        XCTAssertEqual(states, [.off, .off, .on, .off])
    }

    func test_reselectingCurrentOption_sendsNothing() {
        let control = makeControl(width: 120)
        let recorder = EventRecorder()
        control.addTarget(recorder, action: #selector(EventRecorder.record), for: .valueChanged)

        control.selectFromUser(0)
        control.selectFromUser(9)

        XCTAssertEqual(recorder.count, 0)
        XCTAssertEqual(control.selectedSegmentIndex, 0)
    }

    func test_programmaticSelection_updatesMenuWithoutSendingValueChanged() {
        let control = makeControl(width: 120)
        let recorder = EventRecorder()
        control.addTarget(recorder, action: #selector(EventRecorder.record), for: .valueChanged)

        control.selectedSegmentIndex = 3

        XCTAssertEqual(recorder.count, 0)
        XCTAssertEqual(control.menuButton.configuration?.title, "Status: Good")
        XCTAssertEqual(control.menuButton.accessibilityValue, "Good")
    }

    // MARK: Menu images

    func test_menuImages_attachToMatchingOptions_andSurviveSelection() {
        let control = makeControl(width: 120)
        let dot = UIImage(systemName: "circle.fill")
        control.menuImages = [nil, dot, dot, dot]

        control.selectFromUser(1)

        let images = control.menuButton.menu?.children.map { ($0 as? UIAction)?.image }
        XCTAssertEqual(images?.map { $0 != nil }, [false, true, true, true])
    }
}

private final class EventRecorder: NSObject {
    private(set) var count = 0
    @objc func record() { count += 1 }
}
