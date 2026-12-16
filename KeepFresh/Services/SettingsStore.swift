import Foundation

/// Read/write access to `AppSettings`, injected into whatever needs them.
///
/// `changes()` gives every caller its own stream (multicast), so several
/// screens can observe settings at once. Each stream yields the current value
/// first, then every later change.
@MainActor
protocol SettingsStore: AnyObject {
    var settings: AppSettings { get }
    func update(_ change: (inout AppSettings) -> Void)
    func changes() -> AsyncStream<AppSettings>
    func reset()
}

/// Shared plumbing: holds the value and fans changes out to subscribers.
/// Subclasses decide where the value is persisted.
@MainActor
class BaseSettingsStore: SettingsStore {
    private(set) var settings: AppSettings
    private var continuations: [UUID: AsyncStream<AppSettings>.Continuation] = [:]

    init(initial: AppSettings) {
        settings = initial
    }

    func update(_ change: (inout AppSettings) -> Void) {
        var copy = settings
        change(&copy)
        guard copy != settings else { return }
        settings = copy
        persist(copy)
        for continuation in continuations.values {
            continuation.yield(copy)
        }
    }

    func reset() {
        update { $0 = AppSettings() }
    }

    func changes() -> AsyncStream<AppSettings> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: AppSettings.self, bufferingPolicy: .bufferingNewest(1))
        continuation.yield(settings)
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.continuations[id] = nil }
        }
        return stream
    }

    /// Override to save `settings`. Called after every real change.
    func persist(_ settings: AppSettings) {}
}

/// Production store: one JSON blob in `UserDefaults`.
@MainActor
final class UserDefaultsSettingsStore: BaseSettingsStore {
    nonisolated static let defaultKey = "settings.v1"

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = UserDefaultsSettingsStore.defaultKey) {
        self.defaults = defaults
        self.key = key
        let saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) }
        super.init(initial: saved ?? AppSettings())
    }

    override func persist(_ settings: AppSettings) {
        // Encoding a plain struct of ints/enums can't fail in practice; if it
        // ever did, the in-memory value still applies for this launch.
        guard let data = try? JSONEncoder().encode(settings) else {
            assertionFailure("AppSettings failed to encode")
            return
        }
        defaults.set(data, forKey: key)
    }
}

/// Test / demo store: nothing is saved.
@MainActor
final class InMemorySettingsStore: BaseSettingsStore {
    init(settings: AppSettings = AppSettings()) {
        super.init(initial: settings)
    }
}
