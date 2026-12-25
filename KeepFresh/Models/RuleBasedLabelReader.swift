import Foundation

/// Reads name, category, size and expiry date from recognised label lines
/// with fixed rules. Works on every iPhone; the on-device language model,
/// where there is one, only improves the name and category on top of this
/// (see `LabelScanMerger`).
///
/// Pure: the catalog, "today", calendar and locale are injected.
struct RuleBasedLabelReader {

    let catalog: ProductCatalog
    var referenceDate: Date = Date()
    var calendar: Calendar = .current
    var locale: Locale = .current

    /// How many of the biggest lines are checked against the catalog.
    /// Smaller text is ingredients and allergens: "may contain milk"
    /// mustn't turn a biscuit into milk.
    static let catalogLineLimit = 5

    /// A catalog match counts as the product's name (`.catalog`) only on
    /// one of this many biggest lines; below that it's usually a flavour or
    /// ingredient ("COCOA" under "Lindt EXCELLENCE"), so a `.catalogWord`.
    static let catalogNameLineLimit = 3

    func read(_ lines: [RecognizedLine]) -> LabelScanResult {
        let texts = lines.map(\.text).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !texts.isEmpty else { return .empty }
        let byHeight = lines.sorted { $0.height > $1.height }.map(\.text)

        let expiry = ExpiryDateParser.parse(lines: texts, referenceDate: referenceDate, calendar: calendar, locale: locale)
        let size = PackageSizeParser.parse(lines: byHeight)
        let (name, source, category) = nameAndCategory(byHeight: byHeight)
        return LabelScanResult(name: name, nameSource: source, category: category, size: size, expiry: expiry)
    }

    // MARK: - Name

    private func nameAndCategory(byHeight lines: [String]) -> (String?, LabelScanResult.NameSource?, String?) {
        let candidates = lines.filter { !Self.isFinePrint($0) }
        for (rank, line) in candidates.prefix(Self.catalogLineLimit).enumerated() {
            if let found = catalog.detailedMatch(line) {
                let isWholeName = rank < Self.catalogNameLineLimit
                    && found.otherWords.allSatisfy(Self.marketingWords.contains)
                return (found.entry.name, isWholeName ? .catalog : .catalogWord,
                        CategoryIcon.presetMatching(found.entry.category))
            }
        }
        let name = candidates.lazy.compactMap { self.cleanName($0) }.first
        let category = candidates.prefix(Self.catalogLineLimit).lazy.compactMap { Self.categoryWord(in: $0) }.first
        return (name, name == nil ? nil : .guess, category)
    }

    /// The line as a product name, or nil when it can't be one: a date, a
    /// size, mostly digits, too short or long, or only marketing words.
    private func cleanName(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let letters = trimmed.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        guard letters >= 3, trimmed.count <= 40, Double(letters) / Double(trimmed.count) >= 0.6 else { return nil }
        guard PackageSizeParser.parse(line: trimmed) == nil,
              ExpiryDateParser.parse(lines: [trimmed], referenceDate: referenceDate, calendar: calendar, locale: locale) == nil
        else { return nil }
        let words = ProductCatalog.normalizedWords(trimmed)
        guard !words.isEmpty, !words.allSatisfy(Self.marketingWords.contains) else { return nil }
        // Shouted labels ("SEMI SKIMMED MILK") read better in title case.
        let isAllCaps = trimmed == trimmed.uppercased(with: locale)
        return isAllCaps ? trimmed.capitalized(with: locale) : trimmed
    }

    /// A preset category named on the pack ("FROZEN", "Pet food").
    private static func categoryWord(in line: String) -> String? {
        if let preset = CategoryIcon.presetMatching(line) { return preset }
        return ProductCatalog.normalizedWords(line).lazy.compactMap { CategoryIcon.presetMatching($0) }.first
    }

    /// Ingredients, allergens, storage and date lines: never the name.
    private static func isFinePrint(_ line: String) -> Bool {
        let lower = line.lowercased()
        return finePrintMarkers.contains { lower.contains($0) }
    }

    private static let finePrintMarkers = [
        "ingredient", "contain", "allergen", "may contain", "store ", "storage", "keep refrigerated",
        "refrigerate", "once opened", "best before", "use by", "sell by", "display until", "exp ", "exp:", "exp.", "expiry",
        "nutrition", "per 100", "serving", "recycl", "www.", ".com", "made in", "produced", "packed",
        "lot ", "warning", "directions",
    ]

    private static let marketingWords: Set<String> = [
        "new", "improved", "organic", "fresh", "natural", "premium", "quality", "original", "classic",
        "best", "finest", "value", "family", "pack", "size", "big", "large", "small", "free", "range",
        "the", "and", "with", "since", "est", "brand", "taste", "of", "only", "great", "pure",
        "extra", "special", "selection", "limited", "edition", "offer", "save",
    ]
}
