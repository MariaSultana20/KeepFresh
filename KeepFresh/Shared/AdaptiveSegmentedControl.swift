import UIKit

/// A segmented control that becomes a pop-up menu button when its titles
/// don't fit: at large text sizes, on narrow iPhones, or with long
/// translations.
///
/// The stock `UISegmentedControl` truncates titles it can't fit and has no
/// public multi-line mode. Instead of reaching into its private label views,
/// this shows the segments while every title fits at full width, and
/// otherwise a single "Status: Expiring Soon" button whose menu lists the
/// same options (the fallback Apple's own apps use). Both show the same
/// selection, and a change made by the user in either sends `.valueChanged`,
/// so callers use it like a `UISegmentedControl`.
///
/// The decision is made from the segments' measured width, not from a
/// text-size threshold, so it holds for any screen width and title length.
final class AdaptiveSegmentedControl: UIControl {

    /// The inline segments, exposed for styling (fonts, tint).
    let segmentedControl: UISegmentedControl
    /// The fallback pop-up button, exposed for styling.
    let menuButton = UIButton(configuration: .gray())

    /// True while the menu button stands in for the segments.
    private(set) var isShowingMenu = false

    /// Optional image per option, shown beside its title in the menu
    /// (segments stay text-only). Indexed like the titles.
    var menuImages: [UIImage?] = [] {
        didSet { updateMenuButton() }
    }

    private let titles: [String]
    /// Names the choice on the menu button ("Status: Expiring Soon") and
    /// for VoiceOver.
    private let menuLabel: String
    private let stackView = UIStackView()

    var selectedSegmentIndex: Int {
        get { segmentedControl.selectedSegmentIndex }
        set {
            segmentedControl.selectedSegmentIndex = newValue
            updateMenuButton()
        }
    }

    init(titles: [String], menuLabel: String) {
        self.titles = titles
        self.menuLabel = menuLabel
        segmentedControl = UISegmentedControl(items: titles)
        super.init(frame: .zero)

        segmentedControl.apportionsSegmentWidthsByContent = true
        segmentedControl.selectedSegmentIndex = 0
        segmentedControl.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)

        menuButton.showsMenuAsPrimaryAction = true
        // A fixed radius rather than .capsule: a pill on one line, but a
        // title wrapped over several lines at the largest text sizes would
        // turn a capsule into an oval.
        menuButton.configuration?.cornerStyle = .fixed
        menuButton.configuration?.background.cornerRadius = 22
        menuButton.configuration?.baseForegroundColor = .label
        menuButton.configuration?.image = UIImage(systemName: "chevron.up.chevron.down")
        menuButton.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption2)
        menuButton.configuration?.imagePlacement = .trailing
        menuButton.configuration?.imagePadding = AppTheme.Spacing.xs
        menuButton.accessibilityLabel = menuLabel
        menuButton.isHidden = true
        menuButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        // A stack drops hidden subviews from layout, so the control's height
        // follows whichever of the two is showing.
        stackView.axis = .vertical
        stackView.addArrangedSubview(segmentedControl)
        stackView.addArrangedSubview(menuButton)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        // The segments' needed width changes with the text size.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (control: AdaptiveSegmentedControl, _) in
            control.setNeedsLayout()
        }
        updateMenuButton()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        // Hiding a view only changes the height, so the next pass sees the
        // same width and makes the same choice: no layout loop.
        let showMenu = segmentedControl.intrinsicContentSize.width > bounds.width
        guard showMenu != isShowingMenu else { return }
        isShowingMenu = showMenu
        segmentedControl.isHidden = showMenu
        menuButton.isHidden = !showMenu
    }

    /// Applies a selection the user made in either the segments or the menu.
    func selectFromUser(_ index: Int) {
        guard titles.indices.contains(index), index != selectedSegmentIndex else { return }
        selectedSegmentIndex = index
        sendActions(for: .valueChanged)
    }

    @objc private func segmentChanged() {
        updateMenuButton()
        sendActions(for: .valueChanged)
    }

    /// Rebuilds the menu (checkmark on the selected option) and the
    /// button's title. Called on every selection change, from either side.
    private func updateMenuButton() {
        let selected = selectedSegmentIndex
        let actions = titles.enumerated().map { index, title -> UIAction in
            let image = menuImages.indices.contains(index) ? menuImages[index] : nil
            return UIAction(title: title, image: image, state: index == selected ? .on : .off) { [weak self] _ in
                self?.selectFromUser(index)
            }
        }
        menuButton.menu = UIMenu(options: .singleSelection, children: actions)
        let selectedTitle = titles.indices.contains(selected) ? titles[selected] : ""
        menuButton.configuration?.title = "\(menuLabel): \(selectedTitle)"
        menuButton.accessibilityValue = selectedTitle
    }
}
