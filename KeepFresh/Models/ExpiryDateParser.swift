import Foundation
import os

/// The expiry date read from a package label.
struct ExpiryDateReading: Equatable {
    /// Start of the printed day (in the calendar's time zone).
    var date: Date
    /// Another date the label could mean, when it doesn't settle which:
    /// the same digits read another way ("03/01/2027" as 1 March instead of
    /// 3 January). The form offers both and the user picks.
    var alternative: Date?
    /// True when the printed date is before today. A new item can't be
    /// backdated, so the form explains this instead of filling it in.
    var isPast: Bool
    /// Why there's an `alternative`; meaningless without one.
    var ambiguity: Ambiguity = .order

    enum Ambiguity: Equatable {
        /// The digits read as more than one date (day/month order, or year
        /// first as in "27.06.30").
        case order
        /// The label shows two dates and no word says which is the expiry.
        case twoDates
    }
}

/// Finds the expiry date in text recognised on a package label.
///
/// Pure and deterministic, like `ExpiryStatusCalculator`: the date drives
/// reminders, so it always comes from these tested rules and never from a
/// language model. The calendar, locale and "today" are injected.
///
/// Rules, in order:
/// - A date right after an expiry keyword (EXP, BEST BEFORE, USE BY, BB…,
///   on the same line or alone on the line before) wins. USE BY / BEST
///   BEFORE beat SELL BY / DISPLAY UNTIL, which is only the shop's date.
/// - Dates after PROD / PRD / MFG / PACKED / LOT are never the expiry date.
/// - A date run into a longer code of digits and dashes
///   ("01-020-2021-9-02-16303") is part of a lot code, not a date.
/// - With no keyword: one date is used; past ones are dropped while a
///   future one exists (they're usually the packing date). Two clear dates
///   are both offered, the lower one on the pack selected (on one line, the
///   first). More, or two that each read two ways, give nothing: an empty
///   field beats a guessed expiry date.
/// - Loose forms ("05 07 2027", "2027.06", "2027.0630") need a
///   keyword or must stand alone on their line, where they can't be part
///   of a longer code.
/// - Believable = from a year ago to ten years ahead.
/// - "12/03/2027" is read in the region's order (day first in the UK, month
///   first in the US, year first in Japan) unless only one order makes a
///   real date. A two-digit year can also be first ("27.06.30" is 30 June
///   2027 in Japan). When two orders give believable dates the other one is
///   returned as `alternative`.
/// - A month and year only ("03/2027", "MAR 2027") means the last day of
///   that month.
enum ExpiryDateParser {

    static func parse(
        lines: [String],
        referenceDate: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> ExpiryDateReading? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let info = localeInfo(for: locale)
        let context = Context(
            calendar: gregorian,
            today: gregorian.startOfDay(for: referenceDate),
            order: info.order,
            months: info.months
        )

        var candidates: [Candidate] = []
        var carried: Keyword?
        for (lineIndex, rawLine) in lines.enumerated() {
            let line = closeSpacedSlashes(in: fixDigitSlips(in: fixSlashSlips(in: rawLine))).uppercased()
            let keywords = findKeywords(in: line)
            let dates = findDates(in: line, context: context)
            for found in dates {
                // The keyword nearest before the date decides what it is.
                let keyword = keywords.last { $0.end <= found.start }?.kind ?? carried
                if keyword == .production { continue }
                if found.needsKeyword && keyword == nil { continue }
                // Believable if any reading is: "28/03/25" is too old read
                // day first but fine read year first.
                let dates = found.readings.filter(context.isBelievable)
                guard !dates.isEmpty else { continue }
                candidates.append(Candidate(dates: dates, keyword: keyword, order: lineIndex))
            }
            // A keyword with no date after it on its line ("BEST BEFORE",
            // then the date underneath) applies to the next line only.
            if let last = keywords.last, !dates.contains(where: { $0.start >= last.end }) {
                carried = last.kind
            } else {
                carried = nil
            }
        }

        if let chosen = candidates.first(where: { $0.keyword == .expiry })
            ?? candidates.first(where: { $0.keyword == .sellBy }) {
            return reading(chosen.dates, ambiguity: .order, context: context)
        }
        return unlabelledReading(candidates, context: context)
    }

