import XCTest
@testable import KeepFresh

final class ItemNameKeyTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")

    private func key(_ name: String) -> String {
        ItemNameKey.key(for: name, locale: locale)
    }

    func test_trimsAndCollapsesWhitespace() {
        XCTAssertEqual(key("  Greek \t  Yogurt \n"), "greek yogurt")
    }

    func test_ignoresCase() {
        XCTAssertEqual(key("MILK"), key("milk"))
    }

    func test_ignoresDiacritics() {
        XCTAssertEqual(key("Crème Fraîche"), "creme fraiche")
    }

    func test_emptyAndWhitespaceOnly_giveEmptyKey() {
        XCTAssertEqual(key(""), "")
        XCTAssertEqual(key("   "), "")
    }

    func test_keepsEmoji() {
        XCTAssertEqual(key("🥛 Milk"), "🥛 milk")
    }

    func test_isNotPluralAware() {
        XCTAssertNotEqual(key("Egg"), key("Eggs"))
    }
}
