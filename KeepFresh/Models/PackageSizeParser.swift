import Foundation

/// A pack size read from a label, in the units the Item Editor offers.
struct PackageSize: Equatable {
    var quantity: Double
    var unit: Item.Unit
}

/// Finds the pack size in text recognised on a label: "500 g", "1,5 L",
/// "75cl", "6 x 330 ml" (six pieces), "12 eggs", "10 pack".
///
/// Pure and deterministic. Lines are tried in the order given, so callers
/// pass the most prominent text first; a line marked NET / NETTO wins
/// over the rest. Nutrition and serving lines ("per 100 g", "Fat 3.5 g",
/// "%", "kcal", "pour 15 g") are never a pack size, nor is an amount under
/// a gram or millilitre, or one run into a code ("J5G 136").
enum PackageSizeParser {

    /// Largest amount the form accepts (the quantity stepper's top).
    static let maximumQuantity: Double = 999

    static func parse(lines: [String]) -> PackageSize? {
        let candidates = lines.filter { !isNutritionLine($0) }
        let netLines = candidates.filter { netRegex.firstMatch(in: $0, range: fullRange($0)) != nil }
        for line in netLines + candidates {
            if let size = parse(line: line) { return size }
        }
        return nil
    }

    /// The size on one line, or nil. A multipack beats a plain amount on
    /// the same line ("6 x 330 ml" is six cans, not 330 mL).
    static func parse(line: String) -> PackageSize? {
        if let match = multipackRegex.firstMatch(in: line, range: fullRange(line)),
           let count = Double(substring(line, match.range(at: 1))),
           count >= 1, count <= maximumQuantity {
            return PackageSize(quantity: count, unit: .piece)
        }
        if let match = amountRegex.matches(in: line, range: fullRange(line)).first(where: { !isInCode($0, line) }),
           let amount = number(substring(line, match.range(at: 1))), amount > 0 {
            return normalized(amount, unit: substring(line, match.range(at: 2)).lowercased())
        }
        if let match = countRegex.firstMatch(in: line, range: fullRange(line)),
           let count = Double(substring(line, match.range(at: 1))),
           count >= 1, count <= maximumQuantity {
            let word = substring(line, match.range(at: 2)).lowercased()
            return PackageSize(quantity: count, unit: word == "pack" || word == "pk" ? .pack : .piece)
        }
        return nil
    }

    // MARK: - Patterns

    private static let numberPattern = #"(\d+(?:[.,]\d+)?)"#
    private static let massOrVolume = #"(kg|g|ml|cl|l|ℓ|ltr|lt|litres?|liters?)"#

    private static let multipackRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.,])(\d{1,3})\s*[x×]\s*"# + numberPattern + #"\s*"# + massOrVolume + #"(?![a-z])"#,
        options: .caseInsensitive)
    /// An "e" after grams is the ℮ (estimated) mark read as a letter: "500ge".
    private static let amountRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.,])"# + numberPattern + #"\s*"# + massOrVolume + #"(?:(?<=g)e)?(?![a-z])"#,
        options: .caseInsensitive)
    private static let countRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.,])(\d{1,3})[\s-]*(pcs|pc|pieces|eggs|count|ct|tablets|capsules|sachets|bags|rolls|pack|pk)(?![a-z])"#,
        options: .caseInsensitive)
    private static let netRegex = try! NSRegularExpression(
        pattern: #"(?<![a-z])(net|netto|nett|poids net|net wt|contents)(?![a-z])"#, options: .caseInsensitive)
    private static let nutritionRegex = try! NSRegularExpression(
        pattern: #"per\s*100|per\s*serving|serving|portion|%|kcal|kj|energy|of which|(?<![a-z])(fat|saturates|sugars?|salt|protein|carbohydrates?|fibre|fiber|sodium)(?![a-z])|(?<![a-z])(per|pour|par|pro|je|por)\s*\d"#,
        options: .caseInsensitive)

    /// Words that can run into the amount: "NET WT500g", "Netto500g".
    private static let wordsBeforeAmount: Set<String> = ["wt", "net", "nett", "netto", "contents", "inhalt"]

    /// True when a letter is run into the amount ("J5G 136 13:29" is a lot
    /// code, not 5 g), unless it's the end of a size word.
    private static func isInCode(_ match: NSTextCheckingResult, _ line: String) -> Bool {
        guard let start = Range(match.range, in: line)?.lowerBound else { return false }
        let letters = line[..<start].reversed().prefix { $0.isLetter }
        guard !letters.isEmpty else { return false }
        return !wordsBeforeAmount.contains(String(letters.reversed()).lowercased())
    }

    private static func isNutritionLine(_ line: String) -> Bool {
        nutritionRegex.firstMatch(in: line, range: fullRange(line)) != nil
    }

    // MARK: - Values

    /// "1,5" is 1.5, but "1,000" is a thousand.
    private static func number(_ text: String) -> Double? {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
        if parts.count == 2, parts[1].count == 3 {
            return Double(parts.joined())
        }
        return Double(text.replacingOccurrences(of: ",", with: "."))
    }

    /// Picks the form's unit; 1500 g becomes 1.5 kg and 75 cl becomes 750 mL.
    private static func normalized(_ amount: Double, unit: String) -> PackageSize? {
        var size: PackageSize
        switch unit {
        case "kg": size = PackageSize(quantity: amount, unit: .kilogram)
        case "g": size = PackageSize(quantity: amount, unit: .gram)
        case "ml": size = PackageSize(quantity: amount, unit: .milliliter)
        case "cl": size = PackageSize(quantity: amount * 10, unit: .milliliter)
        default: size = PackageSize(quantity: amount, unit: .liter)
        }
        if size.unit == .gram, size.quantity >= 1000 {
            size = PackageSize(quantity: size.quantity / 1000, unit: .kilogram)
        } else if size.unit == .milliliter, size.quantity >= 1000 {
            size = PackageSize(quantity: size.quantity / 1000, unit: .liter)
        }
        // "0.10 g" is an ingredient or a serving, not a pack.
        if size.unit == .gram || size.unit == .milliliter, size.quantity < 1 { return nil }
        guard size.quantity <= maximumQuantity else { return nil }
        return size
    }

    private static func fullRange(_ text: String) -> NSRange {
        NSRange(text.startIndex..., in: text)
    }

    private static func substring(_ text: String, _ range: NSRange) -> String {
        Range(range, in: text).map { String(text[$0]) } ?? ""
    }
}