    /// The date when no keyword says which one is the expiry date.
    /// Candidates come in label order: top line first, left to right.
    private static func unlabelledReading(_ candidates: [Candidate], context: Context) -> ExpiryDateReading? {
        var unique: [Candidate] = []
        for candidate in candidates where !unique.contains(where: { $0.dates == candidate.dates }) {
            unique.append(candidate)
        }
        let ahead = unique.filter { $0.dates.contains { $0 >= context.today } }
        let dates = ahead.isEmpty ? unique : ahead

        switch dates.count {
        case 1:
            return reading(dates[0].dates, ambiguity: .order, context: context)
        case 2 where dates.allSatisfy({ $0.dates.count == 1 }):
            // Stacked, the lower date is usually the expiry ("Offer ends …"
            // or a packing date sits above it). Side by side, the first.
            let (upper, lower) = (dates[0], dates[1])
            let ordered = lower.order > upper.order ? [lower.date, upper.date] : [upper.date, lower.date]
            return reading(ordered, ambiguity: .twoDates, context: context)
        default:
            return nil
        }
    }

    private static func reading(_ dates: [Date], ambiguity: ExpiryDateReading.Ambiguity, context: Context) -> ExpiryDateReading {
        var dates = dates
        // "21.08.18" read day first is a date already gone; year first it's
        // ahead. Someone adding an item is adding one that hasn't expired.
        if ambiguity == .order, dates[0] < context.today,
           let ahead = dates.firstIndex(where: { $0 >= context.today }) {
            dates.swapAt(0, ahead)
        }
        let date = dates[0]
        return ExpiryDateReading(
            date: date,
            alternative: dates.dropFirst().first,
            isPast: date < context.today,
            ambiguity: ambiguity
        )
    }

    // MARK: - Keywords

    enum Keyword: Equatable {
        case expiry, sellBy, production
    }

    private struct KeywordMatch {
        let kind: Keyword
        let end: Int
    }

