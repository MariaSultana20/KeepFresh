import UIKit

/// The one screen a new user sees before Home: what KeepFresh does, in three
/// lines, and Continue.
///
/// The rows come in one by one, in step with the picture: the first as the
/// ring starts to run down, the last (reminders) as the bell rings.
///
/// The animation never holds the user up: Continue is visible and works from
/// the first frame. With Reduce Motion on, everything is simply there.
final class WelcomeViewController: UIViewController {

    var onContinue: (() -> Void)?

    private struct Feature {
        let symbolName: String
        let title: String
        let message: String
    }

    private static let features = [
        Feature(symbolName: "calendar", title: "Know what to use first",
                message: "See at a glance what's good, expiring soon or expired."),
        Feature(symbolName: "text.viewfinder", title: "Scan the label",
                message: "Fill in the name and expiry date from a package, or type them yourself."),
        Feature(symbolName: "bell.badge", title: "Get reminded in time",
                message: "A notification before things expire, so less goes to waste."),
    ]

    private let heroView = WelcomeHeroView()
    private let scrollView = UIScrollView()
    private lazy var titleLabel = makeLabel(
        "Welcome to KeepFresh", font: AppTheme.Font.largeTitle(), color: AppTheme.Color.textPrimary
    )
    private lazy var privacyLabel = makeLabel(
        "Your items stay on this iPhone. No account needed.",
        font: AppTheme.Font.caption(), color: AppTheme.Color.textSecondary
    )
    private let content = UIStackView()
    private let footer = UIStackView()
    private lazy var featureRows = Self.features.map(makeRow)
    private let rowsStack = UIStackView()
    private var hasAppeared = false

    /// Everything that slides in.
    private var enteringViews: [UIView] { [titleLabel] + featureRows }

