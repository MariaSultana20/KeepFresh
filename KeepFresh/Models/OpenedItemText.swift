import Foundation

/// Wording for an opened item, shared by the item rows and Item Details so
/// they never disagree. Pure (takes the reference date, calendar and
/// locale), so it's unit tested. The dates come from `Item`'s effective
/// expiry rules; nothing here decides status.
enum OpenedItemText {

    /// Details badge: "Opened · 3 days left", "Opened · Last day",
    /// "Opened · Expired". Nil for a sealed item (it shows its status).
    static func badge(for item: Item, referenceDate: Date = Date(), calendar: Calendar = .current) -> String? {
        guard item.isOpened else { return nil }
        let days = ExpiryStatusCalculator.daysUntilExpiry(
            from: item.effectiveExpiryDate(calendar: calendar), referenceDate: referenceDate,
            calendar: calendar, timeZone: calendar.timeZone
        )
        switch days {
        case ..<0: return "Opened · Expired"
        case 0: return "Opened · Last day"
        case 1: return "Opened · 1 day left"
        default: return "Opened · \(days) days left"
        }
    }

    /// Row prefix: "Opened · " for an opened item, "" otherwise.
    static func rowPrefix(for item: Item) -> String {
        item.isOpened ? "Opened · " : ""
    }

    /// Details "Use by" row: the effective date, plus where it comes from:
    /// "(opened Dec 16)", or "(printed)" when the printed date still comes
    /// first. The caller formats `date` like its other dates.
    static func useBy(for item: Item, calendar: Calendar = .current, locale: Locale = .current) -> (date: Date, source: String)? {
        guard item.isOpened, let openedAt = item.openedAt else { return nil }
        let date = item.effectiveExpiryDate(calendar: calendar)
        guard item.isLimitedByOpening(calendar: calendar) else { return (date, "(printed)") }
        return (date, "(opened \(shortDate(openedAt, calendar: calendar, locale: locale)))")
    }

    private static func shortDate(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = locale
        return date.formatted(style)
    }
}
