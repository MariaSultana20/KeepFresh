import Foundation

/// A filter another screen can open the Items tab with: Home's stock
/// legend and overdue row pick a status, its week strip a day, and Up
/// Next's See all the next 7 days. Pure, so the matching is unit-tested
/// and Home and Items can't disagree about which items a filter means.
enum ItemsFilter: Equatable {
    case status(ExpiryStatus)
    /// Items expiring on this day.
    case day(Date)
    /// Items expiring from today through `count - 1` days from now.
    case nextDays(Int)

    static let nextWeek = ItemsFilter.nextDays(HomeStatsCalculator.weekLength)

    func matches(_ item: Item, policy: ExpiryPolicy, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        switch self {
        case .status(let status):
            return ExpiryStatusCalculator.status(
                for: item.effectiveExpiryDate(calendar: calendar), referenceDate: now, policy: policy, calendar: calendar, timeZone: calendar.timeZone
            ) == status
        case .day(let day):
            return calendar.isDate(item.effectiveExpiryDate(calendar: calendar), inSameDayAs: day)
        case .nextDays(let count):
            let today = calendar.startOfDay(for: now)
            guard let end = calendar.date(byAdding: .day, value: count, to: today) else { return false }
            let expiry = item.effectiveExpiryDate(calendar: calendar)
            return expiry >= today && expiry < end
        }
    }

    /// Title of the chip Items shows for a date filter ("Dec 18",
    /// "Next 7 Days"). Status filters show as the selected segment instead,
    /// so they have no chip.
    func chipTitle(calendar: Calendar = .current, locale: Locale = .current) -> String? {
        switch self {
        case .status:
            return nil
        case .day(let day):
            let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .month(.abbreviated).day()
            return day.formatted(style)
        case .nextDays(let count):
            return "Next \(count) Days"
        }
    }

    /// Spoken form of the chip ("Filter: December 18").
    func chipAccessibilityLabel(calendar: Calendar = .current, locale: Locale = .current) -> String? {
        switch self {
        case .status:
            return nil
        case .day(let day):
            let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .month(.wide).day()
            return "Filter: " + day.formatted(style)
        case .nextDays(let count):
            return "Filter: next \(count) days"
        }
    }
}
