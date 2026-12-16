import Foundation

/// Presentation logic for the Expiry Calendar: which days carry a dot, how
/// big and what colour it is, which days can be shown, and what is listed
/// for the selected day. UIKit-free so it can be unit-tested.
@MainActor
final class ExpiryCalendarViewModel {
    /// A dot under a calendar day: tinted by its most urgent item, larger
    /// when several items expire that day.
    struct Decoration: Equatable {
        enum Size: Equatable { case small, large }
        let status: ExpiryStatus
        let size: Size
        let count: Int
    }

    /// Days with this many items or more get the large dot.
    static let largeDotThreshold = 3

    private let itemRepository: ItemRepository
    private let expiryPolicy: ExpiryPolicyProvider
    private let now: () -> Date
    let calendar: Calendar

    private(set) var items: [Item] = []
    private(set) var marks: [Date: DayMark] = [:]
    /// Start of the selected day; today until the user picks another.
    private(set) var selectedDay: Date

    init(
        itemRepository: ItemRepository,
        expiryPolicy: @escaping ExpiryPolicyProvider = { .default },
        calendar: Calendar = .current,
        now: @escaping () -> Date = Date.init
    ) {
        self.itemRepository = itemRepository
        self.expiryPolicy = expiryPolicy
        self.calendar = calendar
        self.now = now
        selectedDay = calendar.startOfDay(for: now())
    }

    private var stats: HomeStatsCalculator {
        HomeStatsCalculator(now: now(), calendar: calendar, policy: expiryPolicy())
    }

    var policy: ExpiryPolicy { expiryPolicy() }

    var today: Date { calendar.startOfDay(for: now()) }

    /// Fetches items and recomputes the dots. Returns every day whose dot
    /// may have changed (old and new marked days), for a targeted reload.
    @discardableResult
    func load() async throws -> Set<Date> {
        let fetched = try await itemRepository.fetchAll()
        let previous = marks
        items = fetched
        // Recompute even unchanged days: the policy or "today" may have moved.
        marks = stats.dayMarks(fetched)
        return Set(previous.keys).union(marks.keys)
    }

    func select(_ date: Date) {
        selectedDay = calendar.startOfDay(for: date)
    }

    func decoration(for date: Date) -> Decoration? {
        guard let mark = marks[calendar.startOfDay(for: date)] else { return nil }
        return Decoration(
            status: mark.mostUrgentStatus,
            size: mark.count >= Self.largeDotThreshold ? .large : .small,
            count: mark.count
        )
    }

    func decoration(for components: DateComponents) -> Decoration? {
        guard let date = date(from: components) else { return nil }
        return decoration(for: date)
    }

    func date(from components: DateComponents) -> Date? {
        var dayOnly = DateComponents(year: components.year, month: components.month, day: components.day)
        dayOnly.calendar = calendar
        return calendar.date(from: dayOnly)
    }

    func components(for date: Date) -> DateComponents {
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.calendar = calendar
        return components
    }

    /// From the oldest expired item (or today) to a month past the latest
    /// expiry (or a month past today), so the user can't scroll into empty
    /// years but can always look a month ahead.
    var dateRange: DateInterval {
        let days = marks.keys
        let start = min(days.min() ?? today, today)
        let lastDay = max(days.max() ?? today, today)
        let monthLater = calendar.date(byAdding: .month, value: 1, to: lastDay) ?? lastDay
        let end = calendar.dateInterval(of: .month, for: monthLater)?.end ?? monthLater
        return DateInterval(start: start, end: max(end, start))
    }

    var itemsOnSelectedDay: [Item] {
        stats.items(items, expiringOn: selectedDay)
    }

    /// "Today", "Tomorrow" or "Fri, Dec 18".
    var selectedDayTitle: String {
        HomeUpNext.dayTitle(for: selectedDay, today: today, calendar: calendar, locale: calendar.locale ?? .current)
    }

    static let emptyTitle = "Nothing expiring on this day"
}
