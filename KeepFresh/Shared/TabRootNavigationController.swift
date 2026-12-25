import UIKit

/// The navigation stack of one tab. Only its first screen shows the tab
/// bar: anything pushed on top hides it, and going back brings it back.
/// The rule lives here so no coordinator has to remember it per push.
final class TabRootNavigationController: UINavigationController {

    override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        if !viewControllers.isEmpty { viewController.hidesBottomBarWhenPushed = true }
        super.pushViewController(viewController, animated: animated)
    }

    /// Covers screens that swap themselves in place, as Item Details does
    /// when another batch is opened.
    override func setViewControllers(_ viewControllers: [UIViewController], animated: Bool) {
        viewControllers.dropFirst().forEach { $0.hidesBottomBarWhenPushed = true }
        super.setViewControllers(viewControllers, animated: animated)
    }
}
