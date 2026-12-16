import UIKit

/// The account card at the top of Settings, like the Apple ID row in the
/// iPhone Settings app: initials avatar, name, email and a chevron. Read by
/// VoiceOver as one element.
final class SettingsAccountCell: UITableViewCell {

    static let reuseIdentifier = "SettingsAccountCell"
    private static let avatarSize: CGFloat = 56

    private let avatarView: UIView = {
        let view = UIView()
        view.backgroundColor = AppTheme.Color.softTint(AppTheme.Color.primary)
        view.layer.cornerRadius = SettingsAccountCell.avatarSize / 2
        view.layer.cornerCurve = .circular
        return view
    }()

    private let initialsLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 22, weight: .semibold)
        label.textColor = AppTheme.Color.primary
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        return label
    }()

    private let glyphView: UIImageView = {
        let imageView = UIImageView(image: UIImage(systemName: "person.fill"))
        imageView.tintColor = AppTheme.Color.primary
        imageView.contentMode = .scaleAspectFit
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 24, weight: .medium)
        return imageView
    }()

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.headline()
        label.textColor = AppTheme.Color.textPrimary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let subtitleLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.caption()
        label.textColor = AppTheme.Color.textSecondary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        accessoryType = .disclosureIndicator

        [initialsLabel, glyphView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            avatarView.addSubview($0)
            NSLayoutConstraint.activate([
                $0.centerXAnchor.constraint(equalTo: avatarView.centerXAnchor),
                $0.centerYAnchor.constraint(equalTo: avatarView.centerYAnchor),
            ])
        }
        initialsLabel.widthAnchor.constraint(lessThanOrEqualTo: avatarView.widthAnchor, constant: -8).isActive = true

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.axis = .vertical
        textStack.spacing = 2

        let stack = UIStackView(arrangedSubviews: [avatarView, textStack])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = AppTheme.Spacing.md
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            avatarView.widthAnchor.constraint(equalToConstant: Self.avatarSize),
            avatarView.heightAnchor.constraint(equalToConstant: Self.avatarSize),
            stack.topAnchor.constraint(equalTo: contentView.layoutMarginsGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: contentView.layoutMarginsGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
        ])
        avatarView.setContentCompressionResistancePriority(.required, for: .horizontal)

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "Shows your name, email, Sign Out and Delete Account."
        accessibilityIdentifier = "settings-account-cell"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(initials: String, title: String, subtitle: String?, accessibilityLabel: String) {
        initialsLabel.text = initials
        initialsLabel.isHidden = initials.isEmpty
        glyphView.isHidden = !initials.isEmpty
        titleLabel.text = title
        subtitleLabel.text = subtitle
        subtitleLabel.isHidden = subtitle == nil
        self.accessibilityLabel = accessibilityLabel
    }
}
