import Foundation

/// The expiry date read from a package label.
struct ExpiryDateReading: Equatable {
    /// Start of the printed day (in the calendar's time zone).
    var date: Date
    /// The same digits read the other way round ("03/01/2027" as 1 March
    /// instead of 3 January), when the label doesn't settle the day/month
    /// order. The form offers both and the user picks.
    var alternative: Date?
    /// True when the printed date is before today. A new item can't be
    /// backdated, so the form explains this instead of filling it in.
    var isPast: Bool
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
/// - Dates after PROD / MFG / PACKED / LOT are never the expiry date.
/// - Otherwise the latest believable date found anywhere.
/// - Believable = from a year ago to ten years ahead.
/// - "12/03/2027" is read in the locale's order (day first in the UK, month
///   first in the US) unless one number is over 12. When both orders are
///   possible the other one is returned as `alternative`.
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
        let context = Context(
            calendar: gregorian,
            today: gregorian.startOfDay(for: referenceDate),
            monthFirst: isMonthFirst(locale),
            months: monthTable(for: locale)
        )

        var candidates: [Candidate] = []
        var carried: Keyword?
        for (lineIndex, rawLine) in lines.enumerated() {
            let line = fixDigitSlips(in: fixSlashSlips(in: rawLine)).uppercased()
            let keywords = findKeywords(in: line)
            let dates = findDates(in: line, context: context)
            for found in dates {
                // The keyword nearest before the date decides what it is.
                let keyword = keywords.last { $0.end <= found.start }?.kind ?? carried
                if keyword == .production { continue }
                if found.needsKeyword && keyword == nil { continue }
                candidates.append(Candidate(reading: found, keyword: keyword, order: lineIndex))
            }
            // A keyword with no date after it on its line ("BEST BEFORE",
            // then the date underneath) applies to the next line only.
            if let last = keywords.last, !dates.contains(where: { $0.start >= last.end }) {
                carried = last.kind
            } else {
                carried = nil
            }
        }

        let believable = candidates.filter { context.isBelievable($0.reading.primary) }
        let chosen = believable.first { $0.keyword == .expiry }
            ?? believable.first { $0.keyword == .sellBy }
            ?? believable.max { $0.reading.primary < $1.reading.primary }
        guard let chosen else { return nil }

