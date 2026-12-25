import XCTest
@testable import KeepFresh

@MainActor
private final class FakeReviewRequester: ReviewRequesting {
    var isGoodMoment = true
    private(set) var requestCount = 0

    func requestReview() -> Bool {
        guard isGoodMoment else { return false }
        requestCount += 1
        return true
    }
}

@MainActor
final class RatingPromptServiceTests: XCTestCase {

    private let requester = FakeReviewRequester()
    private let store = InMemoryRatingPromptStore()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(daysAgo: Int) -> Date {
        calendar.date(byAdding: .day, value: -daysAgo, to: now)!
    }

    private func item(daysAgo: Int) -> Item {
        Item(
            name: "Milk", category: "Dairy", quantity: 1, unit: .liter,
            purchaseDate: now, expiryDate: now, reminderDaysBefore: 1, createdAt: date(daysAgo: daysAgo)
        )
    }

    private func event(_ kind: ItemEvent.Kind, itemID: UUID = UUID(), daysAgo: Int) -> ItemEvent {
        ItemEvent(
            itemID: itemID, itemName: "Milk", category: "Dairy", quantity: 1, unit: .liter, kind: kind,
            date: date(daysAgo: daysAgo), statusAtEvent: .good, daysFromExpiry: 8
        )
    }

    private func makeService(_ items: [Item], events: [ItemEvent] = [], version: String = "1.0") -> RatingPromptService {
        RatingPromptService(
            itemRepository: InMemoryItemRepository(seedItems: items),
            eventRepository: InMemoryItemEventRepository(seedEvents: events), store: store,
            requester: requester, appVersion: version, calendar: { [calendar] in calendar }, now: { [now] in now }
        )
    }

    // MARK: When to ask

    func test_asksAtTheThirdItem_andRemembersTheVersion() async {
        await makeService([item(daysAgo: 3), item(daysAgo: 1), item(daysAgo: 0)]).askIfDue()

        XCTAssertEqual(requester.requestCount, 1)
        XCTAssertEqual(store.lastPromptedVersion, "1.0")
    }

    func test_doesNotAsk_afterTwoItems() async {
        await makeService([item(daysAgo: 30), item(daysAgo: 0)]).askIfDue()

        XCTAssertEqual(requester.requestCount, 0)
        XCTAssertNil(store.lastPromptedVersion)
    }

    func test_doesNotAsk_inTheFirstDays() async {
        await makeService((0..<10).map { _ in item(daysAgo: 2) }).askIfDue()

        XCTAssertEqual(requester.requestCount, 0)
    }

    func test_usedUpAndThrownAwayItems_stillCountAsAdded() async {
        await makeService(
            [item(daysAgo: 0)], events: [event(.used, daysAgo: 4), event(.discarded, daysAgo: 1)]
        ).askIfDue()

        XCTAssertEqual(requester.requestCount, 1)
    }

    func test_anItemUsedInParts_countsOnce() async {
        let milk = item(daysAgo: 10)

        await makeService(
            [milk, item(daysAgo: 0)],
            events: [event(.used, itemID: milk.id, daysAgo: 4), event(.used, itemID: milk.id, daysAgo: 2)]
        ).askIfDue()

        XCTAssertEqual(requester.requestCount, 0)
    }

    func test_doesNotAsk_withNothingAdded() async {
        await makeService([]).askIfDue()

        XCTAssertEqual(requester.requestCount, 0)
    }

    // MARK: How often

    func test_asksOncePerVersion() async {
        let items = [item(daysAgo: 5), item(daysAgo: 2), item(daysAgo: 0)]
        let service = makeService(items)

        await service.askIfDue()
        await service.askIfDue()
        XCTAssertEqual(requester.requestCount, 1)

        await makeService(items, version: "1.1").askIfDue()
        XCTAssertEqual(requester.requestCount, 2)
        XCTAssertEqual(store.lastPromptedVersion, "1.1")
    }

    func test_badMoment_isNotRemembered_soTheNextItemAsks() async {
        let service = makeService([item(daysAgo: 3), item(daysAgo: 1), item(daysAgo: 0)])
        requester.isGoodMoment = false

        await service.askIfDue()
        XCTAssertNil(store.lastPromptedVersion)

        requester.isGoodMoment = true
        await service.askIfDue()
        XCTAssertEqual(requester.requestCount, 1)
    }

    func test_userDefaultsStore_keepsTheVersion() throws {
        let suite = "RatingPromptServiceTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertNil(UserDefaultsRatingPromptStore(defaults: defaults).lastPromptedVersion)
        UserDefaultsRatingPromptStore(defaults: defaults).lastPromptedVersion = "1.0"
        XCTAssertEqual(UserDefaultsRatingPromptStore(defaults: defaults).lastPromptedVersion, "1.0")
    }
}
