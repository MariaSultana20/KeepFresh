import SwiftUI

/// Home's stock overview: one stacked bar (expired · expiring soon · good)
/// and a legend whose entries open Items filtered to that status.
struct StockHealthCard: View {
    let health: StockHealth
    var onSelectStatus: (ExpiryStatus) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    title
                    Spacer(minLength: 8)
                    total
                }
                VStack(alignment: .leading, spacing: 4) {
                    title
                    total
                }
            }

            StockHealthBar(health: health)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { legendEntries }
                VStack(alignment: .leading, spacing: 0) { legendEntries }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .statCardBackground()
    }

    private var title: some View {
        Text("Your Items")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }

    private var total: some View {
        Text(StatFormat.count(health.total, "item"))
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var legendEntries: some View {
        ForEach(ExpiryStatus.allCases, id: \.self) { status in
            Button { onSelectStatus(status) } label: {
                // The dot is part of the text so it sits on the first line
                // when the label wraps at large sizes.
                (Text(Image(systemName: "circle.fill"))
                    .font(.system(size: 9)) // decorative: stays small
                    .foregroundStyle(Color.status(status))
                 + Text(" \(health.count(for: status)) \(status.label)")
                    .font(.subheadline)
                    .foregroundStyle(Color.primary))
                    .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(health.count(for: status)) \(status.label)")
            .accessibilityHint("Shows these items")
        }
    }
}

#Preview("Stock health") {
    VStack(spacing: 16) {
        StockHealthCard(health: StockHealth(expired: 2, expiringSoon: 5, good: 17))
        StockHealthCard(health: StockHealth(expired: 0, expiringSoon: 1, good: 0))
    }
    .padding()
}

#Preview("Stock health · AX5", traits: .sizeThatFitsLayout) {
    StockHealthCard(health: StockHealth(expired: 2, expiringSoon: 5, good: 17))
        .padding()
        .environment(\.dynamicTypeSize, .accessibility5)
}
