import os
import SwiftData
import UIKit
import UserNotifications

@main
final class AppDelegate: UIResponder, UIApplicationDelegate, StoreRecovering {

    /// The app's single SwiftData store, opened once here (not per scene)
    /// so every window would share one data set.
    ///
    /// A `Result`, not a crash: if the store can't be opened (low storage,
    /// a damaged file, or a background launch before the first unlock after
    /// a reboot, while the file is still encrypted), `SceneDelegate` shows
    /// the recovery screen instead of the app.
    private(set) var persistence: Result<ModelContainer, Error> = .failure(StoreNotOpenedYet())

    private struct StoreNotOpenedYet: Error {}

    /// Thrown in DEBUG builds launched with `-simulateStoreFailure`, to
    /// check the recovery screen without damaging a file.
    private struct SimulatedStoreFailure: LocalizedError {
        var errorDescription: String? { "Simulated store failure (-simulateStoreFailure)." }
    }

    private let storeRecovery = StoreRecoveryService(storeURL: PersistentStore.defaultStoreURL)
    private static let logger = Logger(subsystem: "com.maria.keepfresh", category: "Persistence")

    /// The notification center's delegate. Owned here (not by a scene) so it
    /// exists before launch finishes: iOS delivers the tap that launched the
    /// app to whatever delegate is set by then. `SceneDelegate` hands it to
    /// `AppCoordinator`, which routes the taps.
    let notificationResponseHandler = NotificationResponseHandler()

    /// The one settings store, shared with `SceneDelegate`, so reminder
    /// actions run in the background read the same reminder time the UI
    /// just changed.
    lazy var settingsStore = UserDefaultsSettingsStore()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // Open the store now, so a failure shows up at launch rather than
        // deep in some later flow.
        openStore()

        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories(NotificationResponseHandler.categories)
        center.delegate = notificationResponseHandler

        do {
            try AppTips.configure()
        } catch {
            // Without its store TipKit shows no tips; nothing else changes.
            Self.logger.error("Couldn't set up tips: \(error.localizedDescription, privacy: .public)")
        }
        return true
    }

    // MARK: StoreRecovering

    /// Opens the store if it isn't open yet; once open, it stays open.
    /// Reminder actions are wired only to an open store: until then Used It
    /// and Remind Tomorrow do nothing, rather than crash in the background.
    @discardableResult
    func openStore() -> Result<ModelContainer, Error> {
        if case .success = persistence { return persistence }
        persistence = Result { try Self.makeContainer() }
        switch persistence {
        case .success(let container):
            notificationResponseHandler.actionPerformer = makeReminderActions(container: container)
        case .failure(let error):
            Self.logger.error("Couldn't open the store: \(String(describing: error), privacy: .public)")
        }
        return persistence
    }

    func moveStoreAside() throws -> URL {
        try storeRecovery.moveStoreAside()
    }

    private static func makeContainer() throws -> ModelContainer {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-simulateStoreFailure") {
            throw SimulatedStoreFailure()
        }
        #endif
        return try PersistentStore.makeContainer()
    }

    /// Used It / Remind Tomorrow run in the background, possibly with no
    /// scene connected, so they get their own services here rather than
    /// borrowing `AppCoordinator`'s. Same SwiftData context and settings,
    /// so both sides see the same data.
    private func makeReminderActions(container: ModelContainer) -> ReminderActionPerforming {
        let context = container.mainContext
        let itemRepository = SwiftDataItemRepository(modelContext: context)
        let settingsStore = settingsStore
        let notifications = LocalNotificationService()
        return ReminderActionService(
            itemRepository: itemRepository,
            consumption: ItemConsumptionService(
                itemRepository: itemRepository,
                eventRepository: SwiftDataItemEventRepository(modelContext: context),
                expiryPolicy: { [settingsStore] in settingsStore.settings.expiryPolicy }
            ),
            reminderSync: ReminderSyncService(
                itemRepository: itemRepository, notificationService: notifications, settingsStore: settingsStore
            ),
            settingsStore: settingsStore
        )
    }

    // MARK: UISceneSession Lifecycle

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }
}
