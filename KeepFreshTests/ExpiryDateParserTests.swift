import XCTest
@testable import KeepFresh

/// `ExpiryDateParser` against the ways dates are printed on real packs.
/// "Today" is 24 Dec 2026 throughout; UK locale (day first) unless a test
/// says otherwise.
final class ExpiryDateParserTests: XCTestCase {

    private let utc = TimeZone(identifier: "UTC")!
    private lazy var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }()
    private let uk = Locale(identifier: "en_GB")
    private let us = Locale(identifier: "en_US")

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private lazy var today = day(2026, 12, 24)

    private func parse(_ lines: [String], locale: Locale? = nil) -> ExpiryDateReading? {
        ExpiryDateParser.parse(lines: lines, referenceDate: today, calendar: calendar, locale: locale ?? uk)
    }

    private func assertDate(
        _ lines: [String], _ expected: Date, alternative: Date? = nil, locale: Locale? = nil,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let reading = parse(lines, locale: locale)
        XCTAssertEqual(reading?.date, expected, "date", file: file, line: line)
        XCTAssertEqual(reading?.alternative, alternative, "alternative", file: file, line: line)
    }

    // MARK: - Formats

    func test_slashes_dayFirst() {
        assertDate(["BEST BEFORE 25/03/2027"], day(2027, 3, 25))
    }

    func test_dots_twoDigitYear() {
        assertDate(["EXP 25.03.27"], day(2027, 3, 25))
    }

    func test_dashes() {
        assertDate(["USE BY 25-03-2027"], day(2027, 3, 25))
    }

    func test_iso() {
        assertDate(["2027-03-05"], day(2027, 3, 5))
    }

    func test_dayMonthNameYear() {
        assertDate(["Best before 12 MAR 2027"], day(2027, 3, 12))
    }

    func test_fullMonthName() {
        assertDate(["Use by 3 September 2027"], day(2027, 9, 3))
    }

    func test_compactDayMonthName() {
        assertDate(["BBE 12MAR27"], day(2027, 3, 12))
    }

    func test_dayMonthNameWithDashes() {
        assertDate(["EXP 12-MAR-2027"], day(2027, 3, 12))
    }

    func test_monthNameDayYear() {
        assertDate(["BEST BY MAR 12 2027"], day(2027, 3, 12), locale: us)
    }

    func test_monthNameDayCommaYear() {
        assertDate(["Best By Mar 12, 2027"], day(2027, 3, 12), locale: us)
    }

    func test_monthYear_lastDayOfMonth() {
        assertDate(["BB 02/2027"], day(2027, 2, 28))
    }

    func test_monthNameYear_lastDayOfMonth() {
        assertDate(["Best before end: APR 2027"], day(2027, 4, 30))
    }

    func test_shortMonthYear_needsKeyword() {
        assertDate(["EXP 06/27"], day(2027, 6, 30))
        XCTAssertNil(parse(["06/27"]))
    }

    func test_compactDigits_needKeyword() {
        assertDate(["EXP 120327"], day(2027, 3, 12), alternative: day(2027, 12, 3))
        XCTAssertNil(parse(["120327"]))
    }

    func test_spaceSeparated_needsKeywordOrOwnLine() {
        assertDate(["EXP 12 03 2027"], day(2027, 3, 12), alternative: day(2027, 12, 3))
        XCTAssertNil(parse(["CODE 12 03 2027"]))
        XCTAssertNil(parse(["6 12 27"]))
    }

    func test_noSpaceAfterKeyword() {
        assertDate(["EXP12/03/2027"], day(2027, 3, 12), alternative: day(2027, 12, 3))
    }

    func test_localeMonthName() {
        assertDate(["MHD 12 MÄRZ 2027"], day(2027, 3, 12), locale: Locale(identifier: "de_DE"))
    }

    // MARK: - Day/month order

    func test_ambiguous_ukReadsDayFirst_withAlternative() {
        assertDate(["EXP 03/01/2027"], day(2027, 1, 3), alternative: day(2027, 3, 1))
    }

    func test_ambiguous_usReadsMonthFirst_withAlternative() {
        assertDate(["EXP 03/01/2027"], day(2027, 3, 1), alternative: day(2027, 1, 3), locale: us)
    }

    func test_dayOver12_settlesOrder_inUS() {
        assertDate(["EXP 25/03/2027"], day(2027, 3, 25), locale: us)
    }

    func test_secondOver12_settlesOrder_inUK() {
        assertDate(["EXP 03/25/2027"], day(2027, 3, 25))
    }

    func test_sameDayAndMonth_hasNoAlternative() {
        assertDate(["EXP 05/05/2027"], day(2027, 5, 5))
    }

    // MARK: - Year first

    func test_yearFirst_offeredInUK_dayFirstSelected() {
        assertDate(["EXP 27.06.30"], day(2030, 6, 27), alternative: day(2027, 6, 30))
    }

    func test_yearFirst_selectedInJapan() {
        let japan = Locale(identifier: "ja_JP")
        assertDate(["EXP 27.06.30"], day(2027, 6, 30), alternative: day(2030, 6, 27), locale: japan)
        assertDate(["EXP 27/06/30"], day(2027, 6, 30), alternative: day(2030, 6, 27), locale: japan)
    }

    func test_yearFirst_compactAfterKeyword() {
        assertDate(["EXP 270630"], day(2030, 6, 27), alternative: day(2027, 6, 30))
    }

    func test_yearFirst_offeredWhenDayOver12() {
        assertDate(["BEST BEFORE 28/03/27"], day(2027, 3, 28), alternative: day(2028, 3, 27))
    }

    func test_yearFirst_notOfferedWhenYearTooOld() {
        // Read year first it's 2012, which no new pack would print.
        assertDate(["EXP 12.03.27"], day(2027, 3, 12), alternative: day(2027, 12, 3))
    }

    func test_yearFirst_notTriedWithFourDigitYear() {
        assertDate(["EXP 27/06/2030"], day(2030, 6, 27))
    }

    func test_onlyYearFirstBelievable_isUsed() {
        // Day first it's 2025, over a year ago; year first it's March 2028.
        assertDate(["EXP 28.03.25"], day(2028, 3, 25))
    }

    func test_order_aheadReadingBeatsRecentPast() {
        // Day first it's August just gone; year first it's next August.
        let reading = parse(["27.08.26"])
        XCTAssertEqual(reading?.date, day(2027, 8, 26))
        XCTAssertEqual(reading?.alternative, day(2026, 8, 27))
        XCTAssertEqual(reading?.isPast, false)
    }

    func test_ambiguityIsOrder() {
        XCTAssertEqual(parse(["EXP 27.06.30"])?.ambiguity, .order)
    }

    func test_impossibleDate_ignored() {
        XCTAssertNil(parse(["EXP 31/02/2027"]))
    }

    // MARK: - Keywords

    func test_keywordOnLineAbove() {
        assertDate(["BEST BEFORE", "14/05/2027"], day(2027, 5, 14))
    }

    func test_productionDateIgnored() {
        assertDate(["MFG 01/06/2026 EXP 01/06/2028"], day(2028, 6, 1), alternative: day(2028, 1, 6))
    }

    func test_productionOnlyLine_givesNothing() {
        XCTAssertNil(parse(["PACKED ON 20/12/2026"]))
    }

    func test_lotLineIgnored() {
        assertDate(["LOT 20/11/2026", "18.01.2027"], day(2027, 1, 18))
    }

    func test_useByBeatsSellBy() {
        assertDate(["DISPLAY UNTIL 28/12/2026", "USE BY 30/12/2026"], day(2026, 12, 30))
    }

    func test_sellByUsedWhenOnlyDate() {
        assertDate(["SELL BY 28/12/2026"], day(2026, 12, 28))
    }

    func test_keywordedDateBeatsLaterUnlabelledDate() {
        assertDate(["EXP 15/01/2027", "Since 1923 · 31/12/2030"], day(2027, 1, 15))
    }

    func test_exdIsExpiry_prdIsProduction() {
        // Seen on a French biscuit pack: production date first.
        assertDate(["PRD : 10.12.2026", "EXD : 16.10.2027"], day(2027, 10, 16))
    }

    func test_prdOnlyLine_givesNothing() {
        XCTAssertNil(parse(["PRD 10.12.2026"]))
    }

    func test_dateInsideLongerCode_ignored() {
        XCTAssertNil(parse(["01-020-2027-9-02-16303-01-10"]))
        XCTAssertNil(parse(["L 12-25/03/2027-8"]))
    }

    // MARK: - Loosely printed dates

    func test_yearFirst_spaceAfterDot() {
        assertDate(["EXP : 2027. 11.03"], day(2027, 11, 3))
    }

    func test_yearFirst_withKoreanUntil() {
        // "까지" = "until", run into the date with a stray space.
        assertDate(["2027.04. 07까지"], day(2027, 4, 7))
    }

    func test_yearFirst_commaForDot() {
        assertDate(["2027,12.27（3）"], day(2027, 12, 27))
        assertDate(["2027.12,06"], day(2027, 12, 6))
    }

    func test_yearFirst_spaces() {
        assertDate(["BBE 2027 02 07"], day(2027, 2, 7))
        assertDate(["2027 06 30"], day(2027, 6, 30))
    }

    func test_yearFirst_spacedSingleDigits_needKeyword() {
        XCTAssertNil(parse(["2027 6 3"]))
        assertDate(["EXP 2027 6 3"], day(2027, 6, 3))
    }

    func test_mixedSeparators_fourDigitYear() {
        assertDate(["01/12 2027"], day(2027, 12, 1), alternative: day(2027, 1, 12))
        assertDate(["EXP 25. 03. 2027"], day(2027, 3, 25))
    }

    func test_spacedDate_aloneOnItsLine() {
        assertDate(["05 07 2027"], day(2027, 7, 5), alternative: day(2027, 5, 7))
        assertDate(["NET WT 120g", "28 10 27"], day(2027, 10, 28), alternative: day(2028, 10, 27))
        // A month and year with a space is too often the end of a longer
        // date ("10 02 2027" read in pieces).
        XCTAssertNil(parse(["- 02 2027"]))
    }

    func test_spacedSlashes() {
        assertDate(["18 / 04 / 27"], day(2027, 4, 18))
        XCTAssertEqual(ExpiryDateParser.closeSpacedSlashes(in: "18 / 04 / 27"), "18/04/27")
        XCTAssertEqual(ExpiryDateParser.closeSpacedSlashes(in: "150g / 100g"), "150g / 100g")
    }

    func test_yearMonth_aloneOrAfterKeyword() {
        assertDate(["2027.12"], day(2027, 12, 31))
        assertDate(["EXP 2027-06"], day(2027, 6, 30))
        XCTAssertNil(parse(["Energy 2027.12 kJ"]))
        XCTAssertNil(parse(["2027.12."]), "the day is missing")
    }

    func test_yearFirst_dayRunIntoMonth() {
        assertDate(["2027.0221"], day(2027, 2, 21))
        XCTAssertNil(parse(["No. 2027.0221 A"]))
    }

    func test_yearFirst_daySplitInTwo_isNotTheSecond() {
        // OCR read "2027.02.21까지" as "2027.02.2 1까지".
        XCTAssertNil(parse(["2027.02.2 1까지"]))
        // A time after the date is fine.
        assertDate(["2027.02.2 14:00"], day(2027, 2, 2))
    }

    func test_monthNameDay_twoDigitYear_afterKeyword() {
        assertDate(["BEST BY APR/29/27 10:00FL60"], day(2027, 4, 29), locale: us)
        assertDate(["USE BY MAY 24 27 N C"], day(2027, 5, 24), locale: us)
    }

    func test_monthNameDay_twoDigitYear_needsKeyword() {
        XCTAssertNil(parse(["MAY 24 27"], locale: us))
    }

    // MARK: - Dates without a keyword

    func test_withoutKeyword_pastDateDroppedForFutureOne() {
        let reading = parse(["14/01/2027", "15/01/2026"])
        XCTAssertEqual(reading?.date, day(2027, 1, 14))
        XCTAssertNil(reading?.alternative)
    }

    func test_withoutKeyword_oneDateUsed() {
        assertDate(["Semi Skimmed Milk", "14/01/2027"], day(2027, 1, 14))
    }

    func test_twoStackedDates_lowerSelected_upperOffered() {
        let reading = parse(["Offer ends 31/12/2028", "Semi Skimmed Milk", "15/01/2027"])
        XCTAssertEqual(reading?.date, day(2027, 1, 15))
        XCTAssertEqual(reading?.alternative, day(2028, 12, 31))
        XCTAssertEqual(reading?.ambiguity, .twoDates)
    }

    func test_twoDatesOnOneLine_firstSelected() {
        let reading = parse(["15/01/2027 31/12/2028"])
        XCTAssertEqual(reading?.date, day(2027, 1, 15))
        XCTAssertEqual(reading?.alternative, day(2028, 12, 31))
        XCTAssertEqual(reading?.ambiguity, .twoDates)
    }

    func test_sameDateTwice_isOneDate() {
        let reading = parse(["15/01/2027", "15/01/2027"])
        XCTAssertEqual(reading?.date, day(2027, 1, 15))
        XCTAssertNil(reading?.alternative)
    }

    func test_threeDates_giveNothing() {
        XCTAssertNil(parse(["15/01/2027", "20/02/2027", "31/12/2028"]))
    }

    func test_twoDatesThatEachReadTwoWays_giveNothing() {
        XCTAssertNil(parse(["03/01/2027", "04/02/2027"]))
    }

    func test_onlyPastDates_lowerOneSelected() {
        let reading = parse(["15/12/2026", "20/12/2026"])
        XCTAssertEqual(reading?.date, day(2026, 12, 20))
        XCTAssertEqual(reading?.isPast, true)
    }

    func test_keywordDateStillBeatsTwoUnlabelled() {
        assertDate(["31/12/2028", "BEST BEFORE 15/01/2027", "20/02/2027"], day(2027, 1, 15))
    }

    func test_keywordInsideWordDoesNotCount() {
        // "PRODUCT" isn't PROD, so the date still counts.
        assertDate(["PRODUCT OF ITALY 14/02/2027"], day(2027, 2, 14))
    }

    // MARK: - Believable range and past dates

    func test_pastDate_flagged() {
        let reading = parse(["USE BY 20/12/2026"])
        XCTAssertEqual(reading?.date, day(2026, 12, 20))
        XCTAssertEqual(reading?.isPast, true)
    }

    func test_today_notPast() {
        XCTAssertEqual(parse(["USE BY 24/12/2026"])?.isPast, false)
    }

    func test_moreThanAYearAgo_ignored() {
        XCTAssertNil(parse(["EXP 01/11/2025"]))
    }

    func test_farFuture_ignored() {
        XCTAssertNil(parse(["EXP 01/01/2040"]))
    }

    func test_priceIsNotADate() {
        XCTAssertNil(parse(["£1.25", "1.5 L"]))
    }

    func test_noDate_givesNil() {
        XCTAssertNil(parse(["Semi Skimmed Milk", "2 PINTS"]))
    }

    // MARK: - OCR slips

    func test_letterOAndLInsideNumbers() {
        assertDate(["EXP O3/l2/2O27"], day(2027, 12, 3), alternative: day(2027, 3, 12))
    }

    func test_slashReadAsBar() {
        assertDate(["BEST BEFORE 03/02|2027"], day(2027, 2, 3), alternative: day(2027, 3, 2))
        assertDate(["EXP 2027|02/03"], day(2027, 2, 3))
    }

    func test_barIsASlashOnlyBesideAnotherSlash() {
        XCTAssertEqual(ExpiryDateParser.fixSlashSlips(in: "03/02|2027"), "03/02/2027")
        XCTAssertEqual(ExpiryDateParser.fixSlashSlips(in: "03.02|2027"), "03.02|2027")
        XCTAssertEqual(ExpiryDateParser.fixSlashSlips(in: "LOT 12|34|56"), "LOT 12|34|56")
    }

    func test_slipFixLeavesWordsAlone() {
        XCTAssertEqual(ExpiryDateParser.fixDigitSlips(in: "BOLD Olive Oil"), "BOLD Olive Oil")
        XCTAssertEqual(ExpiryDateParser.fixDigitSlips(in: "2O27"), "2027")
    }

    // MARK: - Locale order

    func test_dateOrder() {
        XCTAssertEqual(ExpiryDateParser.dateOrder(us), .monthDayYear)
        XCTAssertEqual(ExpiryDateParser.dateOrder(uk), .dayMonthYear)
        XCTAssertEqual(ExpiryDateParser.dateOrder(Locale(identifier: "de_DE")), .dayMonthYear)
        XCTAssertEqual(ExpiryDateParser.dateOrder(Locale(identifier: "ja_JP")), .yearMonthDay)
        XCTAssertEqual(ExpiryDateParser.dateOrder(Locale(identifier: "zh_CN")), .yearMonthDay)
        XCTAssertEqual(ExpiryDateParser.dateOrder(Locale(identifier: "ko_KR")), .yearMonthDay)
    }
}
