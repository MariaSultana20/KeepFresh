import SwiftUI
import UIKit

/// The one bridge from SwiftUI to `EmptyStateView`, so the stats cards and
/// Insights show exactly the same empty state as the UIKit screens instead
/// of a SwiftUI look-alike.
struct EmptyStateRepresentable: UIViewRepresentable {
    let symbolName: String
    let title: String
    var message: String?
    var actionTitle: String?
    /// Inside a card the card already draws the surface, so the empty
    /// state drops its own fill.
    var isInsideCard = false
    var onAction: (() -> Void)?

    func makeUIView(context: Context) -> EmptyStateView {
        let view = EmptyStateView(symbolName: symbolName, title: title, message: message, actionTitle: actionTitle)
        if isInsideCard { view.backgroundColor = .clear }
        view.setContentCompressionResistancePriority(.required, for: .vertical)
        return view
    }

    func updateUIView(_ view: EmptyStateView, context: Context) {
        view.onActionTapped = onAction
    }

    /// Fills the offered width and takes the height Auto Layout needs for
    /// it, so wrapped text at large sizes is never clipped.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: EmptyStateView, context: Context) -> CGSize? {
        let width = proposal.width ?? UIView.layoutFittingExpandedSize.width
        let size = uiView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        return CGSize(width: width, height: size.height)
    }
}

#Preview("Empty state in a card") {
    VStack {
        EmptyStateRepresentable(
            symbolName: "chart.pie", title: "No progress yet",
            message: "Mark items as Used or Thrown Away to see how much you save.", isInsideCard: true
        )
        .background(Color.statCard, in: RoundedRectangle(cornerRadius: 16))
        EmptyStateRepresentable(symbolName: "chart.bar", title: "No activity in December")
    }
    .padding()
}
