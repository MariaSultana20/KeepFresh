import Charts
import SwiftUI

/// Stacked used / thrown-away bars per month, with the saved percentage
/// above each bar.
struct MonthlyTrendChart: View {
    let months: [MonthActivity]
    var calendar: Calendar = .current

    @ScaledMetric(relativeTo: .caption) private var chartHeight: CGFloat = 180

    private enum Kind: String, CaseIterable {
        case used = "Used"
        case discarded = "Thrown away"
    }

    private struct Segment: Identifiable {
        let month: Date
        let kind: Kind
        let count: Int
        let savedPercent: Int?
        var id: String { "\(month.timeIntervalSince1970)-\(kind.rawValue)" }
    }

    private var segments: [Segment] {
        months.flatMap { month in
            [
                Segment(month: month.month, kind: .used, count: month.used, savedPercent: nil),
                Segment(month: month.month, kind: .discarded, count: month.discarded, savedPercent: month.savedPercent),
            ]
        }
    }

    var body: some View {
        Chart(segments) { segment in
            BarMark(
                x: .value("Month", segment.month, unit: .month, calendar: calendar),
                y: .value("Items", segment.count)
            )
            .foregroundStyle(by: .value("Kind", segment.kind.rawValue))
            .annotation(position: .top, spacing: 2) {
                if segment.kind == .discarded, let percent = segment.savedPercent {
                    Text("\(percent)%")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityLabel(monthName(segment.month))
            .accessibilityValue("\(segment.kind.rawValue): \(segment.count)")
        }
        .chartForegroundStyleScale([Kind.used.rawValue: Color.statUsed, Kind.discarded.rawValue: Color.statDiscarded])
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartLegend(position: .bottom, alignment: .leading)
        .frame(height: max(chartHeight, 160))
        .accessibilityChartDescriptor(TrendDescriptor(months: months, name: monthName))
    }

    private func monthName(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.month(.wide).year()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}

private struct TrendDescriptor: AXChartDescriptorRepresentable {
    let months: [MonthActivity]
    let name: (Date) -> String

    func makeChartDescriptor() -> AXChartDescriptor {
        let labels = months.map { name($0.month) }
        let maxValue = Double(months.map { max($0.used, $0.discarded) }.max() ?? 0)
        let xAxis = AXCategoricalDataAxisDescriptor(title: "Month", categoryOrder: labels)
        let yAxis = AXNumericDataAxisDescriptor(title: "Items", range: 0...max(maxValue, 1), gridlinePositions: []) { "\(Int($0)) items" }
        let used = AXDataSeriesDescriptor(
            name: "Used", isContinuous: false,
            dataPoints: zip(labels, months).map { AXDataPoint(x: $0, y: Double($1.used)) }
        )
        let discarded = AXDataSeriesDescriptor(
            name: "Thrown away", isContinuous: false,
            dataPoints: zip(labels, months).map { AXDataPoint(x: $0, y: Double($1.discarded)) }
        )
        return AXChartDescriptor(
            title: "6-month trend", summary: nil, xAxis: xAxis, yAxis: yAxis, additionalAxes: [], series: [used, discarded]
        )
    }
}

#Preview("Monthly trend") {
    let calendar = Calendar.current
    let start = calendar.dateInterval(of: .month, for: .now)!.start
    let months = (0..<6).reversed().map { back in
        MonthActivity(month: calendar.date(byAdding: .month, value: -back, to: start)!, used: 6 + back, discarded: back % 3)
    }
    return MonthlyTrendChart(months: months).padding()
}
