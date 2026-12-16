import UIKit

/// The Mark as Opened sheet, shown from Item Details: how many days the
/// item lasts once opened (a stepper starting at a suggestion) and when it
/// was opened (today, or an earlier date). A live "Use by …" line shows the
/// result before the user commits with Done.
final class MarkOpenedViewController: UIViewController {

    /// What the user chose.
    struct Choice {
        let days: Int
        let openedDate: Date
    }

    private var viewModel: MarkOpenedViewModel
    private let onDone: (Choice) -> Void

    private let scrollView = UIScrollView()
    private let stepper = UIStepper()

    private let daysValueLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.title()
        label.textColor = AppTheme.Color.textPrimary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let openedLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.body()
        label.textColor = AppTheme.Color.textPrimary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private lazy var earlierDateButton: UIButton = {
        var configuration = UIButton.Configuration.tinted()
        configuration.cornerStyle = .capsule
        configuration.baseForegroundColor = AppTheme.Color.primary
        configuration.baseBackgroundColor = AppTheme.Color.primary
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            self?.toggleEarlierDate()
        })
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.accessibilityIdentifier = "opened.earlierDate"
        return button
    }()

    private let datePicker: UIDatePicker = {
        let picker = UIDatePicker()
        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .inline
        picker.tintColor = AppTheme.Color.primary
        picker.isHidden = true
        picker.accessibilityIdentifier = "opened.datePicker"
        return picker
    }()

    private let useByLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.headline()
        label.textColor = AppTheme.Color.textPrimary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    init(viewModel: MarkOpenedViewModel, onDone: @escaping (Choice) -> Void) {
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
        let done = UIBarButtonItem(
            title: viewModel.doneTitle, style: .done, target: self, action: #selector(doneTapped)
        )
        done.accessibilityIdentifier = "opened.done"
        navigationItem.rightBarButtonItem = done
        layout()
        render()
    }

    // MARK: Layout

    private func layout() {
        let daysCaption = caption("Use within")
        let afterOpening = caption("after opening")

        stepper.minimumValue = Double(viewModel.dayRange.lowerBound)
        stepper.maximumValue = Double(viewModel.dayRange.upperBound)
        stepper.stepValue = 1
        stepper.value = Double(viewModel.days)
        stepper.accessibilityIdentifier = "opened.stepper"
        stepper.addTarget(self, action: #selector(stepperChanged), for: .valueChanged)
        stepper.setContentHuggingPriority(.required, for: .horizontal)
        stepper.setContentCompressionResistancePriority(.required, for: .horizontal)

        let daysText = UIStackView(arrangedSubviews: [daysCaption, daysValueLabel, afterOpening])
        daysText.axis = .vertical
        daysText.spacing = 2
        let daysRow = UIStackView(arrangedSubviews: [daysText, stepper])
        daysRow.alignment = .center
        daysRow.spacing = AppTheme.Spacing.md

        let openedRow = UIStackView(arrangedSubviews: [openedLabel, earlierDateButton])
        openedRow.alignment = .center
        openedRow.spacing = AppTheme.Spacing.md

        datePicker.maximumDate = viewModel.latestOpenedDate
        datePicker.date = viewModel.openedDate
        datePicker.addTarget(self, action: #selector(dateChanged), for: .valueChanged)

        let reminderNote = caption("The reminder moves to match.")

        let stack = UIStackView(arrangedSubviews: [
            card([daysRow]), card([openedRow, datePicker]), useByLabel, reminderNote,
        ])
        stack.axis = .vertical
        stack.spacing = AppTheme.Spacing.lg
        stack.setCustomSpacing(AppTheme.Spacing.xs, after: useByLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        scrollView.addSubview(stack)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: AppTheme.Spacing.lg),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -AppTheme.Spacing.lg),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: AppTheme.Metrics.screenMargin),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -AppTheme.Metrics.screenMargin),
        ])
    }

    private func caption(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = AppTheme.Font.caption()
        label.textColor = AppTheme.Color.textSecondary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }

    private func card(_ views: [UIView]) -> UIView {
        let content = UIStackView(arrangedSubviews: views)
        content.axis = .vertical
        content.spacing = AppTheme.Spacing.md
        content.translatesAutoresizingMaskIntoConstraints = false
        let card = UIView()
        AppTheme.applyCardStyle(to: card)
        card.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: AppTheme.Spacing.lg),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -AppTheme.Spacing.lg),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: AppTheme.Spacing.lg),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -AppTheme.Spacing.lg),
        ])
        return card
    }

    // MARK: State

    private func render() {
        daysValueLabel.text = viewModel.daysText
        stepper.accessibilityLabel = "Use within"
        stepper.accessibilityValue = "\(viewModel.daysText) after opening"
        openedLabel.text = viewModel.openedText
        earlierDateButton.configuration?.title = datePicker.isHidden ? "Earlier Date" : "Today"
        useByLabel.text = viewModel.useByText
    }

    @objc private func stepperChanged() {
        viewModel.setDays(Int(stepper.value))
        render()
    }

    @objc private func dateChanged() {
        viewModel.setOpenedDate(datePicker.date)
        render()
    }

    /// Shows the calendar for an earlier date, or goes back to today.
    private func toggleEarlierDate() {
        if datePicker.isHidden {
            datePicker.isHidden = false
            // The calendar needs the full-height sheet.
            if let sheet = navigationController?.sheetPresentationController {
                sheet.animateChanges { sheet.selectedDetentIdentifier = .large }
            }
        } else {
            datePicker.isHidden = true
            viewModel.resetToToday()
            datePicker.date = viewModel.openedDate
        }
        render()
    }

    @objc private func doneTapped() {
        let choice = Choice(days: viewModel.days, openedDate: viewModel.openedDate)
        dismiss(animated: true) { [onDone] in onDone(choice) }
    }
}
