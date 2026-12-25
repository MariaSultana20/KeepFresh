import Foundation
import Observation

/// Insights: one month of Used / Thrown Away activity, plus a 6-month
/// trend and the most-wasted names. Every number comes from
/// `HomeStatsCalculator`; this only picks the month and words the hints.
/// UIKit-free; `InsightsView` renders it.
@MainActor
@Observable
final class InsightsViewModel {

    @ObservationIgnored private let repository: ItemEventRepository
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let monthFormatter: DateFormatter
    @ObservationIgnored private let monthNameFormatter: DateFormatter

    /// Every event, newest first.
    private(set) var events: [ItemEvent] = []
    /// First day of the month on screen.
    private(set) var month: Date
    private(set) var hasLoaded = false

    init(
        repository: ItemEventRepository,
        calendar: Calendar = .current,
        locale: Locale = .current,
        now: @escaping () -> Date = Date.init
    ) {
        self.repository = repository
        self.calendar = calendar
        self.now = now
        monthFormatter = Self.formatter("MMMMyyyy", calendar: calendar, locale: locale)
        monthNameFormatter = Self.formatter("MMMM", calendar: calendar, locale: locale)
        month = calendar.dateInterval(of: .month, for: now())?.start ?? now()
    }

    /// Re-reads events; keeps the month unless it's now out of bounds
    /// (History entries were deleted).
    func load() async throws {
        apply(events: try await repository.allEvents())
    }

    /// Shows events someone else already fetched (Home reads them once for
    /// its own cards and this). Same month rule as `load()`.
    func apply(events: [ItemEvent]) {
        self.events = events
        hasLoaded = true
        month = min(max(month, firstMonth ?? currentMonth), currentMonth)
    }

    // MARK: Month switcher

    private var stats: HomeStatsCalculator {
        HomeStatsCalculator(now: now(), calendar: calendar)
    }

    var currentMonth: Date { stats.monthInterval(for: now()).start }

    /// Month of the first event; nil with no events.
    var firstMonth: Date? {
        events.map(\.date).min().map { stats.monthInterval(for: $0).start }
    }

    var canGoBack: Bool { firstMonth.map { month > $0 } ?? false }
    var canGoForward: Bool { month < currentMonth }

    func showPreviousMonth() { step(by: -1) }
    func showNextMonth() { step(by: 1) }

    private func step(by months: Int) {
        guard months < 0 ? canGoBack : canGoForward,
              let target = calendar.date(byAdding: .month, value: months, to: month) else { return }
        month = stats.monthInterval(for: target).start
    }

    /// "December 2026"
    var monthTitle: String { monthFormatter.string(from: month) }
    /// "December"
    var monthName: String { monthNameFormatter.string(from: month) }

    // MARK: Sections

    var progress: PeriodProgress { stats.progress(events, inMonthOf: month) }

    /// No events in this month: the whole screen shows one empty state.
    var isMonthEmpty: Bool { progress.total == 0 }

    var activity: [DayActivity] { stats.activity(events, inMonthOf: month) }
    var discardTiming: [TimingCount] { stats.discardTiming(events, inMonthOf: month) }
    var wasteByCategory: [CategoryCount] { stats.wasteByCategory(events, inMonthOf: month) }
    var monthlyTrend: [MonthActivity] { stats.monthlyTrend(events, endingWith: month) }
    var mostWasted: [WastedItem] { stats.mostWasted(events) }

    /// Nothing thrown away this month: the discard sections show one line.
    var hasDiscards: Bool { progress.discarded > 0 }

    /// "Nothing thrown away in December."
    var noDiscardsText: String { "Nothing thrown away in \(monthName)." }

    /// True when more than half of the month's thrown-away items were
    /// 1+ days past their expiry date.
    var showsReminderHint: Bool {
        let counts = discardTiming
        let total = counts.reduce(0) { $0 + $1.count }
        let late = counts.filter(\.timing.isLate).reduce(0) { $0 + $1.count }
        return total > 0 && late * 2 > total
    }

    static let reminderHint = "Most of what you throw away is already expired. An earlier reminder could help."

    /// "Consider buying less bread." Nil with nothing wasted repeatedly.
    var mostWastedHint: String? {
        guard let top = mostWasted.first else { return nil }
        return "Consider buying less \(top.name.localizedLowercase)."
    }

    var emptyTitle: String { "No activity in \(monthName)" }
    static let emptyMessage = "Items you mark as Used or Thrown Away this month show up here."

    // MARK: Helpers

    private static func formatter(_ template: String, calendar: Calendar, locale: Locale) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }
}