    private var shouldAnimate: Bool {
        !UIAccessibility.isReduceMotionEnabled && UIView.areAnimationsEnabled
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.Color.background
        view.accessibilityIdentifier = "welcome"
        layout()
        adaptToTextSize()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: WelcomeViewController, _) in
            controller.adaptToTextSize()
        }
        if shouldAnimate {
            heroView.prepareToPlay()
            enteringViews.forEach {
                $0.alpha = 0
                $0.transform = CGAffineTransform(translationX: 0, y: 16)
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        fitPicture()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasAppeared else { return }
        hasAppeared = true
        guard enteringViews.contains(where: { $0.alpha == 0 }) else { return }
        heroView.play()
        slideIn(titleLabel, delay: 0.15)
        // Evenly spread from the ring's start to the bell. The gap is longer
        // than a row's own animation, so each one settles before the next.
        let start = WelcomeHeroView.Timing.ringDelay
        let gap = (WelcomeHeroView.Timing.bellDelay - start) / Double(featureRows.count - 1)
        for (index, row) in featureRows.enumerated() {
            slideIn(row, delay: start + gap * Double(index))
        }
    }

    private func slideIn(_ view: UIView, delay: TimeInterval) {
        UIView.animate(
            withDuration: 0.6, delay: delay, options: [.curveEaseOut, .allowUserInteraction]
        ) {
            view.alpha = 1
            view.transform = .identity
        }
    }

    // MARK: Layout

    private func layout() {
        titleLabel.textAlignment = .center
        titleLabel.accessibilityTraits = .header

        let heroContainer = UIStackView(arrangedSubviews: [heroView])
        heroContainer.axis = .vertical
        heroContainer.alignment = .center

        featureRows.forEach(rowsStack.addArrangedSubview)
        rowsStack.axis = .vertical
        rowsStack.spacing = AppTheme.Spacing.xl

        [heroContainer, titleLabel, rowsStack].forEach(content.addArrangedSubview)
        content.axis = .vertical
        content.spacing = AppTheme.Spacing.xxl
        content.translatesAutoresizingMaskIntoConstraints = false

        privacyLabel.textAlignment = .center

        let continueButton = PrimaryButton(style: .primary)
        continueButton.configuration?.title = "Continue"
        continueButton.accessibilityIdentifier = "welcome.continue"
        continueButton.addAction(UIAction { [weak self] _ in self?.onContinue?() }, for: .touchUpInside)

        footer.addArrangedSubview(continueButton)
        footer.axis = .vertical
        footer.spacing = AppTheme.Spacing.md
        footer.translatesAutoresizingMaskIntoConstraints = false

        scrollView.alwaysBounceVertical = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        view.addSubview(footer)
        scrollView.addSubview(content)

        let margin = AppTheme.Metrics.screenMargin
        let contentGuide = scrollView.contentLayoutGuide
        let frameGuide = scrollView.frameLayoutGuide
        // Centred when it fits, scrolling when it doesn't (large text).
        let centered = content.centerYAnchor.constraint(equalTo: contentGuide.centerYAnchor)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -AppTheme.Spacing.md),

            contentGuide.widthAnchor.constraint(equalTo: frameGuide.widthAnchor),
            contentGuide.heightAnchor.constraint(greaterThanOrEqualTo: frameGuide.heightAnchor),
            centered,
            content.topAnchor.constraint(greaterThanOrEqualTo: contentGuide.topAnchor, constant: AppTheme.Spacing.lg),
            content.bottomAnchor.constraint(lessThanOrEqualTo: contentGuide.bottomAnchor, constant: -AppTheme.Spacing.lg),
            content.leadingAnchor.constraint(equalTo: contentGuide.leadingAnchor, constant: margin),
            content.trailingAnchor.constraint(equalTo: contentGuide.trailingAnchor, constant: -margin),

            footer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            footer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            footer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -AppTheme.Spacing.lg),
        ])
    }

    /// The words come first: the picture shrinks on a small iPhone, and goes
    /// (as in `EmptyStateView`) when large text leaves no room for it.
    private func fitPicture() {
        let width = scrollView.bounds.width - 2 * AppTheme.Metrics.screenMargin
        let available = scrollView.bounds.height - 2 * AppTheme.Spacing.lg
        guard width > 0, available > 0 else { return }
        let textHeight = [titleLabel, rowsStack].reduce(0) { total, view in
            total + AppTheme.Spacing.xxl + view.systemLayoutSizeFitting(
                CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height
        }
        let size = WelcomeHeroView.sizes.first { $0 + textHeight <= available }
        if let size { heroView.size = size }
        if heroView.superview?.isHidden != (size == nil) { heroView.superview?.isHidden = size == nil }
    }

    /// At accessibility text sizes the privacy line scrolls with the rest
    /// instead of taking up space above Continue.
    private func adaptToTextSize() {
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            content.addArrangedSubview(privacyLabel)
        } else {
            footer.insertArrangedSubview(privacyLabel, at: 0)
        }
    }

    private func makeRow(_ feature: Feature) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: feature.symbolName))
        icon.tintColor = AppTheme.Color.primary
        icon.contentMode = .center
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 26, weight: .regular)
        icon.isAccessibilityElement = false
        icon.widthAnchor.constraint(equalToConstant: 44).isActive = true

        let text = UIStackView(arrangedSubviews: [
            makeLabel(feature.title, font: AppTheme.Font.headline(), color: AppTheme.Color.textPrimary),
            makeLabel(feature.message, font: AppTheme.Font.body(), color: AppTheme.Color.textSecondary),
        ])
        text.axis = .vertical
        text.spacing = 2

        let row = UIStackView(arrangedSubviews: [icon, text])
        row.alignment = .center
        row.spacing = AppTheme.Spacing.md
        // VoiceOver reads each feature as one sentence.
        row.isAccessibilityElement = true
        row.accessibilityLabel = "\(feature.title). \(feature.message)"
        return row
    }

    private func makeLabel(_ text: String, font: UIFont, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = font
        label.textColor = color
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }
}
