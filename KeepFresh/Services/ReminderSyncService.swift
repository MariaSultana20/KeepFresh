import Foundation

/// Keeps pending reminders in step with the items: fetches every item,
/// asks `ReminderPlanner` for the full set and hands it to
/// `NotificationServiceProtocol.sync(_:)`.
///
/// `requestSync()` is debounced, so a burst of changes (a multi-select
/// delete, spinning the time picker) syncs once.
@MainActor
final class ReminderSyncService {

    /// Called when a debounced sync fails (the fetch threw). Optional: a
    /// failed background sync is retried by the next one.
    var onError: ((Error) -> Void)?
    /// Called after every sync with the full plan.
    var onSynced: (([PlannedReminder]) -> Void)?

    private let itemRepository: ItemRepository
    private let notificationService: NotificationServiceProtocol
    private let settingsStore: SettingsStore
    private let calendar: () -> Calendar
    private let now: () -> Date
    private let debounce: Duration
    private var pending: Task<Void, Never>?

    init(
        itemRepository: ItemRepository,
        notificationService: NotificationServiceProtocol,
        settingsStore: SettingsStore,
        calendar: @escaping () -> Calendar = { .current },
        now: @escaping () -> Date = Date.init,
        debounce: Duration = .milliseconds(500)
    ) {
        self.itemRepository = itemRepository
        self.notificationService = notificationService
        self.settingsStore = settingsStore
        self.calendar = calendar
        self.now = now
        self.debounce = debounce
    }

    /// Plans and syncs right away.
    func syncNow() async throws {
        let items = try await itemRepository.fetchAll()
        let planner = ReminderPlanner(calendar: calendar())
        let planned = planner.plan(items: items, settings: settingsStore.settings, now: now())
        await notificationService.sync(planned)
        onSynced?(planned)
    }

    /// Syncs once things have been quiet for the debounce interval. Each
    /// call restarts the wait.
    func requestSync() {
        pending?.cancel()
        pending = Task { [weak self, debounce] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled, let self else { return }
            do {
                try await syncNow()
            } catch {
                onError?(error)
            }
        }
    }

    /// Waits for the requested sync, if any (tests, and callers that show
    /// progress).
    func waitForPendingSync() async {
        await pending?.value
    }
}
