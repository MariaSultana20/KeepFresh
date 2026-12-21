import UIKit

/// Reusable "nothing here yet" placeholder: a symbol in a soft tinted
/// circle, a title, an optional supporting line, and an optional call-to-
/// action button. Shared by Home, Items, and Notifications so every empty
/// state reads the same rather than each screen rolling its own.
final class EmptyStateView: UIView {

    var onActionTapped: (() -> Void)?

    /// Set by `makeCenteredContainer()`: keeps the card below a point the
    /// caller names (see `setTopClearance`).
    private var topClearance: NSLayoutConstraint?

    init(symbolName: String, title: String, message: String? = nil, actionTitle: String? = nil) {
        super.init(frame: .zero)

        // Symbol sits inside a soft primary-tinted circle, giving the empty
        // state a deliberate focal point instead of a lone gray glyph.
        let iconCircle = UIView()
        iconCircle.backgroundColor = AppTheme.Color.softTint(AppTheme.Color.primary)
        iconCircle.translatesAutoresizingMaskIntoConstraints = false
        iconCircle.layer.cornerRadius = 36
        iconCircle.layer.cornerCurve = .continuous

        let imageView = UIImageView(image: UIImage(systemName: symbolName))
        imageView.tintColor = AppTheme.Color.primary
        imageView.contentMode = .center
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 30, weight: .regular)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        iconCircle.addSubview(imageView)

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = AppTheme.Font.headline()
        titleLabel.textColor = AppTheme.Color.textPrimary
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        // A heading, so the VoiceOver rotor can jump to it (it's the page's
        // only title on the recovery screen).
        titleLabel.accessibilityTraits = .header

        var arrangedSubviews: [UIView] = [iconCircle, titleLabel]
        var textLabels: [UILabel] = [titleLabel]
        var actionButton: UIButton?

        if let message {
            let messageLabel = UILabel()
            messageLabel.text = message
            messageLabel.font = AppTheme.Font.body()
            messageLabel.textColor = AppTheme.Color.textSecondary
            messageLabel.textAlignment = .center
            messageLabel.adjustsFontForContentSizeCategory = true
            messageLabel.numberOfLines = 0
            arrangedSubviews.append(messageLabel)
            textLabels.append(messageLabel)
        }

        if let actionTitle {
            // A real tinted capsule button rather than plain text, so the
            // next step reads as a tappable action, not a caption.
            var config = UIButton.Configuration.tinted()
            config.title = actionTitle
            // .tinted() derives its soft fill from the foreground color.
            config.baseForegroundColor = AppTheme.Color.primary
            config.cornerStyle = .capsule
            config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20)
            let button = UIButton(configuration: config)
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            button.addTarget(self, action: #selector(actionTapped), for: .touchUpInside)
            actionButton = button
            arrangedSubviews.append(button)
        }

        let stack = UIStackView(arrangedSubviews: arrangedSubviews)
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = AppTheme.Spacing.md
        stack.translatesAutoresizingMaskIntoConstraints = false
        // A touch more breathing room under the icon and above the CTA.
        stack.setCustomSpacing(AppTheme.Spacing.lg, after: iconCircle)
        if actionTitle != nil {
            stack.setCustomSpacing(AppTheme.Spacing.lg, after: arrangedSubviews[arrangedSubviews.count - 2])
        }
        addSubview(stack)

        // The view hugs its content: the stack is pinned to all four edges
        // with padding, so icon / title / message / button stay a single tight
        // group with their natural spacing. Centering in a larger area is the
        // caller's job (it positions this compact view), which keeps the
        // layout unambiguous whether this sits in a stack (Home) or is centered
        // as a collection background (Items).
        // In a centre-aligned stack a multi-line label wraps at whatever width
        // it measured in an early layout pass, which as a collection background
        // can be tiny: one or two words a line, and at the largest text sizes
        // words broken mid-way. So the labels span the stack, and the stack
        // spans the card less its padding. High, not required, so the stack
        // can still give way if a caller makes the card narrower.
        let fillWidth = stack.widthAnchor.constraint(
            equalTo: widthAnchor, constant: -2 * AppTheme.Spacing.xl
        )
        fillWidth.priority = .defaultHigh

        NSLayoutConstraint.activate(textLabels.map { $0.widthAnchor.constraint(equalTo: stack.widthAnchor) })
        NSLayoutConstraint.activate([
            fillWidth,
            iconCircle.widthAnchor.constraint(equalToConstant: 72),
            iconCircle.heightAnchor.constraint(equalToConstant: 72),
            imageView.centerXAnchor.constraint(equalTo: iconCircle.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: iconCircle.centerYAnchor),

            stack.topAnchor.constraint(equalTo: topAnchor, constant: AppTheme.Spacing.xxl),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -AppTheme.Spacing.xxl),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: AppTheme.Spacing.xl),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -AppTheme.Spacing.xl),
        ])

        // At accessibility text sizes the words need the room more than the
        // decorative icon does (Apple's apps drop artwork the same way), so a
        // long message still fits above the tab bar.
        let updateIcon = { (view: EmptyStateView) in
            iconCircle.isHidden = view.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        }
        updateIcon(self)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: EmptyStateView, _) in
            updateIcon(view)
            // A configuration button picks up the new font but keeps its old
            // size until asked to measure again (a capsule stuck at the larger
            // size after the text gets smaller).
            actionButton?.invalidateIntrinsicContentSize()
        }

        backgroundColor = AppTheme.Color.cardBackground
        layer.cornerRadius = AppTheme.Metrics.cardCornerRadius
        layer.cornerCurve = .continuous
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func actionTapped() {
        onActionTapped?()
    }

    /// Wraps this empty state in a full-size container that centres it
    /// vertically (against the container's safe area) while the card itself
    /// fills the width with side-margin padding. Used as a collection
    /// background (Items) or a full-screen placeholder (Notifications) so the
    /// card spans the screen and its content sits in the middle.
    func makeCenteredContainer() -> UIView {
        let container = UIView()
        translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(self)
        // Centred while it fits; at the largest text sizes the card would
        // otherwise grow upwards past the top and cover the screen's title.
        let centered = centerYAnchor.constraint(equalTo: container.safeAreaLayoutGuide.centerYAnchor)
        centered.priority = .defaultHigh
        let clearance = topAnchor.constraint(greaterThanOrEqualTo: container.topAnchor)
        topClearance = clearance
        NSLayoutConstraint.activate([
            centered,
            clearance,
            topAnchor.constraint(greaterThanOrEqualTo: container.safeAreaLayoutGuide.topAnchor),
            leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: AppTheme.Metrics.screenMargin),
            trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -AppTheme.Metrics.screenMargin),
        ])
        return container
    }

    /// For a centred container that shares the screen with content above it
    /// (Shopping's Add field): the card never starts above `y`, in the
    /// container's coordinates, so large text pushes it down instead of
    /// sliding it underneath.
    func setTopClearance(_ y: CGFloat) {
        guard let topClearance, topClearance.constant != y else { return }
        topClearance.constant = y
    }
}
