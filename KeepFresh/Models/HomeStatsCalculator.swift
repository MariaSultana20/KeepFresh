import Foundation

/// How far back the Progress card on Home counts: the current week, month or
/// year *to date*. The week follows the locale's first weekday.
enum ProgressPeriod: String, Codable, CaseIterable, Identifiable {
    case week, month, year

    var id: String { rawValue }

    /// "This Week"
    var title: String {
        switch self {
        case .week: "This Week"
        case .month: "This Month"
        case .year: "This Year"
        }
    }

    /// "week", for "Nothing marked this week".
    var noun: String {
        switch self {
        case .week: "week"
        case .month: "month"
        case .year: "year"
        }
    }

    var calendarComponent: Calendar.Component {
        switch self {
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }
}

/// Current items counted by status.
struct StockHealth: Equatable {
    var expired = 0
    var expiringSoon = 0
    var good = 0

    var total: Int { expired + expiringSoon + good }

    func count(for status: ExpiryStatus) -> Int {
        switch status {
        case .expired: expired
        case .expiringSoon: expiringSoon
        case .good: good
        }
    }
}

/// One cell of Home's week strip: a day and the items expiring on it.
struct WeekDay: Equatable, Identifiable {
    /// Start of the day.
    let date: Date
    /// Sorted by name.
    let items: [Item]
    /// Nil when nothing expires that day.
    let mostUrgentStatus: ExpiryStatus?

    var id: Date { date }
}

/// What expires on one calendar date: drives the Expiry Calendar's dots.
struct DayMark: Equatable {
    let count: Int
    let mostUrgentStatus: ExpiryStatus
}

/// Used / thrown-away counts for a stretch of time.
struct PeriodProgress: Equatable {
    let period: ProgressPeriod
    let interval: DateInterval
    let used: Int
    let discarded: Int
    /// Used while expiring soon, before the expiry date.
    let usedJustInTime: Int

    var total: Int { used + discarded }

    /// Whole percent of events that were Used. Nil with no events.
    var savedPercent: Int? {
        HomeStatsCalculator.savedPercent(used: used, discarded: discarded)
    }
}

/// One day of the Insights activity calendar.
struct DayActivity: Equatable, Identifiable {
    let date: Date
    let used: Int
    let discarded: Int

    var id: Date { date }
}

/// One bar of the 6-month trend.
struct MonthActivity: Equatable, Identifiable {
    /// First day of the month.
    let month: Date
    let used: Int
    let discarded: Int

    var id: Date { month }
    var savedPercent: Int? { HomeStatsCalculator.savedPercent(used: used, discarded: discarded) }
}

/// When thrown-away items left stock, relative to their expiry date.
enum DiscardTiming: String, CaseIterable, Identifiable {
    case beforeExpiry, onTheDay, oneToThreeDaysLate, fourPlusDaysLate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .beforeExpiry: "Before expiry"
        case .onTheDay: "On the day"
        case .oneToThreeDaysLate: "1–3 days late"
        case .fourPlusDaysLate: "4+ days late"
        }
    }

    /// Late = thrown away after the expiry date had passed.
    var isLate: Bool { self == .oneToThreeDaysLate || self == .fourPlusDaysLate }

    init(daysFromExpiry days: Int) {
        switch days {
        case 1...: self = .beforeExpiry
        case 0: self = .onTheDay
        case -3 ... -1: self = .oneToThreeDaysLate
        default: self = .fourPlusDaysLate
        }
    }
}

struct TimingCount: Equatable, Identifiable {
    let timing: DiscardTiming
    let count: Int
    var id: DiscardTiming { timing }
}

struct CategoryCount: Equatable, Identifiable {
    let category: String
    let count: Int
    /// True for the "Other" bucket that groups everything past the top 5.
    var isOther = false
    var id: String { isOther ? "\u{0}other" : category }
}

struct WastedItem: Equatable, Identifiable {
    /// `ItemNameKey`, so "Bread" and "bread " count together.
    let nameKey: String
    /// The name as last written by the user.
    let name: String
    let count: Int
    var id: String { nameKey }
}

/// Every number on Home, the Expiry Calendar and Insights. Pure: give it the
/// items or events plus `now`, a calendar and the expiry policy. Statuses
/// always come from `ExpiryStatusCalculator`, never recomputed here.
struct HomeStatsCalculator {

    var now: Date
    var calendar: Calendar
    var policy: ExpiryPolicy

    init(now: Date = Date(), calendar: Calendar = .current, policy: ExpiryPolicy = .default) {
        self.now = now
        self.calendar = calendar
        self.policy = policy
    }

    static let weekLength = 7
    static let categoryLimit = 5
    static let mostWastedLimit = 3
    static let mostWastedMinimum = 2
    static let mostWastedWindowDays = 90

