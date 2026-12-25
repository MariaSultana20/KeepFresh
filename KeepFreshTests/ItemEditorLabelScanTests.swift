import UIKit
import XCTest
@testable import KeepFresh

/// Scan Label in the Add Item form: the fill rules (never overwrite what
/// the user typed, never a past date), Undo, the date chips and the footer.
/// The editor is stood in for by `form`, which the view model reads and
/// writes through the same closures the real editor sets.
@MainActor
final class ItemEditorLabelScanTests: XCTestCase {

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    private lazy var today = date(2026, 12, 24)

    private var form = ItemFormSnapshot(name: "", category: "", quantityText: "1", unit: .piece, expiryDate: Date())
    private var appliedReasons: [FormChangeReason] = []

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func makeViewModel(prefill: ItemPrefill? = nil, existingItem: Item? = nil) -> ItemEditorViewModel {
        form.expiryDate = today
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(),
            productImageService: InMemoryProductImageService(),
            existingItem: existingItem,
            prefill: prefill
        )
        if let prefill {
            form.name = prefill.name
            form.category = prefill.category
            form.quantityText = ItemFormChanges.quantityText(for: prefill.quantity)
            form.unit = prefill.unit
        }
        viewModel.currentFormValues = { [unowned self] in form }
        viewModel.onFormChanges = { [unowned self] changes, reason in
            appliedReasons.append(reason)
            if let name = changes.name { form.name = name }
            if let category = changes.category { form.category = category }
            if let quantityText = changes.quantityText { form.quantityText = quantityText }
            if let unit = changes.unit { form.unit = unit }
            if let expiryDate = changes.expiryDate { form.expiryDate = expiryDate }
        }
        return viewModel
    }

    private func reading(_ date: Date, alternative: Date? = nil) -> ExpiryDateReading {
        ExpiryDateReading(date: date, alternative: alternative, isPast: date < today)
    }

    private var milk: LabelScanResult {
        LabelScanResult(
            name: "Whole Milk", category: "Dairy",
            size: PackageSize(quantity: 2, unit: .liter),
            expiry: reading(date(2027, 1, 14))
        )
    }

    // MARK: - Filling an empty form

    func test_scan_fillsEveryFieldOfAnEmptyForm() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(milk, today: today, calendar: calendar)

        XCTAssertEqual(form.name, "Whole Milk")
        XCTAssertEqual(form.category, "Dairy")
        XCTAssertEqual(form.quantityText, "2")
        XCTAssertEqual(form.unit, .liter)
        XCTAssertEqual(form.expiryDate, date(2027, 1, 14))
        XCTAssertEqual(viewModel.scanState, .filled([.name, .category, .size, .expiry], passedDate: nil))
        XCTAssertEqual(viewModel.scannedFields, [.name, .category, .size, .expiry])
        XCTAssertEqual(appliedReasons, [.scan])
        XCTAssertTrue(viewModel.canUndoScan)
    }

    func test_fractionalSize_keepsItsDecimal() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(size: PackageSize(quantity: 1.5, unit: .liter)), today: today, calendar: calendar)
        XCTAssertEqual(form.quantityText, "1.5")
    }

    // MARK: - Never overwrite what the user typed

    func test_typedName_isKept_otherFieldsFill() {
        let viewModel = makeViewModel()
        form.name = "Oat Milk"
        viewModel.fieldEdited(.name)

        viewModel.applyScanResult(milk, today: today, calendar: calendar)

        XCTAssertEqual(form.name, "Oat Milk")
        XCTAssertEqual(form.unit, .liter)
        XCTAssertEqual(viewModel.scanState, .filled([.category, .size, .expiry], passedDate: nil))
    }

    func test_steppedQuantity_isKept() {
        let viewModel = makeViewModel()
        form.quantityText = "3"
        viewModel.fieldEdited(.size)

        viewModel.applyScanResult(milk, today: today, calendar: calendar)

        XCTAssertEqual(form.quantityText, "3")
        XCTAssertEqual(form.unit, .piece)
        XCTAssertFalse(viewModel.scannedFields.contains(.size))
    }

    func test_pickedExpiryDate_isKept() {
        let viewModel = makeViewModel()
        form.expiryDate = date(2027, 2, 1)
        viewModel.fieldEdited(.expiry)

        viewModel.applyScanResult(milk, today: today, calendar: calendar)

        XCTAssertEqual(form.expiryDate, date(2027, 2, 1))
    }

    func test_prefilledNameAndAmount_areKept() {
        let source = Item(name: "Milk", category: "Dairy", quantity: 4, unit: .liter, purchaseDate: nil, expiryDate: date(2026, 12, 1), reminderDaysBefore: 1)
        let viewModel = makeViewModel(prefill: ItemPrefill(buyingAgain: source))

        viewModel.applyScanResult(milk, today: today, calendar: calendar)

        XCTAssertEqual(form.name, "Milk")
        XCTAssertEqual(form.category, "Dairy")
        XCTAssertEqual(form.quantityText, "4")
        XCTAssertEqual(form.expiryDate, date(2027, 1, 14))
        XCTAssertEqual(viewModel.scanState, .filled([.expiry], passedDate: nil))
    }

    func test_clearedName_canBeFilledAgain() {
        let viewModel = makeViewModel()
        form.name = ""
        viewModel.fieldEdited(.name)

        viewModel.applyScanResult(milk, today: today, calendar: calendar)

        XCTAssertEqual(form.name, "Whole Milk")
    }

    func test_everythingAlreadyTyped_isNothingNew() {
        let viewModel = makeViewModel()
        form.name = "Milk"
        form.category = "Drinks"
        [ScanField.name, .category, .size, .expiry].forEach(viewModel.fieldEdited)

        viewModel.applyScanResult(milk, today: today, calendar: calendar)

        XCTAssertEqual(viewModel.scanState, .nothingNew)
        XCTAssertTrue(appliedReasons.isEmpty)
        XCTAssertFalse(viewModel.canUndoScan)
    }

    // MARK: - Scanning again merges

    func test_secondScan_strongerName_replaces_andAddsNewOnes() {
        let viewModel = makeViewModel()
        // The front of the pack: a guessed name only.
        viewModel.applyScanResult(LabelScanResult(name: "Milk", nameSource: .guess), today: today, calendar: calendar)
        // Again, with a catalog match and the date.
        viewModel.applyScanResult(LabelScanResult(name: "Whole Milk", nameSource: .catalog, expiry: reading(date(2027, 1, 14))), today: today, calendar: calendar)

        XCTAssertEqual(form.name, "Whole Milk")
        XCTAssertEqual(form.expiryDate, date(2027, 1, 14))
        XCTAssertEqual(viewModel.scannedFields, [.name, .expiry])
    }

    func test_backOfPack_guess_keepsTheFrontName() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(name: "Greek Yogurt", nameSource: .guess, category: "Dairy"), today: today, calendar: calendar)
        viewModel.applyScanResult(
            LabelScanResult(name: "Keep Refrigerated", nameSource: .guess, category: "Frozen", expiry: reading(date(2027, 1, 14))),
            today: today, calendar: calendar
        )

        XCTAssertEqual(form.name, "Greek Yogurt")
        XCTAssertEqual(form.category, "Dairy")
        XCTAssertEqual(form.expiryDate, date(2027, 1, 14))
        XCTAssertEqual(viewModel.scanState, .filled([.expiry], passedDate: nil))
    }

    func test_modelName_beatsGuess_butNotCatalog() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(name: "Fage", nameSource: .guess), today: today, calendar: calendar)
        viewModel.applyScanResult(LabelScanResult(name: "Greek Yogurt", nameSource: .model), today: today, calendar: calendar)
        XCTAssertEqual(form.name, "Greek Yogurt")

        viewModel.applyScanResult(LabelScanResult(name: "Whole Milk", nameSource: .catalog), today: today, calendar: calendar)
        viewModel.applyScanResult(LabelScanResult(name: "Yogurt Drink", nameSource: .model), today: today, calendar: calendar)
        XCTAssertEqual(form.name, "Whole Milk")
    }

    func test_tappedName_alwaysReplaces() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(name: "Whole Milk", nameSource: .catalog), today: today, calendar: calendar)
        viewModel.applyScanResult(LabelScanResult(name: "Oat Milk", nameSource: .tapped), today: today, calendar: calendar)
        XCTAssertEqual(form.name, "Oat Milk")
        viewModel.applyScanResult(LabelScanResult(name: "Soy Milk", nameSource: .tapped), today: today, calendar: calendar)
        XCTAssertEqual(form.name, "Soy Milk")
    }

    func test_categoryWithoutName_fillsOnlyAnEmptyCategory() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(category: "Frozen"), today: today, calendar: calendar)
        XCTAssertEqual(form.category, "Frozen")
        viewModel.applyScanResult(LabelScanResult(category: "Dairy"), today: today, calendar: calendar)
        XCTAssertEqual(form.category, "Frozen")
    }

    func test_undo_restoresTheNameSource() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(name: "Fage", nameSource: .guess), today: today, calendar: calendar)
        viewModel.applyScanResult(LabelScanResult(name: "Whole Milk", nameSource: .catalog), today: today, calendar: calendar)
        viewModel.undoLastScan()
        XCTAssertEqual(form.name, "Fage")
        // Back to a guess, so a model name may replace it again.
        viewModel.applyScanResult(LabelScanResult(name: "Greek Yogurt", nameSource: .model), today: today, calendar: calendar)
        XCTAssertEqual(form.name, "Greek Yogurt")
    }

    func test_failedRescan_keepsUndoForTheEarlierFill() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(milk, today: today, calendar: calendar)
        viewModel.applyScanResult(.empty, today: today, calendar: calendar)
        XCTAssertEqual(viewModel.scanState, .nothingFound)
        XCTAssertTrue(viewModel.canUndoScan)

        viewModel.undoLastScan()
        XCTAssertEqual(form.name, "")
        XCTAssertEqual(form.expiryDate, today)
    }

    func test_nothingNewRescan_keepsUndo() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(milk, today: today, calendar: calendar)
        viewModel.applyScanResult(LabelScanResult(name: "Whole Milk"), today: today, calendar: calendar)
        XCTAssertEqual(viewModel.scanState, .nothingNew)
        XCTAssertTrue(viewModel.canUndoScan)
    }

    func test_scannedValueEditedByUser_isNotReplacedByTheNextScan() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(name: "Milk"), today: today, calendar: calendar)
        form.name = "Milk (Kitchen Fridge)"
        viewModel.fieldEdited(.name)

        viewModel.applyScanResult(LabelScanResult(name: "Whole Milk"), today: today, calendar: calendar)

        XCTAssertEqual(form.name, "Milk (Kitchen Fridge)")
        XCTAssertEqual(viewModel.scanState, .nothingNew)
    }

    // MARK: - Undo

    func test_undo_restoresTheValuesFromBeforeTheScan() {
        let viewModel = makeViewModel()
        form.quantityText = "1"
        viewModel.applyScanResult(milk, today: today, calendar: calendar)

        viewModel.undoLastScan()

        XCTAssertEqual(form, ItemFormSnapshot(name: "", category: "", quantityText: "1", unit: .piece, expiryDate: today))
        XCTAssertEqual(viewModel.scanState, .idle)
        XCTAssertTrue(viewModel.scannedFields.isEmpty)
        XCTAssertEqual(appliedReasons, [.scan, .undo])
        XCTAssertFalse(viewModel.canUndoScan)
    }

    func test_undo_keepsAFieldEditedAfterTheScan() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(milk, today: today, calendar: calendar)
        form.name = "Semi-Skimmed"
        viewModel.fieldEdited(.name)

        viewModel.undoLastScan()

        XCTAssertEqual(form.name, "Semi-Skimmed")
        XCTAssertEqual(form.category, "")
    }

    func test_undoOfSecondScan_keepsTheFirstScansValuesAndMarks() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(name: "Milk"), today: today, calendar: calendar)
        viewModel.applyScanResult(LabelScanResult(name: "Whole Milk", expiry: reading(date(2027, 1, 14))), today: today, calendar: calendar)

        viewModel.undoLastScan()

        XCTAssertEqual(form.name, "Milk")
        XCTAssertEqual(form.expiryDate, today)
        XCTAssertEqual(viewModel.scannedFields, [.name])
    }

    func test_editingEveryFilledField_removesUndo() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(name: "Milk"), today: today, calendar: calendar)
        viewModel.fieldEdited(.name)
        XCTAssertFalse(viewModel.canUndoScan)
    }

    // MARK: - Dates

    func test_pastDate_isNotFilled_andIsExplained() {
        let viewModel = makeViewModel()
        let passed = date(2026, 12, 3)
        viewModel.applyScanResult(LabelScanResult(expiry: reading(passed)), today: today, calendar: calendar)

        XCTAssertEqual(form.expiryDate, today)
        XCTAssertEqual(viewModel.scanState, .datePassed(passed))
        XCTAssertTrue(appliedReasons.isEmpty)
    }

    func test_pastDate_otherFieldsStillFill() {
        let viewModel = makeViewModel()
        let passed = date(2026, 12, 3)
        viewModel.applyScanResult(LabelScanResult(name: "Milk", expiry: reading(passed)), today: today, calendar: calendar)

        XCTAssertEqual(form.name, "Milk")
        XCTAssertEqual(viewModel.scanState, .filled([.name], passedDate: passed))
    }

    func test_todaysDate_isFilled() {
        let viewModel = makeViewModel()
        form.expiryDate = date(2027, 6, 1)
        viewModel.applyScanResult(LabelScanResult(expiry: reading(today)), today: today, calendar: calendar)
        XCTAssertEqual(form.expiryDate, today)
    }

    func test_unclearDayMonthOrder_offersBothDates_regionOrderSelected() {
        let viewModel = makeViewModel()
        let first = date(2027, 1, 3), second = date(2027, 3, 1)
        viewModel.applyScanResult(LabelScanResult(expiry: reading(first, alternative: second)), today: today, calendar: calendar)

        XCTAssertEqual(form.expiryDate, first)
        XCTAssertEqual(viewModel.expiryChoice, ExpiryDateChoice(options: [first, second], selected: first))
    }

    func test_twoUnlabelledDates_offerBoth_withTheirReason() {
        let viewModel = makeViewModel()
        let lower = date(2027, 1, 15), upper = date(2028, 12, 31)
        var expiry = reading(lower, alternative: upper)
        expiry.ambiguity = .twoDates
        viewModel.applyScanResult(LabelScanResult(expiry: expiry), today: today, calendar: calendar)

        XCTAssertEqual(form.expiryDate, lower)
        XCTAssertEqual(viewModel.expiryChoice, ExpiryDateChoice(options: [lower, upper], selected: lower, reason: .twoDates))
    }

    func test_choiceCaption_saysWhy() {
        XCTAssertEqual(ExpiryDateChoiceView.caption(for: .order), "The label's date can be read two ways. Which is it?")
        XCTAssertEqual(ExpiryDateChoiceView.caption(for: .twoDates), "This label shows two dates. Which is the expiry date?")
    }

    func test_choosingTheOtherDate_fillsIt_andKeepsTheChips() {
        let viewModel = makeViewModel()
        let first = date(2027, 1, 3), second = date(2027, 3, 1)
        viewModel.applyScanResult(LabelScanResult(expiry: reading(first, alternative: second)), today: today, calendar: calendar)

        viewModel.chooseExpiry(second)

        XCTAssertEqual(form.expiryDate, second)
        XCTAssertEqual(viewModel.expiryChoice?.selected, second)
        XCTAssertEqual(appliedReasons.last, .expiryChoice)
        XCTAssertTrue(viewModel.scannedFields.contains(.expiry))
    }

    func test_choosingADateThatIsNotOffered_doesNothing() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(expiry: reading(date(2027, 1, 3), alternative: date(2027, 3, 1))), today: today, calendar: calendar)
        viewModel.chooseExpiry(date(2027, 5, 5))
        XCTAssertEqual(form.expiryDate, date(2027, 1, 3))
    }

    func test_editingTheDate_hidesTheChips() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(expiry: reading(date(2027, 1, 3), alternative: date(2027, 3, 1))), today: today, calendar: calendar)
        viewModel.fieldEdited(.expiry)
        XCTAssertNil(viewModel.expiryChoice)
    }

    func test_unclearDate_withOneReadingPassed_fillsTheOtherWithoutChips() {
        let viewModel = makeViewModel()
        // 12/01/2027 vs 1 Dec 2026 (already passed on 24 Dec 2026).
        viewModel.applyScanResult(LabelScanResult(expiry: reading(date(2026, 12, 1), alternative: date(2027, 1, 12))), today: today, calendar: calendar)

        XCTAssertEqual(form.expiryDate, date(2027, 1, 12))
        XCTAssertNil(viewModel.expiryChoice)
        XCTAssertEqual(viewModel.scanState, .filled([.expiry], passedDate: nil, passedReading: date(2026, 12, 1)))
    }

    func test_otherReadingPassed_footerSaysSo() {
        let state = LabelScanState.filled([.expiry], passedDate: nil, passedReading: date(2026, 12, 1))
        XCTAssertEqual(
            state.message(calendar: calendar, locale: Locale(identifier: "en_GB")),
            "Filled expiry date. Check it before saving. Check the date: read the other way round it's 1 Dec 2026, which has passed."
        )
    }

    func test_footerDate_followsTheRegion_likeTheDatePicker() {
        // US English with the region set to the UK writes dates day first,
        // as the date picker above the footer does.
        let state = LabelScanState.datePassed(date(2026, 12, 3))
        XCTAssertEqual(
            state.message(calendar: calendar, locale: Locale(identifier: "en_US@rg=gbzzzz")),
            "This label's date has passed (3 Dec 2026)."
        )
    }

    func test_bothReadingsAhead_noPassedWarning() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(LabelScanResult(expiry: reading(date(2027, 1, 3), alternative: date(2027, 3, 1))), today: today, calendar: calendar)
        XCTAssertEqual(viewModel.scanState, .filled([.expiry], passedDate: nil, passedReading: nil))
    }

    func test_regionReadingAhead_otherPassed_stillWarns() {
        let viewModel = makeViewModel()
        // "26.11.27": 26 Nov 2027 day first; 27 Nov 2026 year first.
        viewModel.applyScanResult(LabelScanResult(expiry: reading(date(2027, 11, 26), alternative: date(2026, 11, 27))), today: today, calendar: calendar)
        XCTAssertEqual(form.expiryDate, date(2027, 11, 26))
        XCTAssertEqual(viewModel.scanState, .filled([.expiry], passedDate: nil, passedReading: date(2026, 11, 27)))
    }

    func test_userTypedDate_noPassedWarning() {
        let viewModel = makeViewModel()
        viewModel.fieldEdited(.expiry)
        viewModel.applyScanResult(LabelScanResult(name: "Milk", expiry: reading(date(2026, 12, 1), alternative: date(2027, 1, 12))), today: today, calendar: calendar)
        XCTAssertEqual(viewModel.scanState, .filled([.name], passedDate: nil, passedReading: nil))
    }

    func test_readingsAhead_dropsPassedOnes() {
        let expiry = reading(date(2026, 12, 1), alternative: date(2027, 1, 12))
        XCTAssertEqual(expiry.readingsAhead(today: today, calendar: calendar), [date(2027, 1, 12)])
    }

    func test_undo_bringsBackTheEarlierChips() {
        let viewModel = makeViewModel()
        let first = date(2027, 1, 3), second = date(2027, 3, 1)
        viewModel.applyScanResult(LabelScanResult(expiry: reading(first, alternative: second)), today: today, calendar: calendar)
        viewModel.applyScanResult(LabelScanResult(expiry: reading(date(2027, 2, 20))), today: today, calendar: calendar)
        XCTAssertNil(viewModel.expiryChoice)

        viewModel.undoLastScan()

        XCTAssertEqual(form.expiryDate, first)
        XCTAssertEqual(viewModel.expiryChoice?.options, [first, second])
    }

    // MARK: - Nothing found

    func test_emptyReading_changesNothing() {
        let viewModel = makeViewModel()
        viewModel.applyScanResult(.empty, today: today, calendar: calendar)

        XCTAssertEqual(viewModel.scanState, .nothingFound)
        XCTAssertTrue(appliedReasons.isEmpty)
    }

    // MARK: - Reading through the service

    func test_readLabel_showsReading_thenFills() async {
        let viewModel = makeViewModel()
        let service = InMemoryLabelScanService(result: LabelScanResult(name: "Greek Yogurt"))

        viewModel.readLabel { try await service.scan(UIImage()) }
        XCTAssertEqual(viewModel.scanState, .reading)
        await waitUntil { viewModel.scanState != .reading }

        XCTAssertEqual(form.name, "Greek Yogurt")
        XCTAssertEqual(service.scannedImageCount, 1)
    }

    func test_readLabel_unreadablePhoto_isNothingFound() async {
        let viewModel = makeViewModel()
        let service = InMemoryLabelScanService(error: LabelTextRecognitionError.unreadableImage)

        viewModel.readLabel { try await service.scan(UIImage()) }
        await waitUntil { viewModel.scanState != .reading }

        XCTAssertEqual(viewModel.scanState, .nothingFound)
    }

    func test_cancelLabelScan_dropsTheReading() async {
        let viewModel = makeViewModel()
        viewModel.readLabel {
            try await Task.sleep(for: .milliseconds(50))
            return LabelScanResult(name: "Late")
        }
        viewModel.cancelLabelScan()
        try? await Task.sleep(for: .milliseconds(150))

        XCTAssertEqual(viewModel.scanState, .idle)
        XCTAssertEqual(form.name, "")
    }

    func test_newScan_replacesOneInProgress() async {
        let viewModel = makeViewModel()
        viewModel.readLabel {
            try await Task.sleep(for: .milliseconds(100))
            return LabelScanResult(name: "First")
        }
        viewModel.readLabel { LabelScanResult(name: "Second") }
        try? await Task.sleep(for: .milliseconds(200))

        XCTAssertEqual(form.name, "Second")
    }

    func test_scanLabel_forwardsTheSourceToTheCoordinator() {
        let viewModel = makeViewModel()
        var sources: [LabelScanSource] = []
        viewModel.onScanLabel = { sources.append($0) }
        viewModel.scanLabel(from: .library)
        viewModel.scanLabel(from: .camera)
        XCTAssertEqual(sources, [.library, .camera])
    }

    func test_labelScan_isOfferedInAddModeOnly() {
        XCTAssertTrue(makeViewModel().showsLabelScan)
        let item = Item(name: "Milk", category: "Dairy", quantity: 1, unit: .liter, purchaseDate: nil, expiryDate: date(2027, 1, 1), reminderDaysBefore: 1)
        XCTAssertFalse(makeViewModel(existingItem: item).showsLabelScan)
    }

    // MARK: - Footer

    private let english = Locale(identifier: "en_GB")

    func test_message_listsTheFilledFields() {
        XCTAssertEqual(
            LabelScanState.filled([.expiry, .name, .size], passedDate: nil).message(calendar: calendar, locale: english),
            "Filled name, size and expiry date. Check them before saving."
        )
        XCTAssertEqual(
            LabelScanState.filled([.name], passedDate: nil).message(calendar: calendar, locale: english),
            "Filled name. Check it before saving."
        )
    }

    func test_message_pastDate_namesTheDate() {
        XCTAssertEqual(
            LabelScanState.datePassed(date(2026, 12, 3)).message(calendar: calendar, locale: english),
            "This label's date has passed (3 Dec 2026)."
        )
        XCTAssertEqual(
            LabelScanState.filled([.name], passedDate: date(2026, 12, 3)).message(calendar: calendar, locale: english),
            "Filled name. Check it before saving. This label's date has passed (3 Dec 2026)."
        )
    }

    func test_message_isNilWhileIdleOrReading() {
        XCTAssertNil(LabelScanState.idle.message())
        XCTAssertNil(LabelScanState.reading.message())
        XCTAssertNotNil(LabelScanState.nothingFound.message())
    }

    // MARK: - Helpers

    private func waitUntil(timeout: TimeInterval = 2, _ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}
