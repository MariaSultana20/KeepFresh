import UIKit

/// Reusable row for displaying an `Item` — the "common item row" from the
/// design spec (image/name/category/expiry/status/chevron), used by both
/// the Items list and Home's "Expiring Soon" section so the two screens
/// can't drift apart on how a row looks. Matches the `Shared/ItemCell` slot
/// named in the original project structure notes.
///
/// A `UIControl`, not a plain `UIView` with a bolted-on gesture recognizer
/// — the chevron this row already draws promises drill-down, so the row
/// itself should be a real tappable control: `.touchUpInside` gives every
/// call site the standard target-action pattern already used elsewhere in
/// this codebase, plus correct press-highlight and VoiceOver button
/// semantics for free, rather than each screen wiring its own
/// `UITapGestureRecognizer` and getting those for free nowhere.
///
/// Leads with a generic picture of the product (bundled, matched by name;
/// see `BundledProductImageService`), or the category icon when the name
/// matches no known product (see `CategoryIcon`).
final class ItemRowView: UIControl {

    /// Exposed so a `.touchUpInside` target can read back which item this
    /// row represents (`sender.item`) rather than every call site having to
    /// keep its own item-per-row lookup.
    private(set) var item: Item

    private let categoryIconView: UIImageView = {
        let imageView = UIImageView()
        imageView.tintColor = AppTheme.Color.primary
        imageView.contentMode = .center
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = AppTheme.Metrics.controlCornerRadius
        imageView.layer.cornerCurve = .continuous
        // Sizes the SF Symbol glyph within the 40pt tinted slot (ignored for
        // real product photos, which fill the slot via scaleAspectFill).
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)
        return imageView
    }()

    private let nameLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.headline()
        label.textColor = AppTheme.Color.textPrimary
        label.numberOfLines = 1
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private let detailLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.caption()
        label.textColor = AppTheme.Color.textSecondary
        label.numberOfLines = 1
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private let statusLabel: InsetLabel = {
        let label = InsetLabel()
        label.font = AppTheme.Font.caption(maximumPointSize: 16)
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.layer.cornerRadius = AppTheme.Metrics.chipCornerRadius
        label.layer.masksToBounds = true
        label.textInsets = AppTheme.Metrics.chipTextInsets
        return label
    }()

    private let chevron: UIImageView = {
        let imageView = UIImageView(image: UIImage(systemName: "chevron.right"))
        imageView.tintColor = AppTheme.Color.textSecondary
        imageView.contentMode = .scaleAspectFit
        return imageView
    }()

    /// Decides the status badge; the default 7-day window unless Settings says otherwise.
    private let policy: ExpiryPolicy

    /// Name and detail lines; also holds the status badge at accessibility sizes.
    private let textStack = UIStackView()
    /// Picture, text, badge, chevron in a row.
    private let contentStack = UIStackView()

    init(item: Item, policy: ExpiryPolicy = .default) {
        self.policy = policy
        self.item = item
        super.init(frame: .zero)
        AppTheme.applyCardStyle(to: self, cornerRadius: AppTheme.Metrics.rowCornerRadius)
        configure(with: item)
        layout()
        updateLayoutForTextSize()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.updateLayoutForTextSize()
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "item-row-\(item.id.uuidString)"
    }

    /// The Items list's header row for several batches of one product:
    /// the soonest batch's picture and badge, a "Next Dec 18 · 3 batches ·
    /// 4 L" summary, and a chevron that points down while expanded.
    /// `item` is the soonest batch.
    convenience init(group: ItemsGroup, isExpanded: Bool, policy: ExpiryPolicy = .default) {
        self.init(item: group.soonest, policy: policy)
        nameLabel.text = group.displayName
        detailLabel.text = group.summary()
        chevron.image = UIImage(systemName: isExpanded ? "chevron.down" : "chevron.right")
        let status = group.soonest.status(policy: policy)
        accessibilityIdentifier = "item-group-\(group.nameKey)"
        accessibilityLabel = "\(group.displayName), \(group.summary()), soonest \(status.label)"
        accessibilityValue = isExpanded ? "Expanded" : "Collapsed"
        accessibilityHint = isExpanded ? "Hides the batches" : "Shows the batches"
        isGroupHeader = true
    }

    /// Group headers expand rather than open details or take a selection,
    /// so they keep their own hint in selection mode.
    private var isGroupHeader = false

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Hides the trailing drill-down chevron. The Items list turns this off
    /// while in multi-select mode, where tapping a row toggles selection
    /// instead of pushing Item Details, so the chevron (which promises
    /// drill-down) would be misleading. Home keeps the default (shown).
    var showsChevron: Bool {
        get { !chevron.isHidden }
        set { chevron.isHidden = !newValue }
    }

    /// Keeps VoiceOver honest while the Items list is in selection mode. The
    /// row is this cell's accessibility element, so the hosting list cell's own
    /// "selected" state and checkmark aren't announced unless we carry them
    /// here: in selection mode a double-tap toggles selection (not "opens
    /// details"), and the selected trait makes VoiceOver say "Selected".
    func updateSelectionAccessibility(isSelecting: Bool, isSelected: Bool) {
        guard !isGroupHeader else { return }
        if isSelecting {
            accessibilityHint = "Double-tap to select or deselect"
            if isSelected {
                accessibilityTraits.insert(.selected)
            } else {
                accessibilityTraits.remove(.selected)
            }
        } else {
            accessibilityHint = "Opens item details"
            accessibilityTraits.remove(.selected)
        }
    }

    /// Standard "dim while pressed" feedback, matching how `UIButton`
    /// behaves by default — free once this became a `UIControl`.
    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1.0 }
    }

    private func configure(with item: Item) {
        if let imageData = item.imageData, let photo = UIImage(data: imageData) {
            // A real product photo: fill the rounded slot edge-to-edge so it
            // reads as a thumbnail rather than a stretched/letterboxed image.
            categoryIconView.image = photo
            categoryIconView.contentMode = .scaleAspectFill
            categoryIconView.backgroundColor = .clear
            categoryIconView.layer.cornerRadius = AppTheme.Metrics.controlCornerRadius
        } else {
            // No photo (no match / offline) — fall back to the colourful
            // per-category icon (see `CategoryIcon`), drawn unclipped.
            categoryIconView.image = CategoryIcon.image(for: item.category)
            categoryIconView.contentMode = .scaleAspectFit
            categoryIconView.backgroundColor = .clear
            categoryIconView.layer.cornerRadius = 0
        }
        nameLabel.text = item.name

        detailLabel.text = ItemRowText.subtitle(for: item)

        let status = item.status(policy: policy)
        statusLabel.text = status.label
        // Soft-tinted fill with the status color as the text — the modern
        // iOS badge look, lighter than a solid white-on-color pill.
        statusLabel.backgroundColor = status.softColor
        statusLabel.textColor = status.textColor
        statusLabel.accessibilityLabel = status.label

        accessibilityLabel = "\(item.name), \(item.category), \(status.label)"
        accessibilityHint = "Opens item details"
    }

    /// At accessibility text sizes the badge beside the text leaves room
    /// for only a few letters a line, so it moves under the text and the
    /// name and detail get two lines each.
    private func updateLayoutForTextSize() {
        let isLarge = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        nameLabel.numberOfLines = isLarge ? 2 : 1
        detailLabel.numberOfLines = isLarge ? 2 : 1
        if isLarge, statusLabel.superview !== textStack {
            textStack.addArrangedSubview(statusLabel)
        } else if !isLarge, statusLabel.superview !== contentStack {
            contentStack.insertArrangedSubview(statusLabel, at: 2)
        }
    }

    private func layout() {
        textStack.addArrangedSubview(nameLabel)
        textStack.addArrangedSubview(detailLabel)
        textStack.axis = .vertical
        // Leading, so the badge keeps its own width when it moves in here.
        textStack.alignment = .leading
        textStack.spacing = 2
        // Arranged subviews of a UIControl don't receive touches by default
        // interference-free, but they also shouldn't themselves intercept
        // the row's own touch handling — none of them are interactive, so
        // this is just defensive rather than fixing an observed bug.
        textStack.isUserInteractionEnabled = false

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        chevron.translatesAutoresizingMaskIntoConstraints = false

        categoryIconView.translatesAutoresizingMaskIntoConstraints = false
        [categoryIconView, textStack, statusLabel, chevron].forEach(contentStack.addArrangedSubview)
        contentStack.axis = .horizontal
        contentStack.alignment = .center
        contentStack.spacing = AppTheme.Spacing.md
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.isUserInteractionEnabled = false
        addSubview(contentStack)

        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: topAnchor, constant: AppTheme.Spacing.md),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -AppTheme.Spacing.md),
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: AppTheme.Spacing.lg),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -AppTheme.Spacing.lg),

            // No fixed chip height — the inset label sizes to its text so the
            // badge grows with Dynamic Type instead of clipping.
            chevron.widthAnchor.constraint(equalToConstant: 12),
            chevron.heightAnchor.constraint(equalToConstant: 16),
            // 40pt: large enough to recognize a product photo at a glance.
            categoryIconView.widthAnchor.constraint(equalToConstant: 40),
            categoryIconView.heightAnchor.constraint(equalToConstant: 40),
        ])

        // Keeps the status chip and chevron from being compressed before
        // the name/detail text truncates — the text is the element that
        // should give way first on a narrow screen or long item name.
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        categoryIconView.setContentCompressionResistancePriority(.required, for: .horizontal)
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
}
