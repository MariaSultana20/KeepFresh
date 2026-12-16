import UIKit

/// A short message with an optional action ("Milk marked as used · Undo"),
/// floating above the tab bar. Shown and timed by `ToastPresenter`.
final class ToastView: UIView {

    /// Called when VoiceOver moves onto or off the toast, so the presenter
    /// can hold it on screen while it's being read.
    var onAccessibilityFocusChange: ((Bool) -> Void)?

    private let messageLabel = FocusReportingLabel()
    private let actionButton = FocusReportingButton(type: .system)
    private var action: (() -> Void)?

    init(message: String, actionTitle: String?, action: (() -> Void)?) {
        self.action = action
        super.init(frame: .zero)
        configure(message: message, actionTitle: actionTitle)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func configure(message: String, actionTitle: String?) {
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = AppTheme.Metrics.controlCornerRadius
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        blur.translatesAutoresizingMaskIntoConstraints = false
        blur.layer.cornerRadius = AppTheme.Metrics.controlCornerRadius
        blur.layer.cornerCurve = .continuous
        blur.clipsToBounds = true
        addSubview(blur)

        messageLabel.text = message
        messageLabel.font = AppTheme.Font.body()
        messageLabel.textColor = AppTheme.Color.textPrimary
        messageLabel.numberOfLines = 0
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        let stack = UIStackView(arrangedSubviews: [messageLabel])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = AppTheme.Spacing.md
        stack.translatesAutoresizingMaskIntoConstraints = false

        if let actionTitle {
            var config = UIButton.Configuration.plain()
            config.title = actionTitle
            config.baseForegroundColor = AppTheme.Color.primary
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = AppTheme.Font.headline()
                return attributes
            }
            config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
            actionButton.configuration = config
            actionButton.addTarget(self, action: #selector(actionTapped), for: .primaryActionTriggered)
            actionButton.setContentHuggingPriority(.required, for: .horizontal)
            actionButton.setContentCompressionResistancePriority(.required, for: .horizontal)
            actionButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            actionButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            actionButton.accessibilityIdentifier = "toast.action"
            stack.addArrangedSubview(actionButton)
        }
        // Large text: stack the action under the message instead of squeezing it.
        stack.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        stack.alignment = stack.axis == .vertical ? .leading : .center
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            let large = self.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            stack.axis = large ? .vertical : .horizontal
            stack.alignment = large ? .leading : .center
        }

        blur.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: blur.contentView.topAnchor, constant: AppTheme.Spacing.sm),
            stack.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor, constant: -AppTheme.Spacing.sm),
            stack.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: AppTheme.Spacing.lg),
            stack.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -AppTheme.Spacing.sm),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 52),
        ])

        let focusChange: (Bool) -> Void = { [weak self] focused in self?.onAccessibilityFocusChange?(focused) }
        messageLabel.onFocusChange = focusChange
        actionButton.onFocusChange = focusChange
        accessibilityIdentifier = "toast"
    }

    @objc private func actionTapped() {
        let action = self.action
        self.action = nil // one tap only
        action?()
    }
}

private final class FocusReportingLabel: UILabel {
    var onFocusChange: ((Bool) -> Void)?
    override func accessibilityElementDidBecomeFocused() { onFocusChange?(true) }
    override func accessibilityElementDidLoseFocus() { onFocusChange?(false) }
}

private final class FocusReportingButton: UIButton {
    var onFocusChange: ((Bool) -> Void)?
    override func accessibilityElementDidBecomeFocused() { onFocusChange?(true) }
    override func accessibilityElementDidLoseFocus() { onFocusChange?(false) }
}
