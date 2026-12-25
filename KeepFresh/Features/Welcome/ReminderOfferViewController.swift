import UIKit

/// A short sheet explaining what a reminder will do, shown before iOS asks
/// for notification permission. "Not Now" (or swiping it away) leaves the
/// system prompt unused, so Settings can still turn reminders on later.
final class ReminderOfferViewController: UIViewController {

    var onTurnOn: (() -> Void)?
    var onNotNow: (() -> Void)?

    private let offer: ReminderOffer
    private let content = UIStackView()
    private let bell = UIImageView(image: UIImage(systemName: "bell.badge.fill"))

    init(offer: ReminderOffer) {
        self.offer = offer
        super.init(nibName: nil, bundle: nil)
        guard let sheet = sheetPresentationController else { return }
        // As tall as the words need; iOS caps it at the screen's height and
        // the content scrolls from there.
        sheet.detents = [.custom { [weak self] context in
            self.map { min($0.contentHeight, context.maximumDetentValue) }
        }]
        sheet.prefersGrabberVisible = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.Color.background
        view.accessibilityIdentifier = "reminderOffer"
        layout()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ReminderOfferViewController, _) in
            controller.sheetPresentationController?.invalidateDetents()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !UIAccessibility.isReduceMotionEnabled, UIView.areAnimationsEnabled else { return }
        bell.addSymbolEffect(.bounce, options: .nonRepeating)
    }

    private var contentHeight: CGFloat {
        loadViewIfNeeded()
        let width = (view.window ?? view).bounds.width - 2 * AppTheme.Metrics.screenMargin
        let height = content.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        return height + AppTheme.Spacing.xxl + AppTheme.Spacing.lg
    }

    private func layout() {
        bell.tintColor = AppTheme.Color.primary
        bell.contentMode = .center
        bell.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .regular)
        bell.isAccessibilityElement = false

        let titleLabel = label(offer.title, font: AppTheme.Font.title(), color: AppTheme.Color.textPrimary)
        titleLabel.accessibilityTraits = .header
        let messageLabel = label(offer.message, font: AppTheme.Font.body(), color: AppTheme.Color.textSecondary)

        let turnOn = PrimaryButton(style: .primary)
        turnOn.configuration?.title = "Turn On Reminders"
        turnOn.accessibilityIdentifier = "reminderOffer.turnOn"
        turnOn.addAction(UIAction { [weak self, weak turnOn] _ in
            turnOn?.isEnabled = false
            self?.onTurnOn?()
        }, for: .touchUpInside)

        var plain = UIButton.Configuration.plain()
        plain.title = "Not Now"
        plain.baseForegroundColor = AppTheme.Color.primary
        let notNow = UIButton(configuration: plain, primaryAction: UIAction { [weak self] _ in self?.onNotNow?() })
        notNow.accessibilityIdentifier = "reminderOffer.notNow"
        notNow.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        [bell, titleLabel, messageLabel, turnOn, notNow].forEach(content.addArrangedSubview)
        content.axis = .vertical
        content.spacing = AppTheme.Spacing.md
        content.setCustomSpacing(AppTheme.Spacing.xl, after: messageLabel)
        content.setCustomSpacing(AppTheme.Spacing.xs, after: turnOn)
        content.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        scrollView.addSubview(content)
        let margin = AppTheme.Metrics.screenMargin
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: AppTheme.Spacing.xxl),
            content.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -AppTheme.Spacing.lg),
            content.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: margin),
            content.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -margin),
        ])
    }

    private func label(_ text: String, font: UIFont, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = font
        label.textColor = color
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }
}
