import UIKit

/// Home's "Overview | Progress" switch: two equal segments under the large
/// title, a sliding pill on the chosen one, and a coloured "% used this
/// month" chip beside "Progress".
///
/// Custom because `UISegmentedControl` shows only a title or an image per
/// segment, never a coloured chip. It behaves like one: a tap on the other
/// segment moves the selection and sends `.valueChanged`; a tap on the
/// chosen one does nothing.
///
/// VoiceOver reads it as a tab bar ("Progress, 80% used this month, tab,
/// 2 of 2"). Text grows with Dynamic Type up to AX1; past that a long press
/// shows the segment in the Large Content Viewer, as the tab bar does.
final class HomeSectionSwitch: UIControl {

    enum Section: Int, CaseIterable {
        case overview, progress

        var title: String {
            switch self {
            case .overview: "Overview"
            case .progress: "Progress"
            }
        }

        var accessibilityIdentifier: String {
            switch self {
            case .overview: "home-switch-overview"
            case .progress: "home-switch-progress"
            }
        }
    }

    private(set) var selectedSection: Section = .overview

    /// This month's score on the Progress segment; nil hides the chip.
    var badge: HomeProgressBadge? {
        didSet {
            guard badge != oldValue else { return }
            updateBadge()
        }
    }

    private static let trackInset: CGFloat = 3
    private static let minimumTrackHeight: CGFloat = 36

    private let track = UIView()
    /// Opaque backing under the translucent track, so rows scrolled under
    /// the pinned switch don't show through its labels.
    private let trackBacking = UIView()
    private let pill = UIView()
    private let segmentStack = UIStackView()
    private lazy var segments = Section.allCases.map { section in
        let segment = Segment(section: section)
        segment.onActivate = { [weak self] in self?.choose(section) }
        return segment
    }
    private var progressSegment: Segment { segments[Section.progress.rawValue] }

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Past AX1 the text stops growing; the Large Content Viewer takes over.
        maximumContentSizeCategory = .accessibilityMedium

        trackBacking.backgroundColor = AppTheme.Color.background
        trackBacking.layer.cornerRadius = AppTheme.Metrics.controlCornerRadius
        trackBacking.layer.cornerCurve = .continuous
        trackBacking.isUserInteractionEnabled = false
        trackBacking.translatesAutoresizingMaskIntoConstraints = false
        addSubview(trackBacking)

        track.backgroundColor = AppTheme.Color.segmentTrack
        track.layer.cornerRadius = AppTheme.Metrics.controlCornerRadius
        track.layer.cornerCurve = .continuous
        track.isUserInteractionEnabled = false
        track.translatesAutoresizingMaskIntoConstraints = false
        addSubview(track)

        pill.backgroundColor = AppTheme.Color.segmentPill
        pill.layer.cornerRadius = AppTheme.Metrics.controlCornerRadius - Self.trackInset
        pill.layer.cornerCurve = .continuous
        pill.layer.shadowColor = UIColor.black.cgColor
        pill.layer.shadowOpacity = 0.08
        pill.layer.shadowRadius = 4
        pill.layer.shadowOffset = CGSize(width: 0, height: 2)
        pill.isUserInteractionEnabled = false
        track.addSubview(pill)

        segmentStack.axis = .horizontal
        segmentStack.distribution = .fillEqually
        segmentStack.isUserInteractionEnabled = false
        segmentStack.translatesAutoresizingMaskIntoConstraints = false
        segments.forEach { segmentStack.addArrangedSubview($0) }
        track.addSubview(segmentStack)

