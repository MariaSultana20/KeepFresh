import Foundation
import UserNotifications

/// Whether reminders can actually reach the user, in Settings' own words.
enum NotificationPermissionStatus: Equatable {
    /// Never asked yet: tapping the row asks.
    case notSetUp
    case on
    /// Denied: only the system Settings app can turn it back on.
    case off
}

/// Reads and requests notification permission. Separate from
/// `NotificationServiceProtocol` so Settings can show the status without
/// being able to schedule anything.
protocol NotificationPermissionProvider: AnyObject {
    func status() async -> NotificationPermissionStatus
    /// Shows the system prompt if it hasn't been shown yet; returns the new status.
    func requestPermission() async -> NotificationPermissionStatus
}

final class SystemNotificationPermissionProvider: NotificationPermissionProvider {
    private let center = UNUserNotificationCenter.current()

    func status() async -> NotificationPermissionStatus {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notSetUp
        case .denied: .off
        // authorized, provisional, ephemeral all deliver.
        default: .on
        }
    }

    func requestPermission() async -> NotificationPermissionStatus {
        // A thrown error means the request couldn't be shown; the status
        // read below still tells the truth, so there's nothing to surface.
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        return await status()
    }
}

/// Test/screenshot fake: answers with whatever `current` says, and
/// `requestPermission` grants (or not) according to `grantsOnRequest`.
final class FakeNotificationPermissionProvider: NotificationPermissionProvider {
    var current: NotificationPermissionStatus
    var grantsOnRequest: Bool
    private(set) var requestCount = 0

    init(current: NotificationPermissionStatus = .on, grantsOnRequest: Bool = true) {
        self.current = current
        self.grantsOnRequest = grantsOnRequest
    }

    func status() async -> NotificationPermissionStatus { current }

    func requestPermission() async -> NotificationPermissionStatus {
        requestCount += 1
        if current == .notSetUp { current = grantsOnRequest ? .on : .off }
        return current
    }
}
