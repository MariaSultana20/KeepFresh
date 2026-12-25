import SwiftUI
import TipKit
import UIKit

/// Shows a tip as a card inside a screen's own stack view, and takes up no
/// room when there is nothing to show. Inline rather than a popover, so a tip
/// never covers content or swallows a tap.
///
/// TipKit decides whether the tip is due; the screen decides, through
/// `isUseful`, whether it makes sense right now.
final class InlineTipView: UIView {

    private let tip: any Tip
    private let arrowEdge: Edge?
    private let insets: NSDirectionalEdgeInsets
    private var observation: Task<Void, Never>?
    private var isDue = false
    private var tipView: TipUIView?

    /// Set by the screen as its content changes.
    var isUseful = false {
        didSet { if oldValue != isUseful { update() } }
    }

    init(tip: any Tip, arrowEdge: Edge? = nil, insets: NSDirectionalEdgeInsets = .zero) {
        self.tip = tip
        self.arrowEdge = arrowEdge
        self.insets = insets
        super.init(frame: .zero)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Call from `viewDidAppear`.
    func start() {
        guard observation == nil else { return }
        observation = Task { [weak self, tip] in
            for await isDue in tip.shouldDisplayUpdates {
                guard let self else { return }
                self.isDue = isDue
                self.update()
            }
        }
    }

    /// Call from `viewWillDisappear`, so an off-screen tip isn't tracked.
    func stop() {
        observation?.cancel()
        observation = nil
    }

    private func update() {
        let shouldShow = isDue && isUseful
        guard shouldShow != (tipView != nil) else { return }
        if shouldShow { install() } else { tipView?.removeFromSuperview(); tipView = nil }
        let changes = {
            self.isHidden = !shouldShow
            self.superview?.layoutIfNeeded()
        }
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return changes() }
        UIView.animate(withDuration: 0.3, animations: changes)
    }

    private func install() {
        let view = TipUIView(tip, arrowEdge: arrowEdge)
        view.tintColor = AppTheme.Color.primary
        view.backgroundColor = AppTheme.Color.cardBackground
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        // Gives way while the stack collapses this view to zero height.
        let bottom = view.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -insets.bottom)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor, constant: insets.top),
            view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: insets.leading),
            view.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -insets.trailing),
            bottom,
        ])
        tipView = view
    }
}
