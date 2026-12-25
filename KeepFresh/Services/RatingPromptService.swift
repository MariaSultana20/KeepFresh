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

/// Decides when to ask for an App Store rating: once the user has marked a
/// few items as Used over a few days, and at most once per app version.
///
/// Both counts come from the history, so an undone use doesn't count and
/// Used It on a reminder does.
@MainActor
final class RatingPromptService {

    static let requiredUses = 5
    /// Days since the first history record.
    static let requiredDays = 3

    private let eventRepository: ItemEventRepository
    private let store: RatingPromptStore
    private let requester: ReviewRequesting
    private let appVersion: String
    private let calendar: () -> Calendar
    private let now: () -> Date

    init(
        eventRepository: ItemEventRepository,
        store: RatingPromptStore,
        requester: ReviewRequesting,
        appVersion: String,
        calendar: @escaping () -> Calendar = { .current },
        now: @escaping () -> Date = Date.init
    ) {
        self.eventRepository = eventRepository
        self.store = store
        self.requester = requester
        self.appVersion = appVersion
        self.calendar = calendar
        self.now = now
    }

    /// Asks if it's time. When the moment is bad nothing is remembered, so
    /// the next Used item tries again.
    func askIfDue() async {
        guard store.lastPromptedVersion != appVersion else { return }
        // Nobody is waiting for this, so a failed read just means not now.
        guard let events = try? await eventRepository.allEvents(), isDue(events) else { return }
        // Again after the read: another call may have asked meanwhile.
        guard store.lastPromptedVersion != appVersion, requester.requestReview() else { return }
        store.lastPromptedVersion = appVersion
    }

    private func isDue(_ events: [ItemEvent]) -> Bool {
        guard events.count(where: { $0.kind == .used }) >= Self.requiredUses,
              let first = events.map(\.date).min() else { return false }
        let calendar = calendar()
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: now())
        ).day ?? 0
        return days >= Self.requiredDays
    }
}