    /// Longest spellings first so "BBE" isn't read as "BB" + "E".
    private static let keywordPatterns: [(Keyword, String)] = [
        (.expiry, #"BEST\s*BEFORE(\s*END)?"#),
        (.expiry, #"BEST\s*BY"#),
        (.expiry, #"USE\s*(BY|BEFORE)"#),
        (.expiry, #"ENJOY\s*BY"#),
        (.expiry, #"EXPIR(Y|ES|ATION)(\s*DATE)?"#),
        (.expiry, #"EX[PD]"#),
        (.expiry, #"BBE"#),
        (.expiry, #"B\.?B\.?"#),
        (.sellBy, #"SELL\s*BY"#),
        (.sellBy, #"DISPLAY\s*UNTIL"#),
        (.production, #"PROD(UCED|UCTION)?|PRD"#),
        (.production, #"MANUFACTURED|MANUFACTURE|MFG|MFD"#),
        (.production, #"PACK(ED|AGED)(\s*ON)?|PKD"#),
        (.production, #"LOT"#),
    ]

    private static let keywordRegexes: [(Keyword, NSRegularExpression)] = keywordPatterns.map { kind, pattern in
        (kind, try! NSRegularExpression(pattern: "(?<![A-Z])(?:" + pattern + ")(?![A-Z])"))
    }

    private static func findKeywords(in line: String) -> [KeywordMatch] {
        let range = NSRange(line.startIndex..., in: line)
        var claimed = IndexSet()
        var found: [(start: Int, match: KeywordMatch)] = []
        for (kind, regex) in keywordRegexes {
            for result in regex.matches(in: line, range: range) {
                let span = result.range.location..<NSMaxRange(result.range)
                guard !claimed.intersects(integersIn: span) else { continue }
                claimed.insert(integersIn: span)
                found.append((result.range.location, KeywordMatch(kind: kind, end: span.upperBound)))
            }
        }
        return found.sorted { $0.start < $1.start }.map(\.match)
    }

    // MARK: - Dates

    private struct Context {
        let calendar: Calendar
        let today: Date
        let order: DateOrder
        /// Upper-cased month name or abbreviation → month number.
        let months: [String: Int]

        func isBelievable(_ date: Date) -> Bool {
            guard let earliest = calendar.date(byAdding: .year, value: -1, to: today),
                  let latest = calendar.date(byAdding: .year, value: 10, to: today)
            else { return false }
            return date >= earliest && date <= latest
        }

        func day(_ year: Int, _ month: Int, _ day: Int) -> Date? {
            guard (1...12).contains(month), (1...31).contains(day) else { return nil }
            let components = DateComponents(year: year, month: month, day: day)
            guard let date = calendar.date(from: components),
                  calendar.component(.day, from: date) == day,
                  calendar.component(.month, from: date) == month
            else { return nil } // 31/02 and friends
            return date
        }

        func lastDay(_ year: Int, _ month: Int) -> Date? {
            guard (1...12).contains(month),
                  let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
                  let range = calendar.range(of: .day, in: .month, for: first)
            else { return nil }
            return day(year, month, range.upperBound - 1)
        }
    }

    private struct FoundDate {
        /// Every real date the text can mean, the region's reading first.
        let readings: [Date]
        let start: Int
        /// Short forms ("03/27") only count right after a keyword.
        let needsKeyword: Bool
    }

    /// What a date form needs before it counts as the expiry date.
    private enum Need {
        /// Nothing: "12/03/2027" is plainly a date.
        case nothing
        /// An expiry keyword: "120327" on its own is as likely a code.
        case keyword
        /// A keyword, or the date alone on its line: "05 07 2027" in the
        /// middle of a line could be part of a code, but a line holding
        /// only that is the printed date.
        case keywordUnlessAlone
    }

    private struct Candidate {
        /// The believable readings, the region's first; never empty.
        let dates: [Date]
        let keyword: Keyword?
        let order: Int

        var date: Date { dates[0] }
    }

    private static let monthNames = #"\p{Lu}{3,9}"#
    // (?<!\d) / (?!\d) rather than \b: "EXP12/03/2027" has no word break.
    // Not next to "-5" or "5-" either: then it's inside a longer code.
    private static let notInCodeBefore = #"(?<!\d)(?<!\d[-/.,])"#
    private static let notInCodeAfter = #"(?!\d)(?![-/.]\d)"#
    /// Year first. Labels space the parts loosely ("2021. 11.03",
    /// "2022.04. 07까지", "2021,12.27", "2023.12,06", "BBE 2022 02 07"). A one-digit day
    /// followed by a lone digit is a day split in two ("2021.02.2 1까지"),
    /// not the 2nd.
    private static let isoRegex = try! NSRegularExpression(
        pattern: notInCodeBefore + #"(\d{4})([-/.,]\s?|\s)(\d{1,2})([-/.,]\s?|\s)(\d{2}|\d(?!\s\d(?!\d)))"# + notInCodeAfter)
    /// Year first with the day run into the month ("2021.0221").
    private static let isoCompactRegex = try! NSRegularExpression(
        pattern: notInCodeBefore + #"(\d{4})\.(\d{2})(\d{2})"# + notInCodeAfter)
    /// Year and month only ("2021.12", "2027-06"). Not "2021.12.": a
    /// separator after it means the day is missing, not that there's none.
    private static let yearMonthRegex = try! NSRegularExpression(
        pattern: notInCodeBefore + #"(\d{4})[-/.](\d{2})(?![\d\-/.,])"#)
    private static let numericRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.,])(?<!\d[-/])(\d{1,2})([-/. ])(\d{1,2})\2(\d{4}|\d{2})"# + notInCodeAfter)
    /// Day and month, then a four-digit year after a different separator
    /// ("01/12 2021", "05. 08. 2022").
    private static let mixedNumericRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.,])(?<!\d[-/])(\d{1,2})[-/.]\s?(\d{1,2})(?:[-/.]\s?|\s)(\d{4})"# + notInCodeAfter)
    private static let compactRegex = try! NSRegularExpression(
        pattern: #"(?<!\d)(\d{2})(\d{2})(\d{2}|\d{4})(?!\d)"#)
    private static let dayMonthNameRegex = try! NSRegularExpression(
        pattern: #"(?<!\d)(\d{1,2})\s?[-/.]?\s?("# + monthNames + #")\.?\s?[-/.,]?\s?(\d{4}|\d{2})(?!\d)"#)
    /// "MAY 24, 2027", "APR/29/27", "MAY 24 27".
    private static let monthNameDayRegex = try! NSRegularExpression(
        pattern: #"(?<!\p{Lu})("# + monthNames + #")\.?[\s/-]?(\d{1,2})(?:ST|ND|RD|TH)?(?:,?\s|[/-])(\d{4}|\d{2})(?!\d)"#)
    private static let monthNameYearRegex = try! NSRegularExpression(
        pattern: #"(?<![\p{Lu}\d])("# + monthNames + #")\.?\s?[-/.]?\s?(\d{4})(?!\d)"#)
    private static let monthYearRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.,/])(\d{1,2})([-/.])(\d{4}|\d{2})(?![\d/.])"#)

    /// What may sit beside a date that is alone on its line ("- 02 2022").
    private static let besideAloneDate = CharacterSet.whitespaces.union(.punctuationCharacters)

    private static func findDates(in line: String, context: Context) -> [FoundDate] {
        let ns = line as NSString
        let range = NSRange(location: 0, length: ns.length)
        var claimed = IndexSet()
        var found: [FoundDate] = []

        func each(_ regex: NSRegularExpression, _ body: ([String]) -> ([Date], Need)?) {
            for result in regex.matches(in: line, range: range) {
                let span = result.range.location..<NSMaxRange(result.range)
                guard !claimed.intersects(integersIn: span) else { continue }
                let groups = (1..<result.numberOfRanges).map { index -> String in
                    let r = result.range(at: index)
                    return r.location == NSNotFound ? "" : ns.substring(with: r)
                }
                guard let (readings, need) = body(groups), !readings.isEmpty else { continue }
                claimed.insert(integersIn: span)
                let needsKeyword: Bool
                switch need {
                case .nothing: needsKeyword = false
                case .keyword: needsKeyword = true
                case .keywordUnlessAlone:
                    let rest = ns.substring(to: span.lowerBound) + ns.substring(from: span.upperBound)
                    needsKeyword = !rest.unicodeScalars.allSatisfy(besideAloneDate.contains)
                }
                found.append(FoundDate(readings: readings, start: span.lowerBound, needsKeyword: needsKeyword))
            }
        }

        each(isoRegex) { g in
            guard let year = Int(g[0]), let month = Int(g[2]), let day = Int(g[4]),
                  let date = context.day(year, month, day) else { return nil }
            // "2027 06 30" stands on its own; "2027 6 3" could be a code.
            let spaced = g[1] == " " || g[3] == " "
            return ([date], spaced && (g[2].count < 2 || g[4].count < 2) ? .keyword : .nothing)
        }
        each(isoCompactRegex) { g in
            guard let year = Int(g[0]), let month = Int(g[1]), let day = Int(g[2]),
                  let date = context.day(year, month, day) else { return nil }
            return ([date], .keywordUnlessAlone)
        }
        each(mixedNumericRegex) { g in
            (readings(g[0], g[1], g[2], context: context), .nothing)
        }
        each(dayMonthNameRegex) { g in
            guard let month = context.months[g[1]], let day = Int(g[0]),
                  let date = context.day(fullYear(g[2]), month, day) else { return nil }
            return ([date], .nothing)
        }
        each(monthNameDayRegex) { g in
            guard let month = context.months[g[0]], let day = Int(g[1]),
                  let date = context.day(fullYear(g[2]), month, day) else { return nil }
            // "MAY 24 27" with no keyword could be anything.
            return ([date], g[2].count == 2 ? .keyword : .nothing)
        }
        each(numericRegex) { g in
            // A space-separated date needs a keyword: "6 12 24" is as likely
            // a lot code as a date. "05 07 2027" alone on a line is a date.
            let need: Need = g[1] != " " ? .nothing
                : g[0].count == 2 && g[2].count == 2 ? .keywordUnlessAlone : .keyword
            return (readings(g[0], g[2], g[3], context: context), need)
        }
        each(compactRegex) { g in
            // "120327" or "12032027": only right after a keyword.
            (readings(g[0], g[1], g[2], context: context), .keyword)
        }
        each(monthNameYearRegex) { g in
            guard let month = context.months[g[0]], let year = Int(g[1]),
                  let date = context.lastDay(year, month) else { return nil }
            return ([date], .nothing)
        }
        each(yearMonthRegex) { g in
            guard let year = Int(g[0]), let month = Int(g[1]),
                  let date = context.lastDay(year, month) else { return nil }
            // "2021.12" could be a decimal mid-line; alone, it's a date.
            return ([date], .keywordUnlessAlone)
        }
        each(monthYearRegex) { g in
            guard let month = Int(g[0]), let date = context.lastDay(fullYear(g[2]), month) else { return nil }
            // "03/2027" stands on its own; "03/27" could be anything.
            return ([date], g[2].count == 2 ? .keyword : .nothing)
        }
        return found.sorted { $0.start < $1.start }
    }

    /// Every real date three printed numbers can mean, the region's order
    /// first: day/month/year, month/day/year and, when the first and last
    /// are two digits, year/month/day ("27.06.30").
    private static func readings(_ first: String, _ second: String, _ last: String, context: Context) -> [Date] {
        guard let a = Int(first), let b = Int(second), let c = Int(last) else { return [] }
        let year = fullYear(last)
        var dates: [Date] = []
        for order in context.order.preference {
            let date: Date?
            switch order {
            case .dayMonthYear: date = context.day(year, b, a)
            case .monthDayYear: date = context.day(year, a, b)
            case .yearMonthDay:
                date = first.count == 2 && last.count == 2 ? context.day(2000 + a, b, c) : nil
            }
            if let date, !dates.contains(date) { dates.append(date) }
        }
        return dates
    }

    private static func fullYear(_ text: String) -> Int {
        let value = Int(text) ?? 0
        return text.count == 2 ? 2000 + value : value
    }

    // MARK: - Locale

    /// The order a region writes numeric dates in.
    enum DateOrder: Equatable, Sendable {
        case dayMonthYear, monthDayYear, yearMonthDay

        /// Readings to try, most likely first: the region's own, then the
        /// other order with the same day/month sense, year first last.
        var preference: [DateOrder] {
            switch self {
            case .dayMonthYear: [.dayMonthYear, .monthDayYear, .yearMonthDay]
            case .monthDayYear: [.monthDayYear, .dayMonthYear, .yearMonthDay]
            case .yearMonthDay: [.yearMonthDay, .monthDayYear, .dayMonthYear]
            }
        }
    }

    /// How the locale writes a short numeric date: 31/12/27 in the UK,
    /// 12/31/27 in the US, 27/12/31 in Japan.
    static func dateOrder(_ locale: Locale) -> DateOrder {
        let format = DateFormatter.dateFormat(fromTemplate: "yyMMdd", options: 0, locale: locale) ?? "dd/MM/yy"
        guard let year = format.firstIndex(of: "y"),
              let month = format.firstIndex(of: "M"),
              let day = format.firstIndex(of: "d")
        else { return .dayMonthYear }
        if year < month && year < day { return .yearMonthDay }
        return month < day ? .monthDayYear : .dayMonthYear
    }

    private struct LocaleInfo: Sendable {
        let order: DateOrder
        let months: [String: Int]
    }

    /// Worked out once per locale: the live scanner parses several times a
    /// second, and building date formatters each time is wasted work.
    private static let localeCache = OSAllocatedUnfairLock<[String: LocaleInfo]>(initialState: [:])

    private static func localeInfo(for locale: Locale) -> LocaleInfo {
        if let cached = localeCache.withLock({ $0[locale.identifier] }) { return cached }
        let info = LocaleInfo(order: dateOrder(locale), months: monthTable(for: locale))
        localeCache.withLock { $0[locale.identifier] = info }
        return info
    }

    /// English month names (most labels) plus the locale's own.
    private static func monthTable(for locale: Locale) -> [String: Int] {
        var table: [String: Int] = [:]
        for source in [Locale(identifier: "en_US_POSIX"), locale] {
            let formatter = DateFormatter()
            formatter.locale = source
            let lists = [formatter.monthSymbols, formatter.shortMonthSymbols, formatter.shortStandaloneMonthSymbols]
            for list in lists.compactMap({ $0 }) {
                for (index, name) in list.enumerated() {
                    let key = name.uppercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    if table[key] == nil { table[key] = index + 1 }
                }
            }
        }
        table["SEPT"] = 9
        return table
    }

    // MARK: - OCR slips

    private static let slashSlip = try! NSRegularExpression(
        pattern: #"(?<!\d)(\d{1,4})[/|](\d{1,2})[/|](\d{1,4})(?!\d)"#)

    /// Text recognition sometimes reads one slash of a date as "|"
    /// ("03/02|2027"). Where the other separator is a slash, the "|" is
    /// one too; run before `fixDigitSlips`, which would make it a 1.
    static func fixSlashSlips(in text: String) -> String {
        var result = text
        let matches = slashSlip.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let date = result[range]
            guard date.contains("/"), date.contains("|") else { continue }
            result.replaceSubrange(range, with: date.replacingOccurrences(of: "|", with: "/"))
        }
        return result
    }

    private static let spacedSlash = try! NSRegularExpression(pattern: #"(?<=\d) +/ +(?=\d)"#)

    /// Some labels space the slashes out ("18 / 04 / 21"). Closed up only
    /// with a digit and a space on both sides, so "150g / 100g" stays.
    static func closeSpacedSlashes(in text: String) -> String {
        spacedSlash.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "/")
    }

    private static let slipZero = try! NSRegularExpression(pattern: #"(?<=\d)[Oo]|[Oo](?=\d)"#)
    private static let slipOne = try! NSRegularExpression(pattern: #"(?<=\d)[lI|]|[lI|](?=\d)"#)

    /// Text recognition often reads 0 as O and 1 as l or I next to other
    /// digits ("O3/l2/2027"). Fixed only beside a digit, so words stay as
    /// they are.
    static func fixDigitSlips(in text: String) -> String {
        var result = text
        for _ in 0..<2 { // "OO1" needs a second pass
            for (regex, digit) in [(slipZero, "0"), (slipOne, "1")] {
                result = regex.stringByReplacingMatches(
                    in: result, range: NSRange(result.startIndex..., in: result), withTemplate: digit)
            }
        }
        return result
    }
}
