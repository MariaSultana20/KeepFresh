import Foundation

/// One day in Home's week strip.
struct WeekStripDay: Equatable, Identifiable {
    let date: Date
    /// Status counts of the items expiring on this day.
    let health: StockHealth
    let mostUrgentStatus: ExpiryStatus?
    let isToday: Bool
    var id: Date { date }
    var count: Int { health.total }
}

/// Items expiring on one day, under a "Today" / "Tomorrow" / "Fri, Dec 18"
/// caption in Home's Up Next list.
struct UpNextGroup: Equatable, Identifiable {
    let date: Date
    let title: String
    let items: [Item]
    var id: Date { date }
}

/// What Home's week strip and Up Next list show. UIKit-free; built from
/// `HomeStatsCalculator` so status rules stay in `ExpiryStatusCalculator`.
struct HomeUpNext: Equatable {
    /// Rows shown without a selected day; the rest sit behind "See all".
    static let rowLimit = 5

    let strip: [WeekStripDay]
    /// Expired items, pinned above the list as one "Review" row.
    let expiredCount: Int
    /// The day picked in the strip, or nil for the next seven days.
    let selectedDay: Date?
    let groups: [UpNextGroup]
    /// Items in the next seven days not shown because of `rowLimit`.
    let hiddenCount: Int

    var isEmpty: Bool { groups.isEmpty }

    init(items: [Item], selectedDay: Date?, stats: HomeStatsCalculator, locale: Locale = .current) {
        let calendar = stats.calendar
        let today = stats.today
        let weekDays = stats.weekDays(items)
        strip = weekDays.map { day in
            var health = StockHealth()
            for item in day.items {
                switch stats.status(of: item) {
                case .expired: health.expired += 1
                case .expiringSoon: health.expiringSoon += 1
                case .good: health.good += 1
                }
            }
            return WeekStripDay(
                date: day.date, health: health, mostUrgentStatus: day.mostUrgentStatus,
                isToday: day.date == today
            )
        }
        expiredCount = stats.overdue(items).count

        let title = { (date: Date) in
            Self.dayTitle(for: date, today: today, calendar: calendar, locale: locale)
        }
        if let selectedDay {
            let day = calendar.startOfDay(for: selectedDay)
            self.selectedDay = day
            let dayItems = stats.items(items, expiringOn: day)
            groups = dayItems.isEmpty ? [] : [UpNextGroup(date: day, title: title(day), items: dayItems)]
            hiddenCount = 0
        } else {
            self.selectedDay = nil
            let upcoming = weekDays.flatMap(\.items)
            let shown = Array(upcoming.prefix(Self.rowLimit))
            var groups: [UpNextGroup] = []
            for item in shown {
                let day = calendar.startOfDay(for: item.effectiveExpiryDate(calendar: calendar))
                if let last = groups.last, last.date == day {
                    groups[groups.count - 1] = UpNextGroup(date: day, title: last.title, items: last.items + [item])
                } else {
                    groups.append(UpNextGroup(date: day, title: title(day), items: [item]))
                }
            }
            self.groups = groups
            hiddenCount = upcoming.count - shown.count
        }
    }

    /// "Today", "Tomorrow", else a short weekday and date ("Fri, Dec 18").
    static func dayTitle(for date: Date, today: Date, calendar: Calendar, locale: Locale) -> String {
        let day = calendar.startOfDay(for: date)
        if day == today { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today), day == tomorrow {
            return "Tomorrow"
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("EEEMMMd")
        return formatter.string(from: day)
    }

    /// VoiceOver label for a strip cell: "Friday, December 18, today,
    /// 2 items, 1 expiring soon, 1 good".
    static func accessibilityLabel(for day: WeekStripDay, calendar: Calendar, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        var parts = [formatter.string(from: day.date)]
        if day.isToday { parts.append("today") }
        parts.append(day.count == 0 ? "no items" : (day.count == 1 ? "1 item" : "\(day.count) items"))
        for status in ExpiryStatus.allCases where day.health.count(for: status) > 0 {
            parts.append("\(day.health.count(for: status)) \(status.label.lowercased())")
        }
        return parts.joined(separator: ", ")
    }
}