    /// Whole percent of events that were Used. Nil with no events. Rounding
    /// never lies: 100 only when nothing was thrown away (199 of 200 is 99),
    /// 0 only when nothing was used (1 of 300 is 1).
    static func savedPercent(used: Int, discarded: Int) -> Int? {
        let total = used + discarded
        guard total > 0 else { return nil }
        let rounded = Int((Double(used) / Double(total) * 100).rounded())
        if discarded > 0, rounded > 99 { return 99 }
        if used > 0, rounded < 1 { return 1 }
        return rounded
    }

    // MARK: Items

    func status(of item: Item) -> ExpiryStatus {
        ExpiryStatusCalculator.status(
            for: item.effectiveExpiryDate(calendar: calendar), referenceDate: now, policy: policy, calendar: calendar, timeZone: calendar.timeZone
        )
    }

    func stockHealth(_ items: [Item]) -> StockHealth {
        var health = StockHealth()
        for item in items {
            switch status(of: item) {
            case .expired: health.expired += 1
            case .expiringSoon: health.expiringSoon += 1
            case .good: health.good += 1
            }
        }
        return health
    }

    /// Items already past their expiry date, oldest first.
    func overdue(_ items: [Item]) -> [Item] {
        items.filter { status(of: $0) == .expired }.sorted { $0.effectiveExpiryDate(calendar: calendar) < $1.effectiveExpiryDate(calendar: calendar) }
    }

    var today: Date { calendar.startOfDay(for: now) }

