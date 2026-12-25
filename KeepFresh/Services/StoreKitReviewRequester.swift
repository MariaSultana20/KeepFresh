import StoreKit
import UIKit

/// Asks for a rating with Apple's own prompt, only while the app is in
/// front and nothing is presented over the tabs.
@MainActor
final class StoreKitReviewRequester: ReviewRequesting {

    private weak var window: UIWindow?

    init(window: UIWindow) {
        self.window = window
    }

    func requestReview() -> Bool {
        guard let window, let scene = window.windowScene, scene.activationState == .foregroundActive,
              let root = window.rootViewController, !Self.isPresentingAnything(root) else { return false }
        AppStore.requestReview(in: scene)
        return true
    }

    /// Sheets and alerts are presented by the root; an active search is
    /// presented by the screen that owns it, so the visible one is checked too.
    static func isPresentingAnything(_ root: UIViewController) -> Bool {
        if root.presentedViewController != nil { return true }
        let selected = (root as? UITabBarController)?.selectedViewController ?? root
        let visible = (selected as? UINavigationController)?.topViewController ?? selected
        return visible.presentedViewController != nil
    }
}
