import UIKit

/// The app's main action button (Save, Continue, Sign In, Edit, …).
/// Encapsulates the look so no screen redefines it, and owns its own loading
/// state — swapping its title for a spinner when an action takes time, per
/// Apple's guidance to give immediate feedback rather than leaving the UI
/// looking inert.
///
/// Two styles from one control so screens stop hand-rolling a plain button
/// for secondary actions:
/// - `.primary`: solid green fill, white text — the main call to action.
/// - `.secondary`: soft green-tinted fill, green text — a lighter action
///   that sits next to a primary one (e.g. Edit beside Delete).
final class PrimaryButton: UIButton {

    enum Style {
        case primary
        case secondary
    }

    /// Changing the style re-applies colors only; the one-time view setup in
    /// `configure()` is left intact.
    var style: Style = .primary {
        didSet { applyStyle() }
    }

    private(set) var isLoadingState = false
    private var titleBeforeLoading: String?

    private lazy var activityIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.hidesWhenStopped = true
        indicator.translatesAutoresizingMaskIntoConstraints = false
        return indicator
    }()

    convenience init(style: Style) {
        self.init(frame: .zero)
        self.style = style
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    /// One-time setup: sizing, the loading spinner, and the disabled/press
    /// dimming. Colors are applied separately in `applyStyle()`.
    private func configure() {
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: AppTheme.Metrics.buttonHeight).isActive = true

        addSubview(activityIndicator)
        NSLayoutConstraint.activate([
            activityIndicator.centerXAnchor.constraint(equalTo: centerXAnchor),
            activityIndicator.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        configurationUpdateHandler = { [weak self] button in
            let isDisabledButNotLoading = button.state == .disabled && self?.isLoadingState != true
            // Dim when disabled; a lighter dip while pressed for tactile feedback.
            if isDisabledButNotLoading {
                button.alpha = 0.5
            } else {
                button.alpha = button.state == .highlighted ? 0.85 : 1.0
            }
        }

        applyStyle()
    }

    private func applyStyle() {
        var config: UIButton.Configuration
        switch style {
        case .primary:
            config = .filled()
            config.baseBackgroundColor = AppTheme.Color.primary
            config.baseForegroundColor = .white
            activityIndicator.color = .white
        case .secondary:
            config = .tinted()
            // .tinted() derives its soft fill from the foreground color.
            config.baseForegroundColor = AppTheme.Color.primary
            activityIndicator.color = AppTheme.Color.primary
        }
        config.cornerStyle = .fixed
        config.background.cornerRadius = AppTheme.Metrics.buttonCornerRadius
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = AppTheme.Font.headline()
            return outgoing
        }
        // Preserve a title set before the style changed.
        config.title = configuration?.title ?? config.title
        configuration = config
    }

    /// Shows a spinner in place of the title and disables interaction so
    /// the user can't double-submit while a sign-in/save call is in flight.
    func setLoading(_ isLoading: Bool) {
        guard isLoading != isLoadingState else { return }
        isLoadingState = isLoading
        isEnabled = !isLoading

        if isLoading {
            titleBeforeLoading = configuration?.title
            configuration?.title = ""
            activityIndicator.startAnimating()
        } else {
            activityIndicator.stopAnimating()
            configuration?.title = titleBeforeLoading
        }
    }
}
