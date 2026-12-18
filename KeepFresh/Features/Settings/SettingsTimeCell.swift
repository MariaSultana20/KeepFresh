import UIKit

/// The Reminder Time row: title (with its icon tile) plus an inline time
/// picker. At standard text sizes the picker sits on the trailing edge like
/// any value. At accessibility sizes there's no room beside the title (it
/// would break letter by letter), so the picker moves under it, the way
/// stacked rows show their value.
///
/// The title still comes from a list content configuration, so fonts,
/// margins and the separator match the other Settings rows.
final class SettingsTimeCell: UITableViewCell {

    static let reuseIdentifier = "SettingsTimeCell"
    /// Gap between the title and the stacked picker.
    private static let stackedSpacing: CGFloat = 4
    /// Gap between a wrapped title and the inline picker.
    private static let inlineSpacing: CGFloat = 8

    /// Called with the picked time (only the hour and minute matter).
    var onTimeChange: ((Date) -> Void)?

    private let picker: UIDatePicker = {
        let picker = UIDatePicker()
        picker.datePickerMode = .time
        picker.preferredDatePickerStyle = .compact
        picker.minuteInterval = 15
        picker.accessibilityLabel = "Reminder Time"
        picker.accessibilityIdentifier = "settings-reminder-time-picker"
        return picker
    }()

    /// The picker never moves between views (moving it in and out of
    /// `accessoryView` lost it when the text size changed live); only the
    /// active constraints change.
    private var layoutConstraints: [NSLayoutConstraint] = []

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        picker.translatesAutoresizingMaskIntoConstraints = false
        picker.addTarget(self, action: #selector(pickerChanged), for: .valueChanged)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(content: UIListContentConfiguration, time: Date) {
        // Don't reset the picker mid-edit when the row is reconfigured.
        if picker.date != time {
            picker.setDate(time, animated: false)
        }
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let margins = content.directionalLayoutMargins
        let pickerSize = picker.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        // A value cell's content margin is narrow on the trailing side (an
        // accessory normally adds the rest); line the picker up with the
        // values and chevrons on the other rows instead.
        let trailingInset = directionalLayoutMargins.trailing

        // Setting the configuration first lets the cell install its content
        // view; the picker then goes on top of it.
        var content = content
        if stacked {
            // Room under the title for the picker.
            content.directionalLayoutMargins.bottom = margins.bottom + Self.stackedSpacing + pickerSize.height
        } else {
            // Room on the trailing edge, so a long title wraps before the picker.
            content.directionalLayoutMargins.trailing = trailingInset + Self.inlineSpacing + pickerSize.width
        }
        contentConfiguration = content

        if picker.superview !== contentView {
            picker.removeFromSuperview()
            contentView.addSubview(picker)
        }
        contentView.bringSubviewToFront(picker)
        NSLayoutConstraint.deactivate(layoutConstraints)
        // A compact picker has no intrinsic width: unpinned, it stretches and
        // draws its pill at the trailing edge. Pin it to the measured pill.
        let width = picker.widthAnchor.constraint(equalToConstant: pickerSize.width)
        if stacked {
            layoutConstraints = [
                picker.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: margins.leading),
                picker.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -margins.bottom),
                picker.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -margins.trailing),
                width,
            ]
        } else {
            layoutConstraints = [
                // The guide (not a number read now) stays right when the
                // margins change after a live text-size switch.
                picker.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
                picker.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
                // At large (non-accessibility) sizes the picker can be taller
                // than one line of title: grow the row rather than clip it.
                picker.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: Self.stackedSpacing),
                width,
            ]
        }
        NSLayoutConstraint.activate(layoutConstraints)
    }

    @objc private func pickerChanged() {
        onTimeChange?(picker.date)
    }
}
