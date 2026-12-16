import Charts
import SwiftUI

/// A donut of used (green) vs thrown away (red) with the saved percentage
/// in the middle. Shown as one VoiceOver element; the caller labels it.
struct SavedRing: View {
    let used: Int
    let discarded: Int
    var diameter: CGFloat = 96

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var percent: Int? { HomeStatsCalculator.savedPercent(used: used, discarded: discarded) }

    private struct Slice: Identifiable {
        let id: String
        let value: Int
        let color: Color
    }

    private var slices: [Slice] {
        guard used + discarded > 0 else { return [Slice(id: "empty", value: 1, color: .statEmptyTrack)] }
        return [
            Slice(id: "used", value: used, color: .statUsed),
            Slice(id: "discarded", value: discarded, color: .statDiscarded),
        ]
    }

    var body: some View {
        ZStack {
            Chart(slices) { slice in
                SectorMark(angle: .value("Count", slice.value), innerRadius: .ratio(0.7), angularInset: 1)
                    .foregroundStyle(slice.color)
            }
            .chartLegend(.hidden)
            .animation(reduceMotion ? nil : .default, value: used)
            .animation(reduceMotion ? nil : .default, value: discarded)

            VStack(spacing: 0) {
                Text(percent.map { "\($0)%" } ?? "–")
                    .font(.system(.title2, design: .rounded).weight(.bold))
                Text("saved")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(diameter * 0.18)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(percent.map { "\($0) percent saved" } ?? "Nothing saved yet")
    }
}

#Preview("Saved ring") {
    HStack(spacing: 24) {
        SavedRing(used: 8, discarded: 2)
        SavedRing(used: 0, discarded: 0)
        SavedRing(used: 1, discarded: 3, diameter: 140)
    }
    .padding()
}
