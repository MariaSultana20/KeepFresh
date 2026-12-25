import Foundation

/// What this install has already shown a new user, so each introduction
/// appears once.
///
/// Kept apart from `AppSettings` on purpose: settings travel in backups, and
/// importing someone's old backup must not bring the welcome screen back.
@MainActor
protocol FirstRunStore: AnyObject {
    /// The welcome screen was finished.
    var hasSeenWelcome: Bool { get set }
    /// The "Turn on reminders?" sheet was shown, whatever the answer.
    var hasOfferedReminders: Bool { get set }
    /// Back to a new install (Erase All Data).
    func reset()
}

extension FirstRunStore {
    func reset() {
        hasSeenWelcome = false
        hasOfferedReminders = false
    }
}

@MainActor
final class UserDefaultsFirstRunStore: FirstRunStore {
    private enum Key {
        static let hasSeenWelcome = "firstRun.hasSeenWelcome"
        static let hasOfferedReminders = "firstRun.hasOfferedReminders"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasSeenWelcome: Bool {
        get { defaults.bool(forKey: Key.hasSeenWelcome) }
        set { defaults.set(newValue, forKey: Key.hasSeenWelcome) }
    }

    var hasOfferedReminders: Bool {
        get { defaults.bool(forKey: Key.hasOfferedReminders) }
        set { defaults.set(newValue, forKey: Key.hasOfferedReminders) }
    }
}

/// Test / demo store: nothing is saved.
@MainActor
final class InMemoryFirstRunStore: FirstRunStore {
    var hasSeenWelcome: Bool
    var hasOfferedReminders: Bool

    init(hasSeenWelcome: Bool = false, hasOfferedReminders: Bool = false) {
        self.hasSeenWelcome = hasSeenWelcome
        self.hasOfferedReminders = hasOfferedReminders
    }

    /// Everything already shown: demo, screenshot and most UI test runs
    /// start straight in the app.
    static func completed() -> InMemoryFirstRunStore {
        InMemoryFirstRunStore(hasSeenWelcome: true, hasOfferedReminders: true)
    }
}
