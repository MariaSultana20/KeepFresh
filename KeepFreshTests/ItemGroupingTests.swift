import XCTest
@testable import KeepFresh

final class ItemGroupingTests: XCTestCase {

    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ name: String, day: Int, quantity: Double = 1, unit: Item.Unit = .piece) -> Item {
        Item(
            name: name, category: "Dairy", quantity: quantity, unit: unit,
            expiryDate: base.addingTimeInterval(Double(day) * 86_400)
        )
    }

    private func names(_ entries: [ItemsListEntry]) -> [String] {
        entries.map { entry in
            switch entry {
            case .single(let item): return item.name
            case .group(let group): return "[\(group.displayName) ×\(group.batches.count)]"
            }
        }
    }

    func test_groupFormsOnlyWithTwoOrMoreBatches() {
        let entries = ItemGrouping.entries(for: [item("Milk", day: 3), item("Eggs", day: 1)], sort: .expirySoonest)
        XCTAssertEqual(names(entries), ["Eggs", "Milk"])
    }

    func test_sameNameKeyGroupsAcrossCaseSpacingAndDiacritics() {
        let items = [item("Crème fraîche", day: 5), item("  creme   FRAICHE ", day: 2)]
        let entries = ItemGrouping.entries(for: items, sort: .expirySoonest)
        guard case .group(let group) = entries.first, entries.count == 1 else {
            return XCTFail("expected one group, got \(names(entries))")
        }
        XCTAssertEqual(group.batches.map(\.expiryDate), [items[1].expiryDate, items[0].expiryDate])
        XCTAssertEqual(group.displayName, items[1].name, "the soonest batch names the group")
    }

    func test_pluralsStaySeparate() {
        let entries = ItemGrouping.entries(for: [item("Egg", day: 1), item("Eggs", day: 2)], sort: .expirySoonest)
        XCTAssertEqual(names(entries), ["Egg", "Eggs"])
    }

    func test_soonestSort_placesGroupBySoonestBatch() {
        let items = [item("Milk", day: 10), item("Bread", day: 4), item("Milk", day: 2), item("Jam", day: 30)]
        XCTAssertEqual(names(ItemGrouping.entries(for: items, sort: .expirySoonest)), ["[Milk ×2]", "Bread", "Jam"])
    }

    func test_latestSort_placesGroupByLatestBatch() {
        let items = [item("Milk", day: 10), item("Bread", day: 4), item("Milk", day: 2), item("Jam", day: 30)]
        XCTAssertEqual(names(ItemGrouping.entries(for: items, sort: .expiryLatest)), ["Jam", "[Milk ×2]", "Bread"])
    }

    func test_nameSort_placesGroupByName() {
        let items = [item("milk", day: 1), item("Bread", day: 4), item("Milk", day: 2), item("apple", day: 30)]
        XCTAssertEqual(names(ItemGrouping.entries(for: items, sort: .nameAscending)), ["apple", "Bread", "[milk ×2]"])
    }

    func test_batchesInsideGroupAreSoonestFirst() {
        let items = [item("Milk", day: 9), item("Milk", day: 1), item("Milk", day: 5)]
        guard case .group(let group) = ItemGrouping.entries(for: items, sort: .expiryLatest).first else {
            return XCTFail("expected a group")
        }
        XCTAssertEqual(group.batches.map(\.expiryDate), [items[1], items[2], items[0]].map(\.expiryDate))
    }

    func test_total_onlyWhenAllUnitsMatch() {
        let liters = ItemsGroup(nameKey: "milk", batches: [item("Milk", day: 1, quantity: 1, unit: .liter), item("Milk", day: 2, quantity: 2.5, unit: .liter)])
        XCTAssertEqual(liters.total?.quantity, 3.5)
        XCTAssertEqual(liters.total?.unit, .liter)

        let mixed = ItemsGroup(nameKey: "milk", batches: [item("Milk", day: 1, unit: .liter), item("Milk", day: 2, unit: .milliliter)])
        XCTAssertNil(mixed.total)
    }

    func test_summary_includesTotalOnlyForMatchingUnits() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let locale = Locale(identifier: "en_US")
        let day = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 12))!
        func batch(_ quantity: Double, _ unit: Item.Unit, _ expiry: Date) -> Item {
            Item(name: "Milk", category: "Dairy", quantity: quantity, unit: unit, expiryDate: expiry)
        }
        let later = day.addingTimeInterval(86_400 * 3)
        let same = ItemsGroup(nameKey: "milk", batches: [batch(1, .liter, day), batch(3, .liter, later)])
        XCTAssertEqual(same.summary(calendar: calendar, locale: locale), "Next Dec 18 · 2 batches · 4 L")
        let mixed = ItemsGroup(nameKey: "milk", batches: [batch(1, .liter, day), batch(500, .milliliter, later)])
        XCTAssertEqual(mixed.summary(calendar: calendar, locale: locale), "Next Dec 18 · 2 batches")
    }

    func test_filteringToOneBatch_showsPlainRow() {
        // Grouping runs on the already-filtered list, so a filter that keeps
        // one batch of a product shows it as a normal row.
        let all = [item("Milk", day: -1), item("Milk", day: 20)]
        let expiredOnly = all.filter { $0.expiryDate < base }
        XCTAssertEqual(names(ItemGrouping.entries(for: expiredOnly, sort: .expirySoonest)), ["Milk"])
    }

    func test_emptyInput() {
        XCTAssertTrue(ItemGrouping.entries(for: [], sort: .expirySoonest).isEmpty)
    }

    func test_batchesNamed_and_siblings() {
        let a = item("Milk", day: 5), b = item("milk", day: 2), c = item("Bread", day: 1)
        XCTAssertEqual(ItemGrouping.batches(named: " MILK ", in: [a, b, c]).map(\.id), [b.id, a.id])
        XCTAssertEqual(ItemGrouping.siblings(of: a, in: [a, b, c]).map(\.id), [b.id])
        XCTAssertTrue(ItemGrouping.siblings(of: c, in: [a, b, c]).isEmpty)
        XCTAssertTrue(ItemGrouping.batches(named: "   ", in: [a, b, c]).isEmpty)
    }

    func test_openedBatch_sortsByEffectiveDate() {
        var opened = item("Milk", day: 30)
        opened.openedAt = base
        opened.openedShelfLifeDays = 2
        let sealed = item("Milk", day: 10)
        let items = [sealed, opened, item("Bread", day: 5)]

        let entries = ItemGrouping.entries(for: items, sort: .expirySoonest)
        XCTAssertEqual(names(entries), ["[Milk ×2]", "Bread"])
        guard case .group(let group) = entries.first else { return XCTFail("expected a group") }
        XCTAssertEqual(group.soonest.id, opened.id, "the opened batch is used first")
    }
}
