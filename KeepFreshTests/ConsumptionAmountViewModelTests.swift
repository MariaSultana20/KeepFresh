import XCTest
@testable import KeepFresh

@MainActor
final class ConsumptionAmountViewModelTests: XCTestCase {

    private let us = Locale(identifier: "en_US")

    private func item(_ quantity: Double, _ unit: Item.Unit) -> Item {
        Item(name: "Thing", category: "Pantry", quantity: quantity, unit: unit, expiryDate: Date())
    }

    func test_needsAmount() {
        XCTAssertFalse(ConsumptionAmountViewModel.needsAmount(for: item(1, .piece)))
        XCTAssertFalse(ConsumptionAmountViewModel.needsAmount(for: item(1, .box)))
        XCTAssertTrue(ConsumptionAmountViewModel.needsAmount(for: item(6, .piece)))
        XCTAssertTrue(ConsumptionAmountViewModel.needsAmount(for: item(1, .liter)))
        XCTAssertTrue(ConsumptionAmountViewModel.needsAmount(for: item(500, .gram)))
    }

    func test_countUnits_useStepperStartingAtOne() {
        let viewModel = ConsumptionAmountViewModel(item: item(6, .piece), kind: .used, locale: us)
        XCTAssertEqual(viewModel.input, .stepper)
        XCTAssertEqual(viewModel.title, "How many did you use?")
        XCTAssertEqual(viewModel.validAmount, 1)
        XCTAssertEqual(viewModel.amountDisplayText, "1 pc")
        XCTAssertEqual(viewModel.totalText, "of 6 pcs")
        XCTAssertEqual(viewModel.shortcuts.map(\.title), ["All"])
        XCTAssertEqual(viewModel.shortcuts.first?.accessibilityLabel, "All 6 pcs")
        XCTAssertFalse(viewModel.isAll)
        viewModel.setStepperValue(2)
        XCTAssertEqual(viewModel.amountDisplayText, "2 pcs")
    }

    /// One piece reads "1 pc" everywhere the sheet names an amount, as on the rows.
    func test_onePiece_isSingular() {
        let halfLeft = ConsumptionAmountViewModel(item: item(1.5, .piece), kind: .used, locale: us)
        XCTAssertEqual(halfLeft.amountDisplayText, "1 pc")
        XCTAssertEqual(halfLeft.totalText, "of 1.5 pcs")

        let packs = ConsumptionAmountViewModel(item: item(3, .pack), kind: .used, locale: us)
        XCTAssertEqual(packs.amountDisplayText, "1 pack")
    }

    func test_validationMessage_namesWhatIsLeft() {
        let viewModel = ConsumptionAmountViewModel(item: item(1, .liter), kind: .used, locale: us)
        viewModel.setAmountText("3")
        XCTAssertEqual(viewModel.validationMessage, "You have 1 L.")
    }

    func test_stepper_isClampedToQuantity() {
        let viewModel = ConsumptionAmountViewModel(item: item(3, .pack), kind: .discarded, locale: us)
        viewModel.setStepperValue(10)
        XCTAssertEqual(viewModel.validAmount, 3)
        XCTAssertTrue(viewModel.isAll)
        viewModel.setStepperValue(0)
        XCTAssertEqual(viewModel.validAmount, 1)
        XCTAssertEqual(viewModel.title, "How many did you throw away?")
    }

    func test_measureUnits_useNumberFieldWithShortcuts() {
        let viewModel = ConsumptionAmountViewModel(item: item(2, .liter), kind: .used, locale: us)
        XCTAssertEqual(viewModel.input, .number)
        XCTAssertEqual(viewModel.title, "How much did you use?")
        XCTAssertEqual(viewModel.shortcuts.map(\.title), ["¼", "½", "All"])

        viewModel.select(viewModel.shortcuts[1])
        XCTAssertEqual(viewModel.validAmount, 1)
        XCTAssertEqual(viewModel.amountText, "1")

        viewModel.select(viewModel.shortcuts[0])
        XCTAssertEqual(viewModel.amountText, "0.5")
    }

    func test_numberField_validation() {
        let viewModel = ConsumptionAmountViewModel(item: item(500, .gram), kind: .used, locale: us)

        viewModel.setAmountText("")
        XCTAssertNil(viewModel.validAmount)
        XCTAssertEqual(viewModel.validationMessage, "Enter an amount.")

        viewModel.setAmountText("0")
        XCTAssertEqual(viewModel.validationMessage, "Enter an amount greater than zero.")

        viewModel.setAmountText("600")
        XCTAssertEqual(viewModel.validationMessage, "You have 500 g.")

        viewModel.setAmountText("125.5")
        XCTAssertEqual(viewModel.validAmount, 125.5)
        XCTAssertNil(viewModel.validationMessage)
    }

    func test_numberField_parsesLocaleDecimalSeparator() {
        let german = Locale(identifier: "de_DE")
        let viewModel = ConsumptionAmountViewModel(item: item(2, .kilogram), kind: .used, locale: german)
        viewModel.setAmountText("0,25")
        XCTAssertEqual(viewModel.validAmount, 0.25)
    }

    func test_detailText_namesTheBatchOnlyWhenAsked() {
        let milk = item(2, .liter)
        XCTAssertEqual(ConsumptionAmountViewModel(item: milk, kind: .used, locale: us).detailText, "of 2 L")

        let batch = ConsumptionAmountViewModel(item: milk, kind: .used, showsExpiry: true, locale: us)
        XCTAssertEqual(batch.detailText, "of 2 L · \(ExpiryStatusCalculator.displayText(for: milk.expiryDate))")
        XCTAssertEqual(batch.totalText, "of 2 L", "the shortcuts' labels are built from this")
    }

    func test_lessThanOneUnit_startsAtAll() {
        let viewModel = ConsumptionAmountViewModel(item: item(0.5, .liter), kind: .used, locale: us)
        XCTAssertEqual(viewModel.validAmount, 0.5)
        XCTAssertTrue(viewModel.isAll)
    }
}
