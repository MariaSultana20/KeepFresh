import UIKit

/// An outlined "Continue with X" button used for third-party sign-in
/// options that aren't the native `ASAuthorizationAppleIDButton` (which
/// Apple requires be rendered with its own control, not a custom look-alike).
final class SocialSignInButton: UIButton {

    convenience init(title: String, symbolName: String) {
        self.init(frame: .zero)
        configure(title: title, symbolName: symbolName)
    }

    private func configure(title: String, symbolName: String) {
        var config = UIButton.Configuration.plain()
        config.baseForegroundColor = AppTheme.Color.textPrimary
        // Template SF Symbol, tinted to the label color so it adapts to Dark
        // Mode. When the official multicolor Google "G" asset is added to the
        // catalog, swap it in here with `.alwaysOriginal` (Google's brand
        // guidelines require their own mark rather than a recreated glyph).
        config.image = UIImage(systemName: symbolName)
        config.imagePadding = 12
        config.imagePlacement = .leading
        config.title = title
        config.background.strokeColor = AppTheme.Color.separator
        config.background.strokeWidth = AppTheme.Metrics.hairline
        config.background.cornerRadius = AppTheme.Metrics.buttonCornerRadius
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = AppTheme.Font.headline()
            return outgoing
        }
        configuration = config

        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: AppTheme.Metrics.buttonHeight).isActive = true

        configurationUpdateHandler = { button in
            if button.state == .disabled {
                button.alpha = 0.5
            } else {
                button.alpha = button.state == .highlighted ? 0.85 : 1.0
            }
        }
    }
}