        let date = chosen.reading.primary
        let alternative = chosen.reading.alternative.flatMap { context.isBelievable($0) ? $0 : nil }
        return ExpiryDateReading(date: date, alternative: alternative, isPast: date < context.today)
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
        (.expiry, #"EXP"#),
        (.expiry, #"BBE"#),
        (.expiry, #"B\.?B\.?"#),
        (.sellBy, #"SELL\s*BY"#),
        (.sellBy, #"DISPLAY\s*UNTIL"#),
        (.production, #"PROD(UCED|UCTION)?"#),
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
        let monthFirst: Bool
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
        let primary: Date
        let alternative: Date?
        let start: Int
        /// Short forms ("03/27") only count right after a keyword.
        let needsKeyword: Bool
    }

    private struct Candidate {
        let reading: FoundDate
        let keyword: Keyword?
        let order: Int
    }

    private static let monthNames = #"\p{Lu}{3,9}"#
    // (?<!\d) / (?!\d) rather than \b: "EXP12/03/2027" has no word break.
    private static let isoRegex = try! NSRegularExpression(
        pattern: #"(?<!\d)(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?!\d)"#)
    private static let numericRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.,])(\d{1,2})([-/. ])(\d{1,2})\2(\d{4}|\d{2})(?![\d])"#)
    private static let compactRegex = try! NSRegularExpression(
        pattern: #"(?<!\d)(\d{2})(\d{2})(\d{2}|\d{4})(?!\d)"#)
    private static let dayMonthNameRegex = try! NSRegularExpression(
        pattern: #"(?<!\d)(\d{1,2})\s?[-/.]?\s?("# + monthNames + #")\.?\s?[-/.,]?\s?(\d{4}|\d{2})(?!\d)"#)
    private static let monthNameDayRegex = try! NSRegularExpression(
        pattern: #"(?<!\p{Lu})("# + monthNames + #")\.?\s?(\d{1,2})(?:ST|ND|RD|TH)?,?\s(\d{4})(?!\d)"#)
    private static let monthNameYearRegex = try! NSRegularExpression(
        pattern: #"(?<![\p{Lu}\d])("# + monthNames + #")\.?\s?[-/.]?\s?(\d{4})(?!\d)"#)
    private static let monthYearRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.,/])(\d{1,2})[-/.](\d{4}|\d{2})(?![\d/.])"#)

    private static func findDates(in line: String, context: Context) -> [FoundDate] {
        let ns = line as NSString
        let range = NSRange(location: 0, length: ns.length)
        var claimed = IndexSet()
        var found: [FoundDate] = []

        func each(_ regex: NSRegularExpression, _ body: ([String]) -> (Date, Date?, Bool)?) {
            for result in regex.matches(in: line, range: range) {
                let span = result.range.location..<NSMaxRange(result.range)
                guard !claimed.intersects(integersIn: span) else { continue }
                let groups = (1..<result.numberOfRanges).map { index -> String in
                    let r = result.range(at: index)
                    return r.location == NSNotFound ? "" : ns.substring(with: r)
                }
                guard let (primary, alternative, needsKeyword) = body(groups) else { continue }
                claimed.insert(integersIn: span)
                found.append(FoundDate(primary: primary, alternative: alternative, start: span.lowerBound, needsKeyword: needsKeyword))
            }
        }

        each(isoRegex) { g in
            guard let year = Int(g[0]), let month = Int(g[1]), let day = Int(g[2]),
                  let date = context.day(year, month, day) else { return nil }
            return (date, nil, false)
        }
        each(dayMonthNameRegex) { g in
            guard let month = context.months[g[1]], let day = Int(g[0]),
                  let date = context.day(fullYear(g[2]), month, day) else { return nil }
            return (date, nil, false)
        }
        each(monthNameDayRegex) { g in
            guard let month = context.months[g[0]], let day = Int(g[1]), let year = Int(g[2]),
                  let date = context.day(year, month, day) else { return nil }
            return (date, nil, false)
        }
        each(numericRegex) { g in
            guard let a = Int(g[0]), let b = Int(g[2]) else { return nil }
            // A space-separated date needs a keyword: "6 12 24" is as likely
            // a lot code as a date.
            return orderedDate(a, b, year: fullYear(g[3]), context: context).map { ($0.0, $0.1, g[1] == " ") }
        }
        each(compactRegex) { g in
            // "120327" or "12032027": only right after a keyword.
            guard let a = Int(g[0]), let b = Int(g[1]) else { return nil }
            return orderedDate(a, b, year: fullYear(g[2]), context: context).map { ($0.0, $0.1, true) }
        }
        each(monthNameYearRegex) { g in
            guard let month = context.months[g[0]], let year = Int(g[1]),
                  let date = context.lastDay(year, month) else { return nil }
            return (date, nil, false)
        }
        each(monthYearRegex) { g in
            guard let month = Int(g[0]), let date = context.lastDay(fullYear(g[1]), month) else { return nil }
            // "03/2027" stands on its own; "03/27" could be anything.
            return (date, nil, g[1].count == 2)
        }
        return found.sorted { $0.start < $1.start }
    }

    /// The date for two numbers that could be day/month or month/day, in the
    /// locale's order unless one of them can only be a day.
    private static func orderedDate(_ a: Int, _ b: Int, year: Int, context: Context) -> (Date, Date?)? {
        let dayFirst = context.day(year, b, a)
        let monthFirst = context.day(year, a, b)
        switch (dayFirst, monthFirst) {
        case let (d?, m?):
            if a == b { return (d, nil) }
            return context.monthFirst ? (m, d) : (d, m)
        case let (d?, nil): return (d, nil)
        case let (nil, m?): return (m, nil)
        case (nil, nil): return nil
        }
    }

    private static func fullYear(_ text: String) -> Int {
        let value = Int(text) ?? 0
        return text.count == 2 ? 2000 + value : value
    }

    // MARK: - Locale

    /// Whether the locale writes the month before the day (US: 12/31/2027).
    static func isMonthFirst(_ locale: Locale) -> Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "ddMMyyyy", options: 0, locale: locale) ?? "dd/MM/yyyy"
        guard let month = format.firstIndex(of: "M"), let day = format.firstIndex(of: "d") else { return false }
        return month < day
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
