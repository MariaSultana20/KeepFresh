import FirebaseCore
import SwiftData
import UIKit
import UserNotifications

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    /// The app's single SwiftData store — "local-only v1" persistence per
    /// the Build Plan, created once here (not per-scene) so every window
    /// would see one consistent data set if this app ever supported more
    /// than one (it doesn't yet — see Info.plist's
    /// UIApplicationSupportsMultipleScenes = false).
    ///
    /// `SceneDelegate` reads this to build the `SwiftDataItemRepository`
    /// it hands to `AppCoordinator`.
    lazy var modelContainer: ModelContainer = {
        do {
            return try ModelContainer(for: ItemEntity.self, ItemEventEntity.self)
        } catch {
            fatalError("Failed to initialize the SwiftData ModelContainer: \(error)")
        }
    }()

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
        // Force the lazy ModelContainer to initialize now rather than on
        // whenever a screen first touches it — a schema/store failure
        // should surface at launch, not deep in some later user flow.
        _ = modelContainer

        // Reads GoogleService-Info.plist. Must run before any
        // FirebaseAuthService call — SceneDelegate constructs AppCoordinator
        // (and its FirebaseAuthService) synchronously right after this
        // method returns, so "configure before first use" is satisfied by
        // ordering alone; no extra guard needed at the call site.
        FirebaseApp.configure()

        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories(NotificationResponseHandler.categories)
        notificationResponseHandler.actionPerformer = makeReminderActions()
        center.delegate = notificationResponseHandler
        return true
    }

    /// Used It / Remind Tomorrow run in the background, possibly with no
    /// scene connected, so they get their own services here rather than
    /// borrowing `AppCoordinator`'s. Same SwiftData context and settings,
    /// so both sides see the same data.
    private func makeReminderActions() -> ReminderActionPerforming {
        let context = modelContainer.mainContext
        let itemRepository = SwiftDataItemRepository(modelContext: context)
        let settingsStore = settingsStore
        let notifications = LocalNotificationService { [settingsStore] in settingsStore.settings.reminderTime }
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