    /// The 7 days starting today (not the locale's week start), each with the
    /// items expiring on it.
    func weekDays(_ items: [Item]) -> [WeekDay] {
        let byDay = Dictionary(grouping: items) { calendar.startOfDay(for: $0.effectiveExpiryDate(calendar: calendar)) }
        return (0..<Self.weekLength).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            let dayItems = (byDay[date] ?? []).sorted(by: Self.byName)
            return WeekDay(
                date: date, items: dayItems,
                mostUrgentStatus: dayItems.isEmpty ? nil : dayItems.map(status(of:)).min(by: Self.moreUrgent)
            )
        }
    }

    /// Every expiry date that has items, keyed by start of day.
    func dayMarks(_ items: [Item]) -> [Date: DayMark] {
        Dictionary(grouping: items) { calendar.startOfDay(for: $0.effectiveExpiryDate(calendar: calendar)) }.mapValues { dayItems in
            DayMark(
                count: dayItems.count,
                mostUrgentStatus: dayItems.map(status(of:)).min(by: Self.moreUrgent) ?? .good
            )
        }
    }

    /// Items expiring on `date`'s day, sorted by name.
    func items(_ items: [Item], expiringOn date: Date) -> [Item] {
        let day = calendar.startOfDay(for: date)
        return items.filter { calendar.startOfDay(for: $0.effectiveExpiryDate(calendar: calendar)) == day }.sorted(by: Self.byName)
    }

    // MARK: Events

    /// The selected period from its start up to now.
    func interval(for period: ProgressPeriod) -> DateInterval {
        let start = calendar.dateInterval(of: period.calendarComponent, for: now)?.start ?? today
        return DateInterval(start: start, end: max(now, start))
    }

    func progress(_ events: [ItemEvent], period: ProgressPeriod) -> PeriodProgress {
        let interval = interval(for: period)
        return progress(events, period: period, interval: interval)
    }

    /// Counts for a whole calendar month (Insights).
    func progress(_ events: [ItemEvent], inMonthOf month: Date) -> PeriodProgress {
        let interval = monthInterval(for: month)
        return progress(events, period: .month, interval: interval)
    }

    private func progress(_ events: [ItemEvent], period: ProgressPeriod, interval: DateInterval) -> PeriodProgress {
        let inPeriod = events.filter { Self.contains(interval, $0.date) }
        let used = inPeriod.filter { $0.kind == .used }
        return PeriodProgress(
            period: period, interval: interval,
            used: used.count,
            discarded: inPeriod.count - used.count,
            usedJustInTime: used.filter { $0.statusAtEvent == .expiringSoon }.count
        )
    }

    func monthInterval(for date: Date) -> DateInterval {
        calendar.dateInterval(of: .month, for: date) ?? DateInterval(start: today, duration: 0)
    }

    func events(_ events: [ItemEvent], inMonthOf month: Date) -> [ItemEvent] {
        let interval = monthInterval(for: month)
        return events.filter { Self.contains(interval, $0.date) }
    }

    /// One entry per day of the month, including days without activity.
    func activity(_ events: [ItemEvent], inMonthOf month: Date) -> [DayActivity] {
        let interval = monthInterval(for: month)
        let byDay = Dictionary(grouping: events.filter { Self.contains(interval, $0.date) }) {
            calendar.startOfDay(for: $0.date)
        }
        var days: [DayActivity] = []
        var day = interval.start
        while day < interval.end {
            let dayEvents = byDay[day] ?? []
            let used = dayEvents.filter { $0.kind == .used }.count
            days.append(DayActivity(date: day, used: used, discarded: dayEvents.count - used))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return days
    }

    /// The `count` months ending with `month`'s month, oldest first. Months
    /// before the first event are left out.
    func monthlyTrend(_ events: [ItemEvent], endingWith month: Date, count: Int = 6) -> [MonthActivity] {
        guard let firstEventDate = events.map(\.date).min() else { return [] }
        let firstMonth = monthInterval(for: firstEventDate).start
        let lastMonth = monthInterval(for: month).start
        return (0..<count).reversed().compactMap { back -> MonthActivity? in
            guard let start = calendar.date(byAdding: .month, value: -back, to: lastMonth),
                  start >= firstMonth else { return nil }
            let monthProgress = progress(events, inMonthOf: start)
            return MonthActivity(month: start, used: monthProgress.used, discarded: monthProgress.discarded)
        }
    }

    /// Thrown-away events of the month in the 4 timing buckets (all 4 always
    /// present, in order).
    func discardTiming(_ events: [ItemEvent], inMonthOf month: Date) -> [TimingCount] {
        let discarded = self.events(events, inMonthOf: month).filter { $0.kind == .discarded }
        let counts = Dictionary(grouping: discarded) { DiscardTiming(daysFromExpiry: $0.daysFromExpiry) }
            .mapValues(\.count)
        return DiscardTiming.allCases.map { TimingCount(timing: $0, count: counts[$0] ?? 0) }
    }

    /// Thrown-away events of the month per category, most first; past the
    /// top 5 the rest are summed into "Other".
    func wasteByCategory(_ events: [ItemEvent], inMonthOf month: Date) -> [CategoryCount] {
        let discarded = self.events(events, inMonthOf: month).filter { $0.kind == .discarded }
        let sorted = Dictionary(grouping: discarded) { Self.categoryName($0.category) }
            .map { CategoryCount(category: $0.key, count: $0.value.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.category.localizedStandardCompare($1.category) == .orderedAscending }
        guard sorted.count > Self.categoryLimit else { return sorted }
        let rest = sorted.dropFirst(Self.categoryLimit).reduce(0) { $0 + $1.count }
        return Array(sorted.prefix(Self.categoryLimit)) + [CategoryCount(category: "Other", count: rest, isOther: true)]
    }

    /// Names thrown away at least twice in the last 90 days, most first (top 3).
    func mostWasted(_ events: [ItemEvent]) -> [WastedItem] {
        guard let windowStart = calendar.date(byAdding: .day, value: -Self.mostWastedWindowDays, to: today) else { return [] }
        let recent = events.filter { $0.kind == .discarded && $0.date >= windowStart && $0.date <= now }
        let groups = Dictionary(grouping: recent) { ItemNameKey.key(for: $0.itemName) }
        var wasted: [WastedItem] = []
        for (key, group) in groups where !key.isEmpty && group.count >= Self.mostWastedMinimum {
            let latestName = group.max { $0.date < $1.date }?.itemName ?? key
            let name = latestName.trimmingCharacters(in: .whitespacesAndNewlines)
            wasted.append(WastedItem(nameKey: key, name: name, count: group.count))
        }
        wasted.sort(by: Self.byCountThenName)
        return Array(wasted.prefix(Self.mostWastedLimit))
    }

    // MARK: Helpers

    /// Half-open, so an event at midnight belongs to the day it starts.
    private static func contains(_ interval: DateInterval, _ date: Date) -> Bool {
        date >= interval.start && date < interval.end || (interval.duration == 0 && date == interval.start)
    }

    private static func categoryName(_ category: String) -> String {
        let trimmed = category.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Other" : trimmed
    }

    private static func byCountThenName(_ lhs: WastedItem, _ rhs: WastedItem) -> Bool {
        if lhs.count != rhs.count { return lhs.count > rhs.count }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }

    private static func byName(_ lhs: Item, _ rhs: Item) -> Bool {
        lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }

    /// Expired before expiring soon before good.
    static func moreUrgent(_ lhs: ExpiryStatus, _ rhs: ExpiryStatus) -> Bool {
        urgency(lhs) < urgency(rhs)
    }

    private static func urgency(_ status: ExpiryStatus) -> Int {
        switch status {
        case .expired: 0
        case .expiringSoon: 1
        case .good: 2
        }
    }
}
