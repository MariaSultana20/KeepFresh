import UIKit

/// Small sheet to fix a shopping line: name, amount and unit. Save is
/// disabled while the name is blank.
final class ShoppingItemEditViewController: UIViewController {

    /// Called with the edited line; the owner saves it and dismisses.
    var onSave: ((ShoppingListItem) -> Void)?
    var onCancel: (() -> Void)?

    private var item: ShoppingListItem
    private var selectedUnit: Item.Unit?

    private let scrollView = UIScrollView()
    private let nameField = UITextField()
    private let quantityField = UITextField()
    private let unitButton = UIButton(configuration: .plain())
    private var keyboardHelper: KeyboardAvoidingScrollHelper?

    private lazy var saveButton = UIBarButtonItem(
        systemItem: .save, primaryAction: UIAction { [weak self] _ in self?.save() }
    )

    init(item: ShoppingListItem) {
        self.item = item
        self.selectedUnit = item.unit
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Edit Item"
        view.backgroundColor = AppTheme.Color.groupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.onCancel?() }
        )
        navigationItem.rightBarButtonItem = saveButton

        configureFields()
        layout()
        keyboardHelper = KeyboardAvoidingScrollHelper(scrollView: scrollView, hostView: view)
        updateSaveEnabled()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        nameField.becomeFirstResponder()
    }

    private func configureFields() {
        nameField.text = item.name
        nameField.placeholder = "Name"
        nameField.accessibilityLabel = "Name"
        nameField.returnKeyType = .next
        nameField.autocapitalizationType = .sentences
        nameField.clearButtonMode = .whileEditing
        nameField.delegate = self
        nameField.addAction(UIAction { [weak self] _ in self?.updateSaveEnabled() }, for: .editingChanged)

        quantityField.text = item.quantity.map(Item.formatQuantity)
        quantityField.placeholder = "Amount (optional)"
        quantityField.accessibilityLabel = "Amount"
        quantityField.keyboardType = .decimalPad

        for field in [nameField, quantityField] {
            field.font = AppTheme.Font.body()
            field.adjustsFontForContentSizeCategory = true
            field.textColor = AppTheme.Color.textPrimary
        }

        unitButton.showsMenuAsPrimaryAction = true
        unitButton.changesSelectionAsPrimaryAction = true
        unitButton.configuration?.contentInsets = .zero
        unitButton.accessibilityLabel = "Unit"
        let none = UIAction(title: "None", state: selectedUnit == nil ? .on : .off) { [weak self] _ in
            self?.selectedUnit = nil
        }
        let units = Item.Unit.allCases.map { unit in
            UIAction(title: unit.displayName, state: selectedUnit == unit ? .on : .off) { [weak self] _ in
                self?.selectedUnit = unit
            }
        }
        unitButton.menu = UIMenu(children: [none, UIMenu(options: .displayInline, children: units)])
    }

    private func layout() {
        let nameRow = makeRow(nameField)
        let unitLabel = UILabel()
        unitLabel.text = "Unit"
        unitLabel.font = AppTheme.Font.body()
        unitLabel.adjustsFontForContentSizeCategory = true
        unitLabel.textColor = AppTheme.Color.textPrimary
        unitLabel.isAccessibilityElement = false
        let unitStack = UIStackView(arrangedSubviews: [unitLabel, UIView(), unitButton])
        unitStack.alignment = .center

        let amountCard = UIStackView(arrangedSubviews: [makeRow(quantityField), makeSeparator(), makeRow(unitStack)])
        amountCard.axis = .vertical
        AppTheme.applyCardStyle(to: amountCard, cornerRadius: AppTheme.Metrics.controlCornerRadius)
        amountCard.backgroundColor = AppTheme.Color.groupedCardBackground

        let nameCard = UIStackView(arrangedSubviews: [nameRow])
        AppTheme.applyCardStyle(to: nameCard, cornerRadius: AppTheme.Metrics.controlCornerRadius)
        nameCard.backgroundColor = AppTheme.Color.groupedCardBackground

        let stack = UIStackView(arrangedSubviews: [nameCard, amountCard])
        stack.axis = .vertical
        stack.spacing = AppTheme.Spacing.xl
        stack.translatesAutoresizingMaskIntoConstraints = false

        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        scrollView.addSubview(stack)
        let margin = AppTheme.Metrics.screenMargin
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: AppTheme.Spacing.lg),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -AppTheme.Spacing.lg),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: margin),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -margin),
        ])
    }

    private func makeRow(_ content: UIView) -> UIView {
        let row = UIView()
        content.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: AppTheme.Spacing.lg),
            content.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -AppTheme.Spacing.lg),
            content.topAnchor.constraint(equalTo: row.topAnchor, constant: AppTheme.Spacing.md),
            content.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -AppTheme.Spacing.md),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: AppTheme.Metrics.formRowHeight),
        ])
        return row
    }

    private func makeSeparator() -> UIView {
        let line = UIView()
        line.backgroundColor = AppTheme.Color.separator
        line.heightAnchor.constraint(equalToConstant: AppTheme.Metrics.hairline).isActive = true
        return line
    }

    private func updateSaveEnabled() {
        saveButton.isEnabled = !(nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func save() {
        guard let quantity = ShoppingListViewModel.parseQuantity(quantityField.text ?? "") else {
            let alert = UIAlertController(
                title: "Check the Amount", message: "Enter a number, like 2 or 1.5, or leave it empty.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }
        item.name = nameField.text ?? ""
        item.quantity = quantity.value
        item.unit = quantity.value == nil ? nil : selectedUnit
        onSave?(item)
    }
}

extension ShoppingItemEditViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        quantityField.becomeFirstResponder()
        return false
    }
}
