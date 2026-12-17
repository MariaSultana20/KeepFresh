import Foundation

/// State of the Mark as Opened sheet: how many days the item lasts once
/// opened (starting from `OpenedShelfLife`'s suggestion) and the day it was
/// opened (today unless the user picks an earlier date). UIKit-free, so
/// it's unit tested.
struct MarkOpenedViewModel {

    let item: Item
    private(set) var days: Int
    private(set) var openedDate: Date
    private let today: Date
    private let calendar: Calendar
    private let locale: Locale

    init(item: Item, suggestedDays: Int, today: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) {
        self.item = item
        self.days = OpenedShelfLife.clamped(suggestedDays)
        self.openedDate = today
        self.today = today
        self.calendar = calendar
        self.locale = locale
    }

    let title = "Mark as Opened"
    let doneTitle = "Done"
    var dayRange: ClosedRange<Int> { OpenedShelfLife.range }

    /// Latest day the user may say they opened it: today.
    var latestOpenedDate: Date { today }

    var isOpenedToday: Bool { calendar.isDate(openedDate, inSameDayAs: today) }

    mutating func setDays(_ value: Int) {
        days = OpenedShelfLife.clamped(value)
    }

    /// Dates after today snap back to today.
    mutating func setOpenedDate(_ date: Date) {
        openedDate = calendar.startOfDay(for: date) > calendar.startOfDay(for: today) ? today : date
    }

    mutating func resetToToday() {
        openedDate = today
    }

    /// "5 days" / "1 day".
    var daysText: String { days == 1 ? "1 day" : "\(days) days" }

    /// "Opened today" or "Opened Dec 14".
    var openedText: String {
        isOpenedToday ? "Opened today" : "Opened \(shortDate(openedDate))"
    }

    /// The item as it would be saved.
    var openedItem: Item {
        var opened = item
        opened.openedAt = openedDate
        opened.openedShelfLifeDays = days
        return opened
    }

    /// "Use by Dec 21", or "Use by Jan 20 (printed date)" when the printed
    /// date still comes first.
    var useByText: String {
        let opened = openedItem
        let date = shortDate(opened.effectiveExpiryDate(calendar: calendar))
        return opened.isLimitedByOpening(calendar: calendar) ? "Use by \(date)" : "Use by \(date) (printed date)"
    }

    private func shortDate(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = locale
        return date.formatted(style)
    }
}
