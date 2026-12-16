import UIKit

/// The "How many did you use?" sheet, shown from Item Details when an item
/// could be used in part. Count units get a stepper; weights and volumes a
/// number field. Both have shortcut chips (All, or ¼ · ½ · All).
final class ConsumptionAmountViewController: UIViewController {

    private let viewModel: ConsumptionAmountViewModel
    private let onDone: (Double) -> Void

    private let scrollView = UIScrollView()

    private let totalLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.body()
        label.textColor = AppTheme.Color.textSecondary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let valueLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.title()
        label.textColor = AppTheme.Color.textPrimary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let stepper = UIStepper()

    private let amountField: UITextField = {
        let field = UITextField()
        field.keyboardType = .decimalPad
        field.font = AppTheme.Font.title()
        field.adjustsFontForContentSizeCategory = true
        field.borderStyle = .none
        field.backgroundColor = AppTheme.Color.inputBackground
        field.layer.cornerRadius = AppTheme.Metrics.controlCornerRadius
        field.layer.cornerCurve = .continuous
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        field.leftViewMode = .always
        field.rightViewMode = .always
        field.accessibilityIdentifier = "consumption.amount"
        return field
    }()

    private let validationLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.caption()
        label.textColor = AppTheme.Color.expired
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let chipsStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = AppTheme.Spacing.sm
        stack.distribution = .fillEqually
        return stack
    }()

    private lazy var doneItem = UIBarButtonItem(
        title: viewModel.doneTitle, style: .done, target: self, action: #selector(doneTapped)
    )

    init(viewModel: ConsumptionAmountViewModel, onDone: @escaping (Double) -> Void) {
        self.viewModel = viewModel
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Wraps the sheet in a navigation controller with medium/large detents.
    func embeddedInSheet() -> UINavigationController {
        let navigationController = UINavigationController(rootViewController: self)
        if let sheet = navigationController.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = false
        }
        return navigationController
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.Color.background
        title = viewModel.title
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) }
        )
        doneItem.accessibilityIdentifier = "consumption.done"
        navigationItem.rightBarButtonItem = doneItem
        layout()
        render()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if viewModel.input == .number { amountField.becomeFirstResponder() }
    }

    // MARK: Layout

    private func layout() {
        totalLabel.text = viewModel.detailText

        let inputView: UIView
        switch viewModel.input {
        case .stepper:
            stepper.minimumValue = viewModel.stepperMinimum
            stepper.maximumValue = viewModel.stepperMaximum
            stepper.stepValue = 1
            stepper.value = viewModel.validAmount ?? viewModel.stepperMinimum
            stepper.accessibilityIdentifier = "consumption.stepper"
            stepper.addTarget(self, action: #selector(stepperChanged), for: .valueChanged)
            stepper.setContentHuggingPriority(.required, for: .horizontal)
            stepper.setContentCompressionResistancePriority(.required, for: .horizontal)
            let row = UIStackView(arrangedSubviews: [valueLabel, stepper])
            row.alignment = .center
            row.spacing = AppTheme.Spacing.md
            inputView = row
        case .number:
            let unitLabel = UILabel()
            unitLabel.text = "\(viewModel.item.unit.displayName)  "
            unitLabel.font = AppTheme.Font.body()
            unitLabel.textColor = AppTheme.Color.textSecondary
            unitLabel.sizeToFit()
            amountField.rightView = unitLabel
            amountField.text = viewModel.amountText
            amountField.accessibilityLabel = "Amount in \(viewModel.item.unit.displayName)"
            amountField.addTarget(self, action: #selector(amountChanged), for: .editingChanged)
            amountField.translatesAutoresizingMaskIntoConstraints = false
            amountField.heightAnchor.constraint(greaterThanOrEqualToConstant: AppTheme.Metrics.formRowHeight).isActive = true
            inputView = amountField
        }

        for shortcut in viewModel.shortcuts {
            chipsStack.addArrangedSubview(makeChip(for: shortcut))
        }

        let stack = UIStackView(arrangedSubviews: [totalLabel, inputView, validationLabel, chipsStack])
        stack.axis = .vertical
        stack.spacing = AppTheme.Spacing.lg
        stack.translatesAutoresizingMaskIntoConstraints = false

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.keyboardDismissMode = .interactive
        view.addSubview(scrollView)
        scrollView.addSubview(stack)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: AppTheme.Spacing.lg),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -AppTheme.Spacing.lg),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: AppTheme.Metrics.screenMargin),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -AppTheme.Metrics.screenMargin),
        ])

        updateChipsAxis()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.updateChipsAxis()
        }
    }

    private func makeChip(for shortcut: ConsumptionAmountViewModel.Shortcut) -> UIButton {
        var configuration = UIButton.Configuration.tinted()
        configuration.title = shortcut.title
        configuration.cornerStyle = .capsule
        configuration.baseForegroundColor = AppTheme.Color.primary
        configuration.baseBackgroundColor = AppTheme.Color.primary
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = AppTheme.Font.headline()
            return outgoing
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            self?.viewModel.select(shortcut)
            self?.amountField.text = self?.viewModel.amountText
            self?.render()
        })
        button.accessibilityLabel = shortcut.accessibilityLabel
        button.accessibilityIdentifier = "consumption.shortcut.\(shortcut.title)"
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return button
    }

    /// Chips sit side by side, and stack at accessibility text sizes.
    private func updateChipsAxis() {
        chipsStack.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
    }

    // MARK: State

    private func render() {
        valueLabel.text = viewModel.amountDisplayText
        if let value = viewModel.validAmount { stepper.value = value }
        stepper.accessibilityValue = viewModel.amountDisplayText
        validationLabel.text = viewModel.validationMessage
        validationLabel.isHidden = viewModel.validationMessage == nil
        doneItem.isEnabled = viewModel.validAmount != nil
    }

    @objc private func stepperChanged() {
        viewModel.setStepperValue(stepper.value)
        render()
    }

    @objc private func amountChanged() {
        viewModel.setAmountText(amountField.text ?? "")
        render()
    }

    @objc private func doneTapped() {
        guard let amount = viewModel.validAmount else { return }
        let onDone = onDone
        dismiss(animated: true) { onDone(amount) }
    }
}
