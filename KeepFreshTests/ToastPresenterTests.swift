import XCTest
@testable import KeepFresh

/// Where a toast sits, and that it moves when the tab bar comes or goes
/// while it is showing.
@MainActor
final class ToastPresenterTests: XCTestCase {

    private let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
    private let bar = UIView(frame: CGRect(x: 0, y: 720, width: 390, height: 80))
    private var isBarShown = true
    private lazy var presenter = ToastPresenter(hostView: host)

    override func setUp() async throws {
        host.addSubview(bar)
        presenter.anchorView = { [unowned self] in isBarShown ? bar : nil }
    }

    private func toastBottom() throws -> CGFloat {
        host.layoutIfNeeded()
        return try XCTUnwrap(presenter.currentToast).center.y + (try XCTUnwrap(presenter.currentToast)).bounds.height / 2
    }

    func test_toast_sitsAboveTheAnchor() throws {
        presenter.show(message: "Milk used")
        XCTAssertEqual(try toastBottom(), 720 - AppTheme.Spacing.sm, accuracy: 0.5)
    }

    func test_updatePosition_movesAShowingToastAboveAnAnchorThatAppears() throws {
        isBarShown = false
        presenter.show(message: "Milk used")
        XCTAssertEqual(try toastBottom(), 800 - AppTheme.Spacing.sm, accuracy: 0.5)

        isBarShown = true
        presenter.updatePosition()
        XCTAssertEqual(try toastBottom(), 720 - AppTheme.Spacing.sm, accuracy: 0.5)
    }

    func test_updatePosition_dropsToTheBottomWhenTheAnchorGoes() throws {
        presenter.show(message: "Milk used")

        isBarShown = false
        presenter.updatePosition()
        XCTAssertEqual(try toastBottom(), 800 - AppTheme.Spacing.sm, accuracy: 0.5)
    }

    func test_updatePosition_withoutAToast_doesNothing() {
        presenter.updatePosition()
        XCTAssertNil(presenter.currentToast)
    }
}
