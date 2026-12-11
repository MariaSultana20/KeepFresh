import UIKit

/// Reusable "nothing here yet" placeholder: a symbol in a soft tinted
/// circle, a title, an optional supporting line, and an optional call-to-
/// action button. Shared by Home, Items, and Notifications so every empty
/// state reads the same rather than each screen rolling its own.
final class EmptyStateView: UIView {

    var onActionTapped: (() -> Void)?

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

        var arrangedSubviews: [UIView] = [iconCircle, titleLabel]

        if let message {
            let messageLabel = UILabel()
            messageLabel.text = message
            messageLabel.font = AppTheme.Font.body()
            messageLabel.textColor = AppTheme.Color.textSecondary
            messageLabel.textAlignment = .center
            messageLabel.adjustsFontForContentSizeCategory = true
            messageLabel.numberOfLines = 0
            arrangedSubviews.append(messageLabel)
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
        NSLayoutConstraint.activate([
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
        NSLayoutConstraint.activate([
            centerYAnchor.constraint(equalTo: container.safeAreaLayoutGuide.centerYAnchor),
            leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: AppTheme.Metrics.screenMargin),
            trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -AppTheme.Metrics.screenMargin),
        ])
        return container
    }
}
