import SwiftUI

/// Seven days from today. Each cell shows the weekday, date and how many
/// items expire that day, tinted by the most urgent status. Tapping a day
/// filters Up Next to it; tapping it again clears the filter.
struct WeekStrip: View {
    let days: [WeekStripDay]
    let selectedDay: Date?
    var calendar: Calendar = .current
    var onSelect: (Date) -> Void = { _ in }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // Seven cells can't share the width at these sizes: scroll.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(days) { cell(for: $0).frame(minWidth: 88) }
                }
            }
            .scrollClipDisabled()
        } else {
            HStack(spacing: 6) {
                ForEach(days) { cell(for: $0).frame(maxWidth: .infinity) }
            }
        }
    }

    private func cell(for day: WeekStripDay) -> some View {
        let isSelected = day.date == selectedDay
        return Button { onSelect(day.date) } label: {
            VStack(spacing: 4) {
                Text(day.date, format: .dateTime.weekday(.abbreviated))
                    .font(.caption)
                    .foregroundStyle(isSelected ? Color.white : .secondary)
                Text(day.date, format: .dateTime.day())
                    .font(.headline)
                    .foregroundStyle(isSelected ? Color.white : .primary)
                badge(for: day, isSelected: isSelected)
            }
            .lineLimit(1)
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color(uiColor: AppTheme.Color.primary) : Color.statCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color(uiColor: AppTheme.Color.primary), lineWidth: day.isToday && !isSelected ? 2 : 0)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(HomeUpNext.accessibilityLabel(for: day, calendar: calendar))
        .accessibilityHint(isSelected ? "Shows the whole week" : "Shows items expiring this day")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func badge(for day: WeekStripDay, isSelected: Bool) -> some View {
        if let status = day.mostUrgentStatus {
            Text("\(day.count)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(isSelected ? Color.statusText(status) : Color.white)
                .padding(.horizontal, 6)
                .frame(minWidth: 22, minHeight: 18)
                .background(Capsule().fill(isSelected ? Color.white : Color.status(status)))
        } else {
            // Keeps every cell the same height.
            Text("0").font(.caption.weight(.semibold)).frame(minHeight: 18).hidden()
        }
    }
}

#Preview("Week strip") {
    let today = Calendar.current.startOfDay(for: .now)
    let days = (0..<7).map { offset in
        let date = Calendar.current.date(byAdding: .day, value: offset, to: today)!
        let health = offset == 0 ? StockHealth(expired: 0, expiringSoon: 2, good: 0)
            : offset == 4 ? StockHealth(expired: 0, expiringSoon: 0, good: 1) : StockHealth()
        let status: ExpiryStatus? = offset == 0 ? .expiringSoon : offset == 4 ? .good : nil
        return WeekStripDay(date: date, health: health, mostUrgentStatus: status, isToday: offset == 0)
    }
    return VStack(spacing: 24) {
        WeekStrip(days: days, selectedDay: nil)
        WeekStrip(days: days, selectedDay: days[4].date)
        WeekStrip(days: days, selectedDay: nil).environment(\.dynamicTypeSize, .accessibility5)
    }
    .padding()
}
