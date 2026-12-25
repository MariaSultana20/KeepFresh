import XCTest

extension XCUIElement {
    /// Fails the test if the element hasn't appeared within `timeout`.
    @discardableResult
    func waitToExist(
        timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line
    ) -> XCUIElement {
        XCTAssertTrue(waitForExistence(timeout: timeout), "Never appeared: \(self)", file: file, line: line)
        return self
    }

    /// Waits for the element, then taps it.
    func waitAndTap(timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line) {
        guard waitForExistence(timeout: timeout) else {
            XCTFail("Never appeared, so not tapped: \(self)", file: file, line: line)
            return
        }
        tap()
    }

    /// True once the element is gone, false if it's still there after `timeout`.
    func waitToDisappear(timeout: TimeInterval = 5) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: self)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    /// True once the element's value equals `value`.
    func waitForValue(_ value: String, timeout: TimeInterval = 5) -> Bool {
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: self)
        return XCTWaiter().wait(for: [match], timeout: timeout) == .completed
    }

    /// Replaces a text field's contents with `text`.
    func clearAndType(_ text: String) {
        tap()
        if let current = value as? String, !current.isEmpty, current != placeholderValue {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }
}

extension XCUIApplication {
    /// Swipes up on `container` (the app when nil) until `element` can be
    /// tapped. Returns whether it got there within `maxSwipes`.
    @discardableResult
    func scrollUntilHittable(_ element: XCUIElement, in container: XCUIElement? = nil, maxSwipes: Int = 8) -> Bool {
        let scroller = container ?? self
        for _ in 0..<maxSwipes {
            if element.exists && element.isHittable { return true }
            scroller.swipeUp(velocity: .slow)
        }
        return element.exists && element.isHittable
    }

    /// Scrolls the frontmost table until `element` appears (max 5 swipes).
    func swipeUpUntil(_ element: XCUIElement) -> Bool {
        for _ in 0..<5 where !element.exists {
            tables.firstMatch.swipeUp()
        }
        return element.exists
    }
}
