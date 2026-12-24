import UIKit

/// The Scan Label button at the top of Add Item, its hint, and the footer
/// that says what a scan did (with Undo). Kept out of
/// `ItemEditorViewController` so the form doesn't grow further; the editor
/// only forwards taps and the view model's state.
final class LabelScanControl: UIView {

    /// Tapped when the button opens the live scanner (no menu).
    var onScan: (() -> Void)?
    var onUndo: (() -> Void)?

    private let scanButton = UIButton(type: .system)
    private let hintLabel = UILabel()
    private let messageLabel = UILabel()
    private let undoButton = UIButton(type: .system)

    private static let hint = "Point at the name, size and date."

    override init(frame: CGRect) {
        super.init(frame: frame)

        // Lighter than the photo well above it: tinted text on a pale fill.
        var config = UIButton.Configuration.tinted()
        config.image = UIImage(systemName: "text.viewfinder")
        config.imagePadding = AppTheme.Spacing.sm
        config.title = "Scan Label"
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = AppTheme.Font.headline()
            return attributes
        }
        config.cornerStyle = .large
        config.contentInsets = NSDirectionalEdgeInsets(
            top: AppTheme.Spacing.md, leading: AppTheme.Spacing.lg,
            bottom: AppTheme.Spacing.md, trailing: AppTheme.Spacing.lg
        )
        scanButton.configuration = config
        scanButton.titleLabel?.adjustsFontForContentSizeCategory = true
        scanButton.accessibilityIdentifier = "item-scan-label"
        scanButton.accessibilityHint = "Reads the name, size and expiry date from the package."
        scanButton.addAction(UIAction { [weak self] _ in self?.onScan?() }, for: .primaryActionTriggered)
        scanButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        hintLabel.text = Self.hint
        [hintLabel, messageLabel].forEach {
            $0.font = AppTheme.Font.caption()
            $0.textColor = AppTheme.Color.textSecondary
            $0.adjustsFontForContentSizeCategory = true
            $0.numberOfLines = 0
        }
        messageLabel.textColor = AppTheme.Color.textPrimary
        messageLabel.accessibilityIdentifier = "item-scan-message"

        var undoConfig = UIButton.Configuration.plain()
        undoConfig.title = "Undo"
        undoConfig.image = UIImage(systemName: "arrow.uturn.backward")
        undoConfig.imagePadding = AppTheme.Spacing.xs
        undoConfig.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
        undoConfig.contentInsets = NSDirectionalEdgeInsets(top: AppTheme.Spacing.sm, leading: 0, bottom: AppTheme.Spacing.sm, trailing: AppTheme.Spacing.lg)
        undoButton.configuration = undoConfig
        undoButton.titleLabel?.adjustsFontForContentSizeCategory = true
        undoButton.accessibilityIdentifier = "item-scan-undo"
        undoButton.accessibilityHint = "Puts back the values from before the scan."
        undoButton.addAction(UIAction { [weak self] _ in self?.onUndo?() }, for: .primaryActionTriggered)
        undoButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        let undoRow = UIStackView(arrangedSubviews: [undoButton, UIView()])
        undoRow.axis = .horizontal

        let footer = UIStackView(arrangedSubviews: [hintLabel, messageLabel, undoRow])
        footer.axis = .vertical
        footer.spacing = AppTheme.Spacing.xs
        footer.isLayoutMarginsRelativeArrangement = true
        footer.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: AppTheme.Spacing.lg, bottom: 0, trailing: AppTheme.Spacing.lg)

        let stack = UIStackView(arrangedSubviews: [scanButton, footer])
        stack.axis = .vertical
        stack.spacing = AppTheme.Spacing.sm
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        update(isReading: false, message: nil, canUndo: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Where the phone has no live scanner, the button opens this menu
    /// (Take Photo / Choose from Library) instead of calling `onScan`.
    var menu: UIMenu? {
        get { scanButton.menu }
        set {
            scanButton.menu = newValue
            scanButton.showsMenuAsPrimaryAction = newValue != nil
        }
    }

    /// Off while the form is saving.
    var isEnabled = true {
        didSet { scanButton.isEnabled = isEnabled && !isReading }
    }

    private var isReading = false
    /// Holds the button at its idle height while the spinner (taller than
    /// the symbol) shows, so the form below doesn't jump.
    private var readingHeight: NSLayoutConstraint?

    /// Shows a spinner while reading, then the result message (in place of
    /// the hint) and Undo when the scan filled something.
    func update(isReading: Bool, message: String?, canUndo: Bool) {
        if isReading, readingHeight == nil, scanButton.bounds.height > 0 {
            readingHeight = scanButton.heightAnchor.constraint(equalToConstant: scanButton.bounds.height)
            readingHeight?.isActive = true
        } else if !isReading {
            readingHeight?.isActive = false
            readingHeight = nil
        }
        self.isReading = isReading
        scanButton.configuration?.showsActivityIndicator = isReading
        // Short and on one line: the button keeps its idle height while
        // reading, and "Reading Label…" wrapped and clipped at AX sizes.
        scanButton.configuration?.title = isReading ? "Reading…" : "Scan Label"
        scanButton.configuration?.titleLineBreakMode = isReading ? .byTruncatingTail : .byWordWrapping
        scanButton.accessibilityLabel = isReading ? "Reading label" : nil
        scanButton.isEnabled = isEnabled && !isReading
        hintLabel.isHidden = message != nil
        messageLabel.text = message
        messageLabel.isHidden = message == nil
        undoButton.superview?.isHidden = !canUndo
    }
}
