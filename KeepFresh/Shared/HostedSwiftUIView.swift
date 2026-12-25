import SwiftUI
import UIKit

/// A SwiftUI view embedded in a UIKit screen as a child
/// `UIHostingController` that sizes to its content, so it can sit in a
/// stack view like any other view. On reload, give it a new root view built
/// from fresh values rather than mutating state inside it.
@MainActor
final class HostedSwiftUIView<Content: View> {
    let controller: UIHostingController<Content>
    var view: UIView { controller.view }

    init(_ rootView: Content) {
        controller = UIHostingController(rootView: rootView)
        controller.sizingOptions = .intrinsicContentSize
        controller.view.backgroundColor = .clear
        // Embedded in a scroll view that runs under the bars: the content
        // must not pick up their insets as it scrolls beneath them, or it
        // shifts while scrolling. The host screen already handles safe areas.
        controller.safeAreaRegions = []
        controller.view.setContentHuggingPriority(.required, for: .vertical)
        controller.view.setContentCompressionResistancePriority(.required, for: .vertical)
    }

    /// Adds the hosting controller as `parent`'s child; call before adding
    /// `view` to the hierarchy, then `didMove(to:)` after.
    func attach(to parent: UIViewController) {
        parent.addChild(controller)
    }

    func didAttach(to parent: UIViewController) {
        controller.didMove(toParent: parent)
    }

    func update(_ rootView: Content) {
        controller.rootView = rootView
        controller.view.invalidateIntrinsicContentSize()
    }
}
