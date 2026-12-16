import Foundation

/// Several batches of one product (same `ItemNameKey`), shown as one
/// expandable row in Items. Batches are kept soonest-expiring first.
struct ItemsGroup: Equatable {
    let nameKey: String
    /// At least two, sorted by expiry date (soonest first).
    let batches: [Item]

    var soonest: Item { batches[0] }
    /// Name as the user typed it on the soonest batch.
    var displayName: String { soonest.name }

    /// Sum of the batches' quantities, only when every batch uses the same
    /// unit: "2 L" and "500 mL" can't be added up without guessing.
    var total: (quantity: Double, unit: Item.Unit)? {
        let unit = soonest.unit
        guard batches.allSatisfy({ $0.unit == unit }) else { return nil }
        return (batches.reduce(0) { $0 + $1.quantity }, unit)
    }

    /// "Next Dec 18 · 3 batches · 4 L" for the group row. The next date
    /// leads because it's what the row is for and the line truncates at the
    /// end; the total is left out when units differ.
    func summary(calendar: Calendar = .current, locale: Locale = .current) -> String {
        var parts = [
            "Next \(Self.shortDate(soonest.effectiveExpiryDate(calendar: calendar), calendar: calendar, locale: locale))",
            "\(batches.count) batches",
        ]
        if let total { parts.append("\(Item.formatQuantity(total.quantity)) \(total.unit.displayName)") }
        return parts.joined(separator: " · ")
    }

    /// "Dec 18", in the user's locale.
    static func shortDate(_ date: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: date)
    }

    static func == (lhs: ItemsGroup, rhs: ItemsGroup) -> Bool {
        lhs.nameKey == rhs.nameKey && lhs.batches == rhs.batches
    }
}

/// One top-level row of the Items list.
enum ItemsListEntry: Equatable {
    case single(Item)
    case group(ItemsGroup)
}

/// Groups same-name batches for the Items list, and finds an item's other
/// batches for the editor hint and Item Details. Pure, so it's unit-tested
/// and every screen agrees on what "the same product" means.
enum ItemGrouping {

    enum Sort: CaseIterable {
        case expirySoonest, expiryLatest, nameAscending
    }

    /// Top-level rows for `items` (already filtered by search, status,
    /// category and date). A group forms only when at least two of the
    /// visible items share a name key; a lone batch stays a plain row.
    ///
    /// Expiry sorts place a group by its soonest batch (latest batch for
    /// "Latest"); name sort places it by name. Batches inside a group are
    /// always soonest first.
    static func entries(for items: [Item], sort: Sort) -> [ItemsListEntry] {
        let byKey = Dictionary(grouping: items) { ItemNameKey.key(for: $0.name) }
        var seen: Set<String> = []
        var entries: [ItemsListEntry] = []
        for item in items {
            let key = ItemNameKey.key(for: item.name)
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            let batches = byKey[key] ?? [item]
            if batches.count >= 2, !key.isEmpty {
                entries.append(.group(ItemsGroup(nameKey: key, batches: batches.sorted(by: expiryAscending))))
            } else {
                entries.append(contentsOf: batches.map(ItemsListEntry.single))
            }
        }
        return entries.sorted { precedes($0, $1, sort: sort) }
    }

    /// Every item whose name matches `name`, soonest first. Empty for a
    /// blank name.
    static func batches(named name: String, in items: [Item]) -> [Item] {
        let key = ItemNameKey.key(for: name)
        guard !key.isEmpty else { return [] }
        return items.filter { ItemNameKey.key(for: $0.name) == key }.sorted(by: expiryAscending)
    }

    /// The other batches of `item`'s product, soonest first.
    static func siblings(of item: Item, in items: [Item]) -> [Item] {
        batches(named: item.name, in: items).filter { $0.id != item.id }
    }

    // MARK: Sorting

    private static func expiryAscending(_ lhs: Item, _ rhs: Item) -> Bool {
        let (l, r) = (lhs.effectiveExpiryDate, rhs.effectiveExpiryDate)
        if l != r { return l < r }
        // Stable tie-break so equal dates don't swap places between refreshes.
        return lhs.createdAt < rhs.createdAt
    }

    private static func precedes(_ lhs: ItemsListEntry, _ rhs: ItemsListEntry, sort: Sort) -> Bool {
        switch sort {
        case .expirySoonest:
            let (l, r) = (soonestDate(lhs), soonestDate(rhs))
            if l != r { return l < r }
        case .expiryLatest:
            let (l, r) = (latestDate(lhs), latestDate(rhs))
            if l != r { return l > r }
        case .nameAscending:
            let order = name(lhs).localizedStandardCompare(name(rhs))
            if order != .orderedSame { return order == .orderedAscending }
            let (l, r) = (soonestDate(lhs), soonestDate(rhs))
            if l != r { return l < r }
        }
        return name(lhs).localizedStandardCompare(name(rhs)) == .orderedAscending
    }

    private static func soonestDate(_ entry: ItemsListEntry) -> Date {
        switch entry {
        case .single(let item): return item.effectiveExpiryDate
        case .group(let group): return group.soonest.effectiveExpiryDate
        }
    }

    private static func latestDate(_ entry: ItemsListEntry) -> Date {
        switch entry {
        case .single(let item): return item.effectiveExpiryDate
        case .group(let group): return group.batches.last?.effectiveExpiryDate ?? group.soonest.effectiveExpiryDate
        }
    }

    private static func name(_ entry: ItemsListEntry) -> String {
        switch entry {
        case .single(let item): return item.name
        case .group(let group): return group.displayName
        }
    }
}
