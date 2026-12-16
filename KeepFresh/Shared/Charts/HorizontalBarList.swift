import SwiftUI

/// Labelled horizontal bars (label · bar · count). Plain SwiftUI rather
/// than Swift Charts so long labels wrap at large text sizes instead of
/// being truncated on the axis; at accessibility sizes the label moves
/// above its bar. Used by `DiscardTimingChart` and `CategoryBarsChart`.
struct HorizontalBarList: View {

    struct Bar: Identifiable {
        let id: String
        let label: String
        let value: Int
        let color: Color
        var icon: Image?
        /// Spoken unit, e.g. "items".
        var accessibilityValue: String { StatFormat.count(value, "item") }
    }

    let bars: [Bar]
    var barHeight: CGFloat = 12

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 110

    private var maxValue: Int { max(bars.map(\.value).max() ?? 0, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(bars) { bar in
                row(bar)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(bar.label)
                    .accessibilityValue(bar.accessibilityValue)
            }
        }
        .accessibilityChartDescriptor(BarListDescriptor(bars: bars))
    }

    @ViewBuilder
    private func row(_ bar: Bar) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                label(bar)
                HStack(spacing: 8) {
                    track(bar)
                    count(bar)
                }
            }
        } else {
            HStack(spacing: 8) {
                label(bar).frame(width: labelWidth, alignment: .leading)
                track(bar)
                count(bar)
            }
        }
    }

    private func label(_ bar: Bar) -> some View {
        HStack(spacing: 6) {
            if let icon = bar.icon {
                icon.resizable().scaledToFit().frame(width: 20, height: 20)
            }
            Text(bar.label)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func track(_ bar: Bar) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.statEmptyTrack)
                Capsule().fill(bar.color)
                    .frame(width: bar.value == 0 ? 0 : max(barHeight, proxy.size.width * CGFloat(bar.value) / CGFloat(maxValue)))
            }
        }
        .frame(height: barHeight)
    }

    private func count(_ bar: Bar) -> some View {
        Text("\(bar.value)")
            .font(.subheadline.monospacedDigit().weight(.semibold))
            .frame(minWidth: 24, alignment: .trailing)
    }
}

/// Audio Graphs for a bar list: categories on X, counts on Y.
private struct BarListDescriptor: AXChartDescriptorRepresentable {
    let bars: [HorizontalBarList.Bar]

    func makeChartDescriptor() -> AXChartDescriptor {
        let xAxis = AXCategoricalDataAxisDescriptor(title: "Group", categoryOrder: bars.map(\.label))
        let maxValue = Double(bars.map(\.value).max() ?? 0)
        let yAxis = AXNumericDataAxisDescriptor(title: "Items", range: 0...max(maxValue, 1), gridlinePositions: []) { "\(Int($0)) items" }
        let series = AXDataSeriesDescriptor(
            name: "Items", isContinuous: false,
            dataPoints: bars.map { AXDataPoint(x: $0.label, y: Double($0.value)) }
        )
        return AXChartDescriptor(title: nil, summary: nil, xAxis: xAxis, yAxis: yAxis, additionalAxes: [], series: [series])
    }
}
