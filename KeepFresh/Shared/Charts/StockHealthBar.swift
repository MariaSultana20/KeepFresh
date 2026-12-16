import Charts
import SwiftUI

/// One stacked bar of current stock: expired · expiring soon · good, in
/// proportion. Read by VoiceOver as one element.
struct StockHealthBar: View {
    let health: StockHealth
    var height: CGFloat = 14

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var segments: [(status: ExpiryStatus, count: Int)] {
        ExpiryStatus.allCases.map { ($0, health.count(for: $0)) }.filter { $0.count > 0 }
    }

    var body: some View {
        Chart(segments, id: \.status) { segment in
            BarMark(x: .value("Items", segment.count), y: .value("Stock", "Stock"), height: .fixed(height))
                .foregroundStyle(Color.status(segment.status))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartXScale(domain: 0...max(health.total, 1))
        .chartPlotStyle { $0.background(Color.statEmptyTrack) }
        .frame(height: height)
        .clipShape(Capsule())
        .animation(reduceMotion ? nil : .default, value: health)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityText(health))
    }

    static func accessibilityText(_ health: StockHealth) -> String {
        "\(health.expired) expired, \(health.expiringSoon) expiring soon, \(health.good) good"
    }
}

#Preview("Stock health bar") {
    VStack(spacing: 20) {
        StockHealthBar(health: StockHealth(expired: 2, expiringSoon: 5, good: 17))
        StockHealthBar(health: StockHealth(expired: 0, expiringSoon: 0, good: 4))
        StockHealthBar(health: StockHealth())
    }
    .padding()
}