        let inset = Self.trackInset
        NSLayoutConstraint.activate([
            // 4 pt above and below a 36 pt track: a 44 pt touch target.
            track.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            track.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            track.leadingAnchor.constraint(equalTo: leadingAnchor),
            track.trailingAnchor.constraint(equalTo: trailingAnchor),
            track.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumTrackHeight),
            trackBacking.topAnchor.constraint(equalTo: track.topAnchor),
            trackBacking.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            trackBacking.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            trackBacking.trailingAnchor.constraint(equalTo: track.trailingAnchor),

            segmentStack.topAnchor.constraint(equalTo: track.topAnchor, constant: inset),
            segmentStack.bottomAnchor.constraint(equalTo: track.bottomAnchor, constant: -inset),
            segmentStack.leadingAnchor.constraint(equalTo: track.leadingAnchor, constant: inset),
            segmentStack.trailingAnchor.constraint(equalTo: track.trailingAnchor, constant: -inset),
        ])

        // The control groups its segments; each segment is the element.
        isAccessibilityElement = false
        accessibilityTraits = .tabBar
        accessibilityContainerType = .semanticGroup

        addInteraction(UILargeContentViewerInteraction(delegate: self))
        updateSelection(animated: false)
        updateBadge()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var accessibilityElements: [Any]? {
        get { segments }
        set {}
    }

    /// Moves the selection without sending `.valueChanged` (the caller
    /// already knows).
    func setSelectedSection(_ section: Section, animated: Bool) {
        guard section != selectedSection else { return }
        selectedSection = section
        updateSelection(animated: animated)
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        // Not animated here: a rotation or text-size change just snaps.
        if pill.layer.animationKeys()?.isEmpty ?? true {
            pill.frame = pillFrame(for: selectedSection)
        }
    }

    private func pillFrame(for section: Section) -> CGRect {
        segmentStack.layoutIfNeeded()
        // The segment's own frame, so right-to-left layouts follow.
        let segmentFrame = segments[section.rawValue].frame
        return segmentStack.convert(segmentFrame, to: track)
    }

    private func updateSelection(animated: Bool) {
        for segment in segments {
            segment.isSelected = segment.section == selectedSection
        }
        let target = pillFrame(for: selectedSection)
        guard animated, window != nil else {
            pill.frame = target
            return
        }
        if UIAccessibility.isReduceMotionEnabled {
            // A cross-fade in place of the slide.
            UIView.animate(withDuration: 0.12, animations: { self.pill.alpha = 0 }) { _ in
                self.pill.frame = target
                UIView.animate(withDuration: 0.12) { self.pill.alpha = 1 }
            }
        } else {
            UIView.animate(
                withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.pill.frame = target
            }
        }
    }

    private func updateBadge() {
        progressSegment.badge = badge
        setNeedsLayout()
    }

    // MARK: Touches

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        segment(at: touch.location(in: self))?.isHighlighted = true
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let hovered = segment(at: touch.location(in: self))
        segments.forEach { $0.isHighlighted = $0 === hovered }
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        segments.forEach { $0.isHighlighted = false }
        guard let touch, let segment = segment(at: touch.location(in: self)) else { return }
        choose(segment.section)
    }

    override func cancelTracking(with event: UIEvent?) {
        segments.forEach { $0.isHighlighted = false }
    }

    private func choose(_ section: Section) {
        guard section != selectedSection else { return }
        setSelectedSection(section, animated: true)
        sendActions(for: .valueChanged)
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    private func segment(at point: CGPoint) -> Segment? {
        guard bounds.insetBy(dx: 0, dy: -8).contains(point) else { return nil }
        return segments.first { segment in
            let frame = segment.convert(segment.bounds, to: self)
            return point.x >= frame.minX && point.x < frame.maxX
        }
    }
}

extension HomeSectionSwitch: UILargeContentViewerInteractionDelegate {
    func largeContentViewerInteraction(
        _ interaction: UILargeContentViewerInteraction, itemAt point: CGPoint
    ) -> (any UILargeContentViewerItem)? {
        segment(at: point)
    }

    func largeContentViewerInteraction(
        _ interaction: UILargeContentViewerInteraction, didEndOn item: (any UILargeContentViewerItem)?, at point: CGPoint
    ) {
        guard let segment = item as? Segment else { return }
        choose(segment.section)
    }
}

// MARK: - Segment

/// One segment: its title and, on Progress, the chip. The accessibility
/// element VoiceOver lands on.
private final class Segment: UIView {

    let section: HomeSectionSwitch.Section
    /// VoiceOver's double-tap or Full Keyboard Access's Space.
    var onActivate: (() -> Void)?

