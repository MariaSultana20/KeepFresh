import UIKit

/// Two date chips under Expires On, shown when a scanned date can be read
/// either way round ("03/01/2027": 3 Jan or 1 Mar) or the label shows two
/// unlabelled dates. The likelier one is selected; one tap switches. Each chip is a VoiceOver button that says
/// whether it's selected.
final class ExpiryDateChoiceView: UIView {

    var onSelect: ((Date) -> Void)?

    private let captionLabel = UILabel()
    private let chipStack = UIStackView()
    private var choice: ExpiryDateChoice?

    override init(frame: CGRect) {
        super.init(frame: frame)

        captionLabel.font = AppTheme.Font.caption()
        captionLabel.textColor = AppTheme.Color.textSecondary
        captionLabel.adjustsFontForContentSizeCategory = true
        captionLabel.numberOfLines = 0

        chipStack.spacing = AppTheme.Spacing.sm
        chipStack.alignment = .leading

        let stack = UIStackView(arrangedSubviews: [captionLabel, chipStack])
        stack.axis = .vertical
        stack.spacing = AppTheme.Spacing.sm
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: AppTheme.Spacing.xs),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
        ])

        // Side by side, stacked at accessibility text sizes so long dates
        // aren't cut off.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: ExpiryDateChoiceView, _) in
            view.updateAxis()
        }
        updateAxis()
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Shows the chips for `choice`, or hides the view for nil.
    func show(_ choice: ExpiryDateChoice?) {
        guard choice != self.choice else { return }
        self.choice = choice
        isHidden = choice == nil
        chipStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let choice else { return }
        captionLabel.text = Self.caption(for: choice.reason)
        for date in choice.options {
            chipStack.addArrangedSubview(makeChip(for: date, selected: date == choice.selected))
        }
    }

    static func caption(for reason: ExpiryDateReading.Ambiguity) -> String {
        switch reason {
        case .order: "The label's date can be read two ways. Which is it?"
        case .twoDates: "This label shows two dates. Which is the expiry date?"
        }
    }

    // DateFormatter, like the date picker above, so a chip reads the same
    // way as the picker it sets (it follows the Region setting).
    private static let mediumDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        return formatter
    }()
    private static let longDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        return formatter
    }()

    private func makeChip(for date: Date, selected: Bool) -> UIButton {
        var config = selected ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
        config.title = Self.mediumDate.string(from: date)
        config.image = selected ? UIImage(systemName: "checkmark") : nil
        config.imagePadding = AppTheme.Spacing.xs
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .small)
        config.cornerStyle = .capsule
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = AppTheme.Font.body()
            return attributes
        }
        let chip = UIButton(configuration: config)
        chip.titleLabel?.adjustsFontForContentSizeCategory = true
        chip.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        chip.accessibilityLabel = "Expiry date \(Self.longDate.string(from: date))"
        chip.accessibilityTraits = selected ? [.button, .selected] : .button
        chip.addAction(UIAction { [weak self] _ in self?.onSelect?(date) }, for: .primaryActionTriggered)
        return chip
    }

    private func updateAxis() {
        chipStack.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
    }
}
