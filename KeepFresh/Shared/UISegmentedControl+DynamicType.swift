import UIKit

extension UISegmentedControl {

    /// Scales the segment titles with Dynamic Type, up to `maximumPointSize`.
    ///
    /// Stock segment titles use a fixed 13pt font. Title text attributes
    /// hold a concrete `UIFont` rather than a text style, so the font is
    /// rebuilt whenever the text size changes. Unselected titles are regular
    /// and the selected title is semibold, as in the stock control. Other
    /// title attributes (such as a foreground color) are kept.
    ///
    /// Call once per control; each call adds another trait-change observer.
    func scalesTitleFont(
        textStyle: UIFont.TextStyle,
        pointSize: CGFloat,
        maximumPointSize: CGFloat
    ) {
        applyScaledTitleFont(textStyle: textStyle, pointSize: pointSize, maximumPointSize: maximumPointSize)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (control: UISegmentedControl, _) in
            control.applyScaledTitleFont(textStyle: textStyle, pointSize: pointSize, maximumPointSize: maximumPointSize)
        }
    }

    private func applyScaledTitleFont(textStyle: UIFont.TextStyle, pointSize: CGFloat, maximumPointSize: CGFloat) {
        let metrics = UIFontMetrics(forTextStyle: textStyle)
        for (state, weight) in [(UIControl.State.normal, UIFont.Weight.regular), (.selected, .semibold)] {
            let font = metrics.scaledFont(
                for: .systemFont(ofSize: pointSize, weight: weight),
                maximumPointSize: maximumPointSize,
                compatibleWith: traitCollection
            )
            var attributes = titleTextAttributes(for: state) ?? [:]
            attributes[.font] = font
            setTitleTextAttributes(attributes, for: state)
        }
    }
}
