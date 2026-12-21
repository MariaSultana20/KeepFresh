import SwiftData
import UIKit

/// Opens the store and moves it aside. `AppDelegate` is the real one.
@MainActor
protocol StoreRecovering: AnyObject {
    func openStore() -> Result<ModelContainer, Error>
    func moveStoreAside() throws -> URL
}

/// Runs the recovery screen shown when the store can't be opened. Nothing
/// here resets on its own: Start Fresh is the user's choice, after a
/// confirmation, and even then the old files are kept.
@MainActor
final class StoreRecoveryCoordinator {

    /// Called once the store opens, to start the app in this window.
    var onRecovered: ((ModelContainer) -> Void)?

    private let window: UIWindow
    private let store: StoreRecovering
    private let notificationService: NotificationServiceProtocol
    private let supportEmail: String?
    private var lastError: Error
    private var viewController: StoreRecoveryViewController?

    init(
        window: UIWindow, store: StoreRecovering, error: Error,
        notificationService: NotificationServiceProtocol, supportEmail: String? = AppConfig.current.supportEmail
    ) {
        self.window = window
        self.store = store
        self.lastError = error
        self.notificationService = notificationService
        self.supportEmail = supportEmail
    }

    func start() {
        let viewController = StoreRecoveryViewController(showsContactSupport: supportEmail != nil)
        viewController.onTryAgain = { [weak self] in self?.tryAgain() }
        viewController.onContactSupport = { [weak self] in self?.contactSupport() }
        viewController.onStartFresh = { [weak self] in self?.confirmStartFresh() }
        self.viewController = viewController
        window.rootViewController = viewController
        window.makeKeyAndVisible()
    }

    // MARK: Try Again

    private func tryAgain() {
        viewController?.setWorking(true)
        // Let the spinner draw before the (synchronous) open.
        Task { @MainActor in
            await Task.yield()
            let result = store.openStore()
            viewController?.setWorking(false)
            switch result {
            case .success(let container):
                onRecovered?(container)
            case .failure(let error):
                lastError = error
                showAlert(
                    title: "Still Can't Open Your Data",
                    message: "Free up some storage or restart your device, then try again."
                )
            }
        }
    }

    // MARK: Start Fresh

    private func confirmStartFresh() {
        let alert = UIAlertController(
            title: "Start Fresh?",
            message: "Your items, history and shopping list on this device will be removed. "
                + "This can't be undone from the app.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Start Fresh", style: .destructive) { [weak self] _ in
            self?.startFresh()
        })
        viewController?.present(alert, animated: true)
    }

    private func startFresh() {
        do {
            _ = try store.moveStoreAside()
        } catch {
            lastError = error
            showAlert(title: "Couldn't Start Fresh", message: error.localizedDescription)
            return
        }
        switch store.openStore() {
        case .success(let container):
            // Reminders for items that are gone.
            notificationService.cancelAll()
            onRecovered?(container)
        case .failure(let error):
            lastError = error
            showAlert(
                title: "Couldn't Start Fresh",
                message: "KeepFresh still can't save data. Free up some storage, then try again."
            )
        }
    }

    // MARK: Contact Support

    private func contactSupport() {
        guard let url = supportMailtoURL() else { return }
        UIApplication.shared.open(url)
    }

    /// The error's domain and code help support tell the causes apart; no
    /// item data is included.
    private func supportMailtoURL() -> URL? {
        guard let supportEmail else { return nil }
        let error = lastError as NSError
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let body = "\n\n\n—\nKeepFresh \(version)\niOS \(UIDevice.current.systemVersion)\n"
            + "Data error: \(error.domain) \(error.code)"
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: "KeepFresh Can't Open My Data"),
            URLQueryItem(name: "body", value: body),
        ]
        return components.url
    }

    private func showAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        viewController?.present(alert, animated: true)
    }
}
