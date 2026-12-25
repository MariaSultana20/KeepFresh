import UIKit

/// Shows one toast at a time on the window, above the tab bar, so it stays
/// put when the screen that triggered it pops. A new toast replaces the
/// current one. Owned by `AppCoordinator` and passed to the coordinators
/// that need it.
@MainActor
final class ToastPresenter {

    static let duration: TimeInterval = 5
    /// VoiceOver users need longer to find and reach the action.
    static let voiceOverDuration: TimeInterval = 10

    /// Where toasts go; usually the window.
    weak var hostView: UIView?
    /// The view toasts sit above, usually the tab bar. When it's missing,
    /// hidden or outside the host view, toasts sit above the safe area.
    var anchorView: () -> UIView? = { nil }

    /// How long a toast stays; tests shorten it.
    var displayDuration: () -> TimeInterval = {
        UIAccessibility.isVoiceOverRunning ? ToastPresenter.voiceOverDuration : ToastPresenter.duration
    }

    private(set) weak var currentToast: ToastView?
    private var onTimeout: (() -> Void)?
    private var dismissTask: Task<Void, Never>?
    private var isFocused = false

    init(hostView: UIView? = nil) {
        self.hostView = hostView
    }

    func show(message: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        let actions = actionTitle.map { [ToastAction(title: $0, handler: action ?? {})] } ?? []
        show(message: message, actions: actions)
    }

    /// Up to two buttons read best; the main one goes first. `onTimeout`
    /// runs only when the toast goes away by itself: not when a button was
    /// tapped or another toast replaced it.
    func show(message: String, actions: [ToastAction], onTimeout: (() -> Void)? = nil) {
        guard let hostView else { return }
        dismissCurrent(animated: false)

        let toast = ToastView(message: message, actions: actions.map { action in
            ToastAction(title: action.title) { [weak self] in
                self?.dismissCurrent(animated: true)
                action.handler()
            }
        })
        toast.onAccessibilityFocusChange = { [weak self, weak toast] focused in
            guard let self, let toast, toast === self.currentToast else { return }
            self.isFocused = focused
            if focused { self.dismissTask?.cancel() } else { self.scheduleDismiss() }
        }
        hostView.addSubview(toast)

        let bottom: NSLayoutConstraint
        // `isDescendant(of:)`, not comparing `.window`: the host is usually
        // the window itself, whose own `window` property is nil.
        if let anchor = anchorView(), !anchor.isHidden, anchor.isDescendant(of: hostView) {
            bottom = toast.bottomAnchor.constraint(equalTo: anchor.topAnchor, constant: -AppTheme.Spacing.sm)
        } else {
            bottom = toast.bottomAnchor.constraint(
                equalTo: hostView.safeAreaLayoutGuide.bottomAnchor, constant: -AppTheme.Spacing.sm
            )
        }
        NSLayoutConstraint.activate([
            bottom,
            toast.leadingAnchor.constraint(equalTo: hostView.safeAreaLayoutGuide.leadingAnchor, constant: AppTheme.Spacing.lg),
            toast.trailingAnchor.constraint(equalTo: hostView.safeAreaLayoutGuide.trailingAnchor, constant: -AppTheme.Spacing.lg),
        ])
        currentToast = toast
        self.onTimeout = onTimeout
        isFocused = false

        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        toast.alpha = 0
        if !reduceMotion { toast.transform = CGAffineTransform(translationX: 0, y: 12) }
        UIView.animate(withDuration: 0.25) {
            toast.alpha = 1
            toast.transform = .identity
        }

        // Queued, so the announcement isn't cut off by a screen change
        // (popping Details) that happens at the same moment.
        let titles = actions.map(\.title)
        let spoken = titles.isEmpty
            ? message
            : "\(message). \(ListFormatter.localizedString(byJoining: titles)) available."
        UIAccessibility.post(
            notification: .announcement,
            argument: NSAttributedString(string: spoken, attributes: [.accessibilitySpeechQueueAnnouncement: true])
        )
        scheduleDismiss()
    }

    func dismissCurrent(animated: Bool) {
        dismissTask?.cancel()
        dismissTask = nil
        onTimeout = nil
        guard let toast = currentToast else { return }
        currentToast = nil
        guard animated else { toast.removeFromSuperview(); return }
        UIView.animate(withDuration: 0.2, animations: { toast.alpha = 0 }, completion: { _ in toast.removeFromSuperview() })
    }

    private func scheduleDismiss() {
        dismissTask?.cancel()
        guard !isFocused else { return }
        let seconds = displayDuration()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            let onTimeout = self?.onTimeout
            self?.dismissCurrent(animated: true)
            onTimeout?()
        }
    }
}
