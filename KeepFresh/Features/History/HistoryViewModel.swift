import Foundation

/// Settings › Data › History: every Used / Thrown Away record, newest
/// first, grouped by month. Insights opens it narrowed to one day.
/// UIKit-free; the view controller renders `sections` and forwards deletes.
@MainActor
final class HistoryViewModel {

    struct Row: Hashable {
        let id: ItemEvent.ID
        /// "Milk"
        let title: String
        /// "1 L · Used · 2 days before expiry · Dec 14"
        let subtitle: String
        let kind: ItemEvent.Kind
        let accessibilityLabel: String
    }

    struct Section: Hashable {
        /// First day of the month.
        let id: Date
        /// "December 2026"
        let title: String
        let rows: [Row]
    }

    static let emptyTitle = "Nothing here yet"
    static let emptyMessage = "Mark items as Used or Thrown Away to build your history."

    private let repository: ItemEventRepository
    private let calendar: Calendar
    /// Start of the day to show, or nil for the whole history.
    let day: Date?
    private let monthFormatter: DateFormatter
    private let dayFormatter: DateFormatter

    private(set) var sections: [Section] = []
    private(set) var hasLoaded = false

    var isEmpty: Bool { sections.isEmpty }

    init(repository: ItemEventRepository, day: Date? = nil, calendar: Calendar = .current, locale: Locale = .current) {
        self.repository = repository
        self.calendar = calendar
        self.day = day.map { calendar.startOfDay(for: $0) }
        monthFormatter = DateFormatter()
        monthFormatter.calendar = calendar
        monthFormatter.timeZone = calendar.timeZone
        monthFormatter.locale = locale
        monthFormatter.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.locale = locale
        dayFormatter.setLocalizedDateFormatFromTemplate("MMMd")
        titleFormatter = DateFormatter()
        titleFormatter.calendar = calendar
        titleFormatter.timeZone = calendar.timeZone
        titleFormatter.locale = locale
        titleFormatter.setLocalizedDateFormatFromTemplate("MMMMd")
    }

    private let titleFormatter: DateFormatter

    /// "History", or "December 9" for one day.
    var title: String {
        guard let day else { return "History" }
        return titleFormatter.string(from: day)
    }

    /// Shown when the list is empty.
    var emptyStateTitle: String {
        guard let day else { return Self.emptyTitle }
        return "Nothing marked on \(titleFormatter.string(from: day))"
    }

    var emptyStateMessage: String? {
        day == nil ? Self.emptyMessage : nil
    }

    func load() async throws {
        let events = try await repository.events(in: dayInterval)
        sections = makeSections(events)
        hasLoaded = true
    }

    private var dayInterval: DateInterval? {
        guard let day else { return nil }
        return calendar.dateInterval(of: .day, for: day)
    }

    /// Removes one record. Only the history changes; items are untouched.
    func delete(id: ItemEvent.ID) async throws {
        try await repository.delete(id: id)
        sections = sections.compactMap { section in
            let rows = section.rows.filter { $0.id != id }
            return rows.isEmpty ? nil : Section(id: section.id, title: section.title, rows: rows)
        }
    }

    // MARK: Formatting

    private func makeSections(_ events: [ItemEvent]) -> [Section] {
        // Events arrive newest first, so months and rows keep that order.
        var order: [Date] = []
        var grouped: [Date: [Row]] = [:]
        for event in events {
            let month = calendar.dateInterval(of: .month, for: event.date)?.start ?? event.date
            if grouped[month] == nil { order.append(month) }
            grouped[month, default: []].append(row(for: event))
        }
        return order.map { Section(id: $0, title: monthFormatter.string(from: $0), rows: grouped[$0] ?? []) }
    }

    private func row(for event: ItemEvent) -> Row {
        let amount = "\(Item.formatQuantity(event.quantity)) \(event.unit.displayName)"
        let kind = Self.kindText(event.kind)
        let timing = Self.timingText(daysFromExpiry: event.daysFromExpiry)
        let day = dayFormatter.string(from: event.date)
        return Row(
            id: event.id,
            title: event.itemName,
            subtitle: [amount, kind, timing, day].joined(separator: " · "),
            kind: event.kind,
            accessibilityLabel: "\(event.itemName), \(amount), \(kind), \(timing), \(day)"
        )
    }

    static func kindText(_ kind: ItemEvent.Kind) -> String {
        switch kind {
        case .used: "Used"
        case .discarded: "Thrown Away"
        }
    }

    static func timingText(daysFromExpiry days: Int) -> String {
        switch days {
        case 0: return "on expiry day"
        case 1: return "1 day before expiry"
        case 2...: return "\(days) days before expiry"
        case -1: return "1 day after expiry"
        default: return "\(-days) days after expiry"
        }
    }
}