    var isSelected = false {
        didSet {
            titleLabel.font = Self.titleFont(selected: isSelected)
            updateAccessibility()
        }
    }

    var isHighlighted = false {
        didSet { contentStack.alpha = isHighlighted && !isSelected ? 0.5 : 1 }
    }

    var badge: HomeProgressBadge? {
        didSet {
            chip.isHidden = badge == nil
            if let badge {
                chip.text = badge.text()
                chip.textColor = Self.textColor(for: badge.tier)
                chip.backgroundColor = Self.fillColor(for: badge.tier)
            }
            updateAccessibility()
            setNeedsLayout()
        }
    }

    private let titleLabel = UILabel()
    private let chip = InsetLabel()
    private let contentStack = UIStackView()

    init(section: HomeSectionSwitch.Section) {
        self.section = section
        super.init(frame: .zero)

        titleLabel.text = section.title
        titleLabel.font = Self.titleFont(selected: false)
        titleLabel.textColor = AppTheme.Color.textPrimary
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textAlignment = .center
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        chip.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .systemFont(ofSize: 12, weight: .semibold))
        chip.adjustsFontForContentSizeCategory = true
        chip.textInsets = UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6)
        chip.layer.cornerRadius = 7
        chip.layer.cornerCurve = .continuous
        chip.layer.masksToBounds = true
        chip.accessibilityIdentifier = "home-progress-badge"
        chip.isHidden = true
        chip.setContentCompressionResistancePriority(.required, for: .horizontal)
        chip.setContentHuggingPriority(.required, for: .horizontal)

        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(chip)
        contentStack.axis = .horizontal
        contentStack.alignment = .center
        contentStack.spacing = 6
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentStack)
        NSLayoutConstraint.activate([
            contentStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            contentStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            contentStack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 6),
            contentStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            contentStack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 4),
            contentStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -4),
        ])

        isAccessibilityElement = true
        accessibilityIdentifier = section.accessibilityIdentifier
        showsLargeContentViewer = true
        largeContentTitle = section.title
        updateAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Title and chip side by side while they fit; the chip wraps under
        // the title when they don't (large text, narrow iPhone, long words).
        let available = bounds.width - 12
        let titleWidth = titleLabel.intrinsicContentSize.width
        let chipWidth = chip.isHidden ? 0 : chip.intrinsicContentSize.width + contentStack.spacing
        let axis: NSLayoutConstraint.Axis = titleWidth + chipWidth > available ? .vertical : .horizontal
        if contentStack.axis != axis {
            contentStack.axis = axis
            contentStack.spacing = axis == .vertical ? 2 : 6
        }
        titleLabel.numberOfLines = axis == .vertical ? 0 : 1
    }

    override func accessibilityActivate() -> Bool {
        onActivate?()
        return true
    }

    private func updateAccessibility() {
        // The badge goes in the label: inside a `.tabBar` container the
        // system reports a tab's value as its selection state instead.
        accessibilityLabel = [section.title, badge?.accessibilityValue()]
            .compactMap { $0 }
            .joined(separator: ", ")
        accessibilityTraits = isSelected ? [.button, .selected] : .button
        largeContentTitle = badge.map { "\(section.title) \($0.text())" } ?? section.title
    }

    private static func titleFont(selected: Bool) -> UIFont {
        UIFontMetrics(forTextStyle: .subheadline)
            .scaledFont(for: .systemFont(ofSize: 15, weight: selected ? .semibold : .medium))
    }

    private static func textColor(for tier: HomeProgressBadge.Tier) -> UIColor {
        switch tier {
        case .good: AppTheme.Color.goodText
        case .fair: AppTheme.Color.expiringSoonText
        case .low: AppTheme.Color.expiredText
        }
    }

    private static func fillColor(for tier: HomeProgressBadge.Tier) -> UIColor {
        switch tier {
        case .good: AppTheme.Color.opaqueSoftTint(AppTheme.Color.good)
        case .fair: AppTheme.Color.opaqueSoftTint(AppTheme.Color.expiringSoon)
        case .low: AppTheme.Color.opaqueSoftTint(AppTheme.Color.expired)
        }
    }
}
