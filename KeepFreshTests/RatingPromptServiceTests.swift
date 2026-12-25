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

    private func event(_ kind: ItemEvent.Kind, daysAgo: Int) -> ItemEvent {
        ItemEvent(
            itemID: UUID(), itemName: "Milk", category: "Dairy", quantity: 1, unit: .liter, kind: kind,
            date: calendar.date(byAdding: .day, value: -daysAgo, to: now)!,
            statusAtEvent: .good, daysFromExpiry: 8
        )
    }

    private func uses(_ count: Int, firstDaysAgo: Int) -> [ItemEvent] {
        (0..<count).map { event(.used, daysAgo: $0 == 0 ? firstDaysAgo : 0) }
    }

    private func makeService(_ events: [ItemEvent], version: String = "1.0") -> RatingPromptService {
        RatingPromptService(
            eventRepository: InMemoryItemEventRepository(seedEvents: events), store: store,
            requester: requester, appVersion: version, calendar: { [calendar] in calendar }, now: { [now] in now }
        )
    }

    // MARK: When to ask

    func test_asksAtTheFifthUse_andRemembersTheVersion() async {
        await makeService(uses(5, firstDaysAgo: 3)).askIfDue()

        XCTAssertEqual(requester.requestCount, 1)
        XCTAssertEqual(store.lastPromptedVersion, "1.0")
    }

    func test_doesNotAsk_afterFourUses() async {
        await makeService(uses(4, firstDaysAgo: 30)).askIfDue()

        XCTAssertEqual(requester.requestCount, 0)
        XCTAssertNil(store.lastPromptedVersion)
    }

    func test_thrownAwayItems_doNotCountAsUses() async {
        let discarded = (0..<5).map { _ in event(.discarded, daysAgo: 10) }

        await makeService(uses(4, firstDaysAgo: 10) + discarded).askIfDue()

        XCTAssertEqual(requester.requestCount, 0)
    }

    func test_doesNotAsk_inTheFirstDays() async {
        await makeService(uses(8, firstDaysAgo: 2)).askIfDue()

        XCTAssertEqual(requester.requestCount, 0)
    }

    func test_doesNotAsk_withNoHistory() async {
        await makeService([]).askIfDue()

        XCTAssertEqual(requester.requestCount, 0)
    }

    // MARK: How often

    func test_asksOncePerVersion() async {
        let events = uses(6, firstDaysAgo: 5)
        let service = makeService(events)

        await service.askIfDue()
        await service.askIfDue()
        XCTAssertEqual(requester.requestCount, 1)

        await makeService(events, version: "1.1").askIfDue()
        XCTAssertEqual(requester.requestCount, 2)
        XCTAssertEqual(store.lastPromptedVersion, "1.1")
    }

    func test_badMoment_isNotRemembered_soTheNextUseAsks() async {
        let service = makeService(uses(5, firstDaysAgo: 3))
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

    // MARK: After the Undo toast

    /// Uses or throws away one item with four uses already in the history.
    private func consumeFifth(_ kind: ItemEvent.Kind, toastDuration: TimeInterval) async throws
        -> (toasts: ToastPresenter, host: UIView, history: InMemoryItemEventRepository) {
        let item = Item(
            name: "Eggs", category: "Dairy", quantity: 1, unit: .piece,
            purchaseDate: now, expiryDate: now, reminderDaysBefore: 1
        )
        let items = InMemoryItemRepository(seedItems: [item])
        // One extra when throwing away, so only the kind can stop the prompt.
        let history = InMemoryItemEventRepository(seedEvents: uses(kind == .used ? 4 : 5, firstDaysAgo: 5))
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
        let toasts = ToastPresenter(hostView: host)
        toasts.displayDuration = { toastDuration }
        let actions = ItemConsumptionActions(
            service: ItemConsumptionService(itemRepository: items, eventRepository: history, now: { [now] in now }),
            toastPresenter: toasts,
            ratingPrompt: RatingPromptService(
                eventRepository: history, store: store, requester: requester, appVersion: "1.0",
                calendar: { [calendar] in calendar }, now: { [now] in now }
            ),
            notificationCenter: NotificationCenter()
        )
        try await actions.consume(item, kind: kind)
        return (toasts, host, history)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    }

    func test_used_asksOnlyOnceTheToastHasGone() async throws {
        let (toasts, host, _) = try await consumeFifth(.used, toastDuration: 0.2)
        XCTAssertNotNil(toasts.currentToast)
        XCTAssertEqual(requester.requestCount, 0)

        try await waitUntil { requester.requestCount > 0 }

        XCTAssertEqual(requester.requestCount, 1)
        XCTAssertNil(toasts.currentToast)
        withExtendedLifetime(host) {}
    }

    func test_thrownAway_neverAsks() async throws {
        let (toasts, host, _) = try await consumeFifth(.discarded, toastDuration: 0.05)

        try await waitUntil { toasts.currentToast == nil }
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertNil(toasts.currentToast)
        XCTAssertEqual(requester.requestCount, 0)
        withExtendedLifetime(host) {}
    }

    func test_toastReplacedOrDismissed_doesNotRunItsTimeout() async throws {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
        let toasts = ToastPresenter(hostView: host)
        toasts.displayDuration = { 0.05 }
        var timeouts: [String] = []

        toasts.show(message: "First", actions: []) { timeouts.append("first") }
        toasts.show(message: "Second", actions: []) { timeouts.append("second") }
        try await waitUntil { !timeouts.isEmpty }
        // What a button tap (Undo, Add to List) does before its action.
        toasts.show(message: "Third", actions: []) { timeouts.append("third") }
        toasts.dismissCurrent(animated: true)
        try await Task.sleep(for: .milliseconds(150))

        XCTAssertEqual(timeouts, ["second"])
    }
}
