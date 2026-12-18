import UIKit

/// Shown instead of the app when its data can't be opened. Renders the
/// choices and forwards taps to `StoreRecoveryCoordinator`.
final class StoreRecoveryViewController: UIViewController {

    var onTryAgain: (() -> Void)?
    var onContactSupport: (() -> Void)?
    var onStartFresh: (() -> Void)?

    private let showsContactSupport: Bool
    private let tryAgainButton = PrimaryButton(style: .primary)

    init(showsContactSupport: Bool) {
        self.showsContactSupport = showsContactSupport
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Shows a spinner on Try Again while the store is being opened.
    func setWorking(_ isWorking: Bool) {
        tryAgainButton.setLoading(isWorking)
        view.isUserInteractionEnabled = !isWorking
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.Color.background

        let message = EmptyStateView(
            symbolName: "exclamationmark.triangle",
            title: "KeepFresh Can't Open Your Data",
            message: "This can happen when your device is low on storage or the data is damaged. "
                + "Try again first. If you just restarted your device, unlock it and try again."
        )

        tryAgainButton.setTitle("Try Again", for: .normal)
        tryAgainButton.addAction(UIAction { [weak self] _ in self?.onTryAgain?() }, for: .touchUpInside)

        var buttons: [UIView] = [tryAgainButton]
        if showsContactSupport {
            let support = PrimaryButton(style: .secondary)
            support.setTitle("Contact Support", for: .normal)
            support.addAction(UIAction { [weak self] _ in self?.onContactSupport?() }, for: .touchUpInside)
            buttons.append(support)
        }

        // Destructive and rarely right, so a plain red button below the rest.
        var startFreshConfig = UIButton.Configuration.plain()
        startFreshConfig.title = "Start Fresh…"
        startFreshConfig.baseForegroundColor = .systemRed
        let startFresh = UIButton(configuration: startFreshConfig)
        startFresh.titleLabel?.adjustsFontForContentSizeCategory = true
        startFresh.addAction(UIAction { [weak self] _ in self?.onStartFresh?() }, for: .touchUpInside)
        buttons.append(startFresh)

        let buttonStack = UIStackView(arrangedSubviews: buttons)
        buttonStack.axis = .vertical
        buttonStack.spacing = AppTheme.Spacing.md
        for button in buttons {
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: AppTheme.Metrics.buttonHeight).isActive = true
        }

        let content = UIStackView(arrangedSubviews: [message, buttonStack])
        content.axis = .vertical
        content.spacing = AppTheme.Spacing.xxl
        content.translatesAutoresizingMaskIntoConstraints = false

        // Scrolls at large text sizes, where it no longer fits.
        let scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(content)
        view.addSubview(scrollView)

        let margin = AppTheme.Metrics.screenMargin
        let contentGuide = scrollView.contentLayoutGuide
        let frame = scrollView.frameLayoutGuide
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            content.topAnchor.constraint(greaterThanOrEqualTo: contentGuide.topAnchor, constant: margin),
            content.bottomAnchor.constraint(lessThanOrEqualTo: contentGuide.bottomAnchor, constant: -margin),
            content.centerYAnchor.constraint(equalTo: frame.centerYAnchor).withPriority(.defaultLow),
            content.leadingAnchor.constraint(equalTo: frame.leadingAnchor, constant: margin),
            content.trailingAnchor.constraint(equalTo: frame.trailingAnchor, constant: -margin),
            contentGuide.heightAnchor.constraint(greaterThanOrEqualTo: frame.heightAnchor),
        ])
    }
}

private extension NSLayoutConstraint {
    func withPriority(_ priority: UILayoutPriority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
