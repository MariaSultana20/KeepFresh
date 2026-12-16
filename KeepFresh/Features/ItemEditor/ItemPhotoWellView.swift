import UIKit

/// The tappable photo at the top of the Item Editor (and its counterpart on
/// Item Details): a square picture with a small badge, and a caption under
/// it. Tapping opens `menu` straight away (no extra confirmation step).
///
/// Three looks:
/// - `.userPhoto`: the user's own photo, pencil badge, "Edit Photo".
/// - `.automatic`: the automatic catalog picture, camera badge,
///   "Add Your Photo", so it's clear the picture can be replaced.
/// - `.empty`: a camera placeholder, "Add Photo".
final class ItemPhotoWellView: UIButton {

    enum Content: Equatable {
        case userPhoto(Data)
        case automatic(Data)
        case empty
    }

    static let photoSize: CGFloat = 112

    private let photoView: UIImageView = {
        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = AppTheme.Metrics.cardCornerRadius
        imageView.layer.cornerCurve = .continuous
        imageView.backgroundColor = AppTheme.Color.groupedCardBackground
        imageView.tintColor = AppTheme.Color.textSecondary
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 32, weight: .regular)
        return imageView
    }()

    private let badgeView: UIImageView = {
        let imageView = UIImageView()
        imageView.contentMode = .center
        imageView.tintColor = .white
        imageView.backgroundColor = AppTheme.Color.primary
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        imageView.layer.cornerRadius = 15
        imageView.layer.borderWidth = 2
        imageView.layer.borderColor = AppTheme.Color.groupedBackground.cgColor
        return imageView
    }()

    private let captionLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.body()
        label.adjustsFontForContentSizeCategory = true
        label.textColor = AppTheme.Color.primary
        label.textAlignment = .center
        label.numberOfLines = 0
        return label
    }()

    private(set) var content: Content = .empty

    init() {
        super.init(frame: .zero)
        showsMenuAsPrimaryAction = true
        accessibilityIdentifier = "item-photo-button"
        accessibilityLabel = "Item photo"
        accessibilityHint = "Shows photo options."

        let stack = UIStackView(arrangedSubviews: [photoView, captionLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = AppTheme.Spacing.sm
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        badgeView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        addSubview(badgeView)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            photoView.widthAnchor.constraint(equalToConstant: Self.photoSize),
            photoView.heightAnchor.constraint(equalToConstant: Self.photoSize),
            badgeView.widthAnchor.constraint(equalToConstant: 30),
            badgeView.heightAnchor.constraint(equalToConstant: 30),
            badgeView.centerXAnchor.constraint(equalTo: photoView.trailingAnchor, constant: -6),
            badgeView.centerYAnchor.constraint(equalTo: photoView.bottomAnchor, constant: -6),
        ])
        setContent(.empty)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            // CGColor borders don't follow Dark Mode on their own.
            self.badgeView.layer.borderColor = AppTheme.Color.groupedBackground.cgColor
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setContent(_ content: Content) {
        self.content = content
        switch content {
        case .userPhoto(let data):
            photoView.contentMode = .scaleAspectFill
            photoView.image = UIImage(data: data)
            badgeView.image = UIImage(systemName: "pencil")
            captionLabel.text = "Edit Photo"
            accessibilityValue = "Your photo"
        case .automatic(let data):
            photoView.contentMode = .scaleAspectFill
            photoView.image = UIImage(data: data)
            badgeView.image = UIImage(systemName: "camera.fill")
            captionLabel.text = "Add Your Photo"
            accessibilityValue = "Automatic picture"
        case .empty:
            photoView.contentMode = .center
            photoView.image = UIImage(systemName: "camera")
            badgeView.image = UIImage(systemName: "plus")
            captionLabel.text = "Add Photo"
            accessibilityValue = "No photo"
        }
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1 }
    }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : 0.5 }
    }
}
