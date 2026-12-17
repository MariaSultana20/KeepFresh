import Foundation

/// Turns items and history into spreadsheet files (RFC 4180 CSV).
///
/// Pure: everything time-related comes in through the initializer, so the
/// output is the same on every run. Values are written for machines, not
/// people — ISO dates (2026-12-17) and a "." decimal point whatever the
/// phone's language — so Numbers, Excel and scripts all read them alike.
struct CSVExporter {

    var referenceDate: Date
    var policy: ExpiryPolicy
    var calendar: Calendar

    init(referenceDate: Date = Date(), policy: ExpiryPolicy = .default, calendar: Calendar = .current) {
        self.referenceDate = referenceDate
        self.policy = policy
        self.calendar = calendar
    }

    static let itemsHeader = [
        "name", "category", "quantity", "unit", "purchase_date", "printed_expiry", "effective_expiry",
        "status", "opened_at", "note", "added_at",
    ]
    static let historyHeader = ["date", "item", "category", "quantity", "unit", "outcome", "days_from_expiry"]

    /// One row per item, soonest effective expiry first.
    func itemsCSV(_ items: [Item]) -> String {
        let rows = items
            .sorted { $0.effectiveExpiryDate(calendar: calendar) < $1.effectiveExpiryDate(calendar: calendar) }
            .map { item in
                [
                    item.name,
                    item.category,
                    Self.number(item.quantity),
                    item.unit.rawValue,
                    item.purchaseDate.map(day) ?? "",
                    day(item.expiryDate),
                    day(item.effectiveExpiryDate(calendar: calendar)),
                    item.status(referenceDate: referenceDate, policy: policy, calendar: calendar, timeZone: calendar.timeZone).rawValue,
                    item.openedAt.map(day) ?? "",
                    item.note ?? "",
                    day(item.createdAt),
                ]
            }
        return Self.csv(header: Self.itemsHeader, rows: rows)
    }

    /// One row per history record, newest first.
    func historyCSV(_ events: [ItemEvent]) -> String {
        let rows = events
            .sorted { $0.date > $1.date }
            .map { event in
                [
                    day(event.date),
                    event.itemName,
                    event.category,
                    Self.number(event.quantity),
                    event.unit.rawValue,
                    event.kind == .used ? "used" : "thrown_away",
                    String(event.daysFromExpiry),
                ]
            }
        return Self.csv(header: Self.historyHeader, rows: rows)
    }

    /// The bytes to write to disk: UTF-8 with a byte-order mark, which is
    /// what makes Excel read accents ("Crème fraîche") correctly instead of
    /// guessing an old Windows encoding.
    static func fileData(_ csv: String) -> Data {
        Data("\u{FEFF}\(csv)".utf8)
    }

    // MARK: Formatting

    static func csv(header: [String], rows: [[String]]) -> String {
        ([header] + rows)
            .map { $0.map(field).joined(separator: ",") }
            .joined(separator: "\r\n") + "\r\n"
    }

    /// Quotes a field when it holds a comma, a quote or a line break, and
    /// doubles any quote inside it (RFC 4180 §2.6–2.7).
    static func field(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return value }
        return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    /// "2", "1.5", "0.25": no grouping, no exponent, "." always.
    static func number(_ value: Double) -> String {
        if value.rounded() == value, abs(value) < 1e15 { return String(Int64(value)) }
        return String(value)
    }

    private func day(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
