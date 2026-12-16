import SwiftUI

/// "When you throw things away": thrown-away items by how they relate to
/// the expiry date. Late buckets are red, the rest orange.
struct DiscardTimingChart: View {
    let counts: [TimingCount]

    var body: some View {
        HorizontalBarList(bars: counts.map { count in
            HorizontalBarList.Bar(
                id: count.timing.rawValue,
                label: count.timing.title,
                value: count.count,
                color: count.timing.isLate ? .statDiscarded : .status(.expiringSoon)
            )
        })
    }
}

#Preview("Discard timing") {
    DiscardTimingChart(counts: [
        TimingCount(timing: .beforeExpiry, count: 1),
        TimingCount(timing: .onTheDay, count: 2),
        TimingCount(timing: .oneToThreeDaysLate, count: 4),
        TimingCount(timing: .fourPlusDaysLate, count: 1),
    ])
    .padding()
}
