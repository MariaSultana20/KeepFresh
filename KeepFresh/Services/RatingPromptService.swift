import Foundation

/// Remembers which app version last asked for a rating.
@MainActor
protocol RatingPromptStore: AnyObject {
    var lastPromptedVersion: String? { get set }
}

/// Kept apart from `AppSettings` on purpose: it isn't a preference, and
/// Erase All Data shouldn't make the app ask the same person again.
@MainActor
final class UserDefaultsRatingPromptStore: RatingPromptStore {
    nonisolated static let defaultKey = "ratingPrompt.lastPromptedVersion"

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = UserDefaultsRatingPromptStore.defaultKey) {
        self.defaults = defaults
        self.key = key
    }

    var lastPromptedVersion: String? {
        get { defaults.string(forKey: key) }
        set { defaults.set(newValue, forKey: key) }
    }
}

@MainActor
final class InMemoryRatingPromptStore: RatingPromptStore {
    var lastPromptedVersion: String?

    init(lastPromptedVersion: String? = nil) {
        self.lastPromptedVersion = lastPromptedVersion
    }
}

/// Shows the system's rating prompt.
@MainActor
protocol ReviewRequesting: AnyObject {
    /// Returns false, without asking, when now is a bad moment (a sheet is
    /// open, or the app isn't in front). iOS decides whether the prompt
    /// really appears and doesn't say, so true only means "asked".
    func requestReview() -> Bool
}

/// Decides when to ask for an App Store rating: just after an item is
/// added, once the user has added a few over a few days, and at most once
/// per app version.
@MainActor
final class RatingPromptService {

    static let requiredItems = 3
    /// Days since the first item was added.
    static let requiredDays = 3
    /// Lets the user see the saved item before the prompt covers it.
    static let pauseAfterAdding: Duration = .seconds(2)

    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    private let store: RatingPromptStore
    private let requester: ReviewRequesting
    private let appVersion: String
    private let calendar: () -> Calendar
    private let now: () -> Date

    init(
        itemRepository: ItemRepository,
        eventRepository: ItemEventRepository,
        store: RatingPromptStore,
        requester: ReviewRequesting,
        appVersion: String,
        calendar: @escaping () -> Calendar = { .current },
        now: @escaping () -> Date = Date.init
    ) {
        self.itemRepository = itemRepository
        self.eventRepository = eventRepository
        self.store = store
        self.requester = requester
        self.appVersion = appVersion
        self.calendar = calendar
        self.now = now
    }

    /// Call after an item was added. When the moment is bad nothing is
    /// remembered, so the next added item tries again.
    func askIfDue() async {
        guard store.lastPromptedVersion != appVersion else { return }
        // Nobody is waiting for this, so a failed read just means not now.
        guard let items = try? await itemRepository.fetchAll(),
              let events = try? await eventRepository.allEvents(),
              isDue(items: items, events: events) else { return }
        // Again after the reads: another call may have asked meanwhile.
        guard store.lastPromptedVersion != appVersion, requester.requestReview() else { return }
        store.lastPromptedVersion = appVersion
    }

    /// Items that were used up or thrown away have left the stock, so the
    /// history fills them in. Deleted ones (mistakes) don't count.
    private func isDue(items: [Item], events: [ItemEvent]) -> Bool {
        let added = Set(items.map(\.id)).union(events.map(\.itemID))
        guard added.count >= Self.requiredItems,
              let first = (items.map(\.createdAt) + events.map(\.date)).min() else { return false }
        let calendar = calendar()
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: now())
        ).day ?? 0
        return days >= Self.requiredDays
    }
}
