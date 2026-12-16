import SwiftUI

/// A month grid (following `calendar.firstWeekday`) with a green dot on
/// days something was used and a red dot on days something was thrown
/// away. Days with activity are buttons.
struct ActivityCalendarGrid: View {
    let days: [DayActivity]
    var calendar: Calendar = .current
    var onSelectDay: (Date) -> Void = { _ in }

    @ScaledMetric(relativeTo: .caption) private var dotSize: CGFloat = 6

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    /// Weekday symbols starting at the locale's first weekday.
    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }

    private var fullWeekdaySymbols: [String] {
        let symbols = calendar.standaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }

    private var leadingBlanks: Int {
        guard let first = days.first?.date else { return 0 }
        return (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { index, symbol in
                Text(symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityLabel(fullWeekdaySymbols[index])
            }
            ForEach(0..<leadingBlanks, id: \.self) { _ in
                Color.clear.frame(height: 1).accessibilityHidden(true)
            }
            ForEach(days) { day in
                cell(day)
            }
        }
        // Seven columns can't grow with the text: past AX1 two-digit days
        // run into each other. VoiceOver still reads every day in full.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    @ViewBuilder
    private func cell(_ day: DayActivity) -> some View {
        let content = VStack(spacing: 3) {
            Text("\(calendar.component(.day, from: day.date))")
                .font(.footnote.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            HStack(spacing: 3) {
                Circle().fill(day.used > 0 ? Color.statUsed : .clear).frame(width: dotSize, height: dotSize)
                Circle().fill(day.discarded > 0 ? Color.statDiscarded : .clear).frame(width: dotSize, height: dotSize)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())

        if day.used + day.discarded > 0 {
            Button { onSelectDay(day.date) } label: { content }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.accessibilityText(day, calendar: calendar))
                .accessibilityHint("Opens History for this day")
        } else {
            content
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Self.accessibilityText(day, calendar: calendar))
        }
    }

    /// "December 9: 1 used, 1 thrown away"
    static func accessibilityText(_ day: DayActivity, calendar: Calendar) -> String {
        var style = Date.FormatStyle.dateTime.month(.wide).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        let date = day.date.formatted(style)
        guard day.used + day.discarded > 0 else { return "\(date): no activity" }
        var parts: [String] = []
        if day.used > 0 { parts.append("\(day.used) used") }
        if day.discarded > 0 { parts.append("\(day.discarded) thrown away") }
        return "\(date): " + parts.joined(separator: ", ")
    }
}

#Preview("Activity calendar") {
    let calendar = Calendar.current
    let start = calendar.dateInterval(of: .month, for: .now)!.start
    let days = (0..<31).compactMap { offset -> DayActivity? in
        guard let date = calendar.date(byAdding: .day, value: offset, to: start),
              calendar.isDate(date, equalTo: start, toGranularity: .month) else { return nil }
        return DayActivity(date: date, used: offset % 3 == 0 ? 1 : 0, discarded: offset % 5 == 0 ? 1 : 0)
    }
    return ActivityCalendarGrid(days: days).padding()
}
