import Combine
import UIKit

/// The shared Add/Edit form for an `Item`, per the Build Plan's "one shared
/// view in two modes" spec. Presented modally (see `AddItemCoordinator`),
/// so it follows the standard iOS modal-form pattern — Cancel/Save in the
/// navigation bar rather than an in-content button — instead of the
/// full-screen `PrimaryButton` pattern the Auth screens use, since those
/// aren't presented as sheets.
///
/// Fields: name, category (free text with a preset-category picker),
/// quantity + unit, purchase date, expiry date (required; can't be in the
/// past for a new item), an optional note, and the reminder lead time.
/// A photo well sits above the fields: the user can take or choose their
/// own photo (the coordinator presents the camera/library), or keep the
/// automatic catalog picture, which it previews live as Name changes.
final class ItemEditorViewController: UIViewController {

    private static let reminderOptions = [0, 1, 3, 7, 14, 30]
    /// Index of the Custom segment (always one past the last preset).
    private static var customSegmentIndex: Int { reminderOptions.count }

    private let viewModel: ItemEditorViewModel
    private var cancellables = Set<AnyCancellable>()
    private let feedbackGenerator = UINotificationFeedbackGenerator()
    private var keyboardHelper: KeyboardAvoidingScrollHelper?
    /// One-shot: auto-focus Name only on the first appearance, not when
    /// coming back from a pushed screen (e.g. the category picker).
    private var hasAutoFocused = false
    /// Set when Return on Name opened the category picker: on coming back,
    /// keyboard focus continues to Quantity (picked) or Name (backed out).
    private var isCategoryPickerFromKeyboard = false
    private var didChooseCategoryInPicker = false
    /// Stepper value before the latest tap, to tell + from −.
    private var lastStepperValue: Double = 1

    private var selectedUnit: Item.Unit

    // Label scan (Add mode): the button and footer, the date chips, and the
    // rows a scan can fill (tinted for a moment when it does).
    private let labelScanControl = LabelScanControl()
    private let expiryChoiceView = ExpiryDateChoiceView()
    private var scanRows: [ScanField: UIView] = [:]
    /// Days value stored when the Custom segment is active.
    private var customReminderDays = 2
    /// The last-selected preset index, so Cancel on the custom alert reverts gracefully.
    private var previousSegmentIndex = 3  // 7d default

    /// Shown beneath the segmented control only while Custom is active,
    /// so the user always sees the exact custom value in plain language.
    private let customValueLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.caption()
        label.textColor = AppTheme.Color.primary
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        label.isHidden = true
        return label
    }()

    /// Shown beneath the control whenever one or more presets are disabled
    /// because they'd fire before the purchase date — explains why those
    /// options are greyed out.
    private let reminderWarningLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.caption()
        label.textColor = AppTheme.Color.textSecondary
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        label.text = "Reminders can't be set before the purchase date."
        label.accessibilityIdentifier = "reminder-warning-label"
        label.isHidden = true
        return label
    }()

    // MARK: Views

    private let scrollView = UIScrollView()
    private let photoWell = ItemPhotoWellView()
    /// The in-flight automatic-picture lookup for the preview; replaced on
    /// each Name change so a slow, stale result never wins.
    private var photoPreviewTask: Task<Void, Never>?
    /// Waits out typing pauses before refreshing the batch hint.
    private var batchHintTask: Task<Void, Never>?
    /// VoiceOver hears the hint the first time it appears, not on every
    /// keystroke that changes the count or date.
    private var hasAnnouncedBatchHint = false
    private let contentView = UIView()

    private let nameField: UITextField = {
        let field = ItemEditorViewController.makeFormTextField(placeholder: "Item Name")
        field.autocapitalizationType = .words
        field.textContentType = .none
        field.accessibilityIdentifier = "item-name-field"
        field.accessibilityLabel = "Item Name"
        field.returnKeyType = .next
        return field
    }()

    /// Opens the searchable category picker (pushed by the coordinator).
    private let categoryRow = CategoryRowControl()
    /// The chosen category; the row only displays it.
    private var selectedCategory = ""

    private let quantityField: UITextField = {
        let field = ItemEditorViewController.makeFormTextField(placeholder: "Quantity")
        field.keyboardType = .decimalPad
        field.clearButtonMode = .never
        field.text = "1"
        field.accessibilityIdentifier = "item-quantity-field"
        field.accessibilityLabel = "Quantity"
        return field
    }()

    private let quantityStepper: UIStepper = {
        let stepper = UIStepper()
        stepper.minimumValue = ItemEditorViewModel.quantityStepperRange.lowerBound
        stepper.maximumValue = ItemEditorViewModel.quantityStepperRange.upperBound
        stepper.stepValue = 1
        stepper.accessibilityIdentifier = "item-quantity-stepper"
        stepper.accessibilityLabel = "Quantity"
        return stepper
    }()

    private lazy var unitButton: UIButton = {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "chevron.up.chevron.down")
        configuration.imagePlacement = .trailing
        configuration.imagePadding = 6
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = AppTheme.Font.body()
            return outgoing
        }
        configuration.baseForegroundColor = AppTheme.Color.primary
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 0)
        let button = UIButton(configuration: configuration)
        button.showsMenuAsPrimaryAction = true
        button.accessibilityLabel = "Unit"
        return button
    }()

    private let purchaseDatePicker: UIDatePicker = {
        let picker = UIDatePicker()
        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .compact
        return picker
    }()

    private let expiryDatePicker: UIDatePicker = {
        let picker = UIDatePicker()
        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .compact
        return picker
    }()

    private lazy var reminderControl: ReselectableSegmentedControl = {
        // VoiceOver reads a segment title's own accessibilityLabel, so "3d"
        // is spoken as "3 days before" rather than "3 d".
        var titles: [NSString] = ItemEditorViewController.reminderOptions.map { days in
            guard days > 0 else {
                let title = "On day" as NSString
                title.accessibilityLabel = "On the expiry day"
                return title
            }
            let title = "\(days)d" as NSString
            title.accessibilityLabel = days == 1 ? "1 day before" : "\(days) days before"
            return title
        }
        titles.append("Custom")
        let control = ReselectableSegmentedControl(items: titles)
        // Short "1d"…"30d" segments give their spare width to "On day" and
        // "Custom", so seven segments fit a 375pt-wide iPhone.
        control.apportionsSegmentWidthsByContent = true
        // 7 segments need a tighter font than body text: it scales with
        // Dynamic Type but is capped at 12pt, past which the labels no
        // longer fit.
        control.scalesTitleFont(textStyle: .caption1, pointSize: 11, maximumPointSize: 12)
        return control
    }()

    private let noteField: UITextField = {
        let field = ItemEditorViewController.makeFormTextField(placeholder: "Note (optional)")
        field.autocapitalizationType = .sentences
        field.returnKeyType = .done
        field.accessibilityIdentifier = "item-note-field"
        field.accessibilityLabel = "Note"
        return field
    }()

    // "Already opened?" (Add only): off by default; on reveals the opened
    // date and how many days the item lasts once opened.
    private let alreadyOpenedSwitch: UISwitch = {
        let toggle = UISwitch()
        toggle.onTintColor = AppTheme.Color.primary
        toggle.accessibilityIdentifier = "editor.alreadyOpened"
        return toggle
    }()

    private let openedDatePicker: UIDatePicker = {
        let picker = UIDatePicker()
        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .compact
        picker.maximumDate = Date()
        picker.accessibilityIdentifier = "editor.openedDate"
        return picker
    }()

    private let openedDaysStepper: UIStepper = {
        let stepper = UIStepper()
        stepper.minimumValue = Double(OpenedShelfLife.range.lowerBound)
        stepper.maximumValue = Double(OpenedShelfLife.range.upperBound)
        stepper.accessibilityLabel = "Use within"
        stepper.accessibilityIdentifier = "editor.openedDays"
        return stepper
    }()

    private let openedDaysLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.body()
        label.textColor = AppTheme.Color.textPrimary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let openedDetails: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.isHidden = true
        return stack
    }()

    private let nameErrorLabel = ItemEditorViewController.makeErrorLabel()
    /// "You have 2 Milk · next Dec 18" under Name in Add mode, so a second
    /// purchase is a deliberate new batch. Read-only: tapping does nothing.
    private let batchHintLabel: UILabel = {
        let label = UILabel()
        label.font = AppTheme.Font.caption()
        label.textColor = AppTheme.Color.textSecondary
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        label.accessibilityIdentifier = "item-batch-hint"
        label.isHidden = true
        return label
    }()
    private let categoryErrorLabel = ItemEditorViewController.makeErrorLabel()
    private let quantityErrorLabel = ItemEditorViewController.makeErrorLabel()

    private lazy var saveBarButtonItem = UIBarButtonItem(
        title: viewModel.saveButtonTitle, style: .done, target: self, action: #selector(saveTapped)
    )
    private lazy var loadingBarButtonItem: UIBarButtonItem = {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.startAnimating()
        return UIBarButtonItem(customView: indicator)
    }()

    init(viewModel: ItemEditorViewModel) {
        self.viewModel = viewModel
        self.selectedUnit = viewModel.initialUnit
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = viewModel.navigationTitle
        view.backgroundColor = AppTheme.Color.groupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped)
        )
        navigationItem.rightBarButtonItem = saveBarButtonItem

        populateInitialValues()
        layout()
        bindActions()
        bindViewModel()
        keyboardHelper = KeyboardAvoidingScrollHelper(scrollView: scrollView, hostView: view)

        [nameField, quantityField, noteField].forEach { $0.delegate = self }
        quantityField.inputAccessoryView = makeNextToolbar()
        updateUnitButton()
        syncStepperToQuantityText()
        updateSaveButtonEnabled()
        updateReminderAvailability()

        Task { [weak self] in
            await self?.viewModel.loadExistingItems()
            self?.refreshBatchHint()
        }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // viewIsAppearing (not viewDidLoad/viewWillAppear): the view is in
        // the window by now, so becomeFirstResponder sticks and the keyboard
        // slides up together with the sheet.
        guard !hasAutoFocused else { return }
        hasAutoFocused = true
        if viewModel.shouldAutoFocusName {
            nameField.becomeFirstResponder()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Back from a picker opened by Return on Name (after the pop has
        // finished, so the keyboard doesn't fight the transition).
        guard isCategoryPickerFromKeyboard else { return }
        isCategoryPickerFromKeyboard = false
        focus(didChooseCategoryInPicker ? FormInput.category.next ?? .name : .name)
    }

    private func populateInitialValues() {
        nameField.text = viewModel.initialName
        selectedCategory = viewModel.initialCategory
        categoryRow.category = selectedCategory
        quantityField.text = ItemEditorViewController.quantityText(for: viewModel.initialQuantity)
        purchaseDatePicker.date = viewModel.initialPurchaseDate
        expiryDatePicker.date = viewModel.initialExpiryDate
        expiryDatePicker.minimumDate = viewModel.minimumExpiryDate
        noteField.text = viewModel.initialNote

        if let index = ItemEditorViewController.reminderOptions.firstIndex(of: viewModel.initialReminderDaysBefore) {
            reminderControl.selectedSegmentIndex = index
            previousSegmentIndex = index
        } else {
            // Value is non-standard (e.g. edited from a custom entry) — restore Custom segment.
            customReminderDays = viewModel.initialReminderDaysBefore
            reminderControl.selectedSegmentIndex = ItemEditorViewController.customSegmentIndex
            updateCustomValueLabel()
        }
    }

    // MARK: Layout

    /// Inset-grouped form, built from plain stack views: each section is a
    /// caption header above a rounded card of rows, separated by inset
    /// hairlines — the look of Settings/Reminders forms without moving the
    /// whole screen onto a table/collection view.
    private func layout() {
        let quantityRow = UIStackView(arrangedSubviews: [quantityField, unitButton, quantityStepper])
        quantityRow.axis = .horizontal
        quantityRow.alignment = .center
        quantityRow.spacing = AppTheme.Spacing.sm
        unitButton.setContentHuggingPriority(.required, for: .horizontal)
        unitButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        quantityStepper.setContentHuggingPriority(.required, for: .horizontal)
        quantityStepper.setContentCompressionResistancePriority(.required, for: .horizontal)

        // The 7-segment control gets almost the full card width (it's
        // tight on a 375pt phone); its captions line up with other rows.
        let reminderCaptions = UIStackView(arrangedSubviews: [customValueLabel, reminderWarningLabel])
        reminderCaptions.axis = .vertical
        reminderCaptions.spacing = AppTheme.Spacing.xs
        let reminderStack = UIStackView(arrangedSubviews: [
            reminderControl,
            Self.inset(reminderCaptions, horizontal: AppTheme.Spacing.lg - AppTheme.Spacing.xs),
        ])
        reminderStack.axis = .vertical
        reminderStack.spacing = AppTheme.Spacing.sm

        let photoHeader = UIView()
        photoWell.translatesAutoresizingMaskIntoConstraints = false
        photoHeader.addSubview(photoWell)
        NSLayoutConstraint.activate([
            photoWell.topAnchor.constraint(equalTo: photoHeader.topAnchor),
            photoWell.bottomAnchor.constraint(equalTo: photoHeader.bottomAnchor),
            photoWell.centerXAnchor.constraint(equalTo: photoHeader.centerXAnchor),
            photoWell.leadingAnchor.constraint(greaterThanOrEqualTo: photoHeader.leadingAnchor),
        ])

        let nameRow = makeRow(nameField, fillsHeight: true)
        let categoryRowView = makeRow(categoryRow, fillsHeight: true, horizontalInset: 0)
        let amountRow = makeRow(quantityRow)
        let expiryRow = makeRow(makeLabeledRow("Expires On", control: expiryDatePicker))
        scanRows = [.name: nameRow, .category: categoryRowView, .size: amountRow, .expiry: expiryRow]

        let contentStack = UIStackView(arrangedSubviews: [
            photoHeader,
            makeSection(
                header: "Item",
                rows: [nameRow, categoryRowView],
                footer: [batchHintLabel, nameErrorLabel, categoryErrorLabel]
            ),
            makeSection(header: "Amount", rows: [amountRow], footer: [quantityErrorLabel]),
            makeSection(header: "Dates", rows: [
                makeRow(makeLabeledRow("Purchased On", control: purchaseDatePicker)),
                expiryRow,
            ], footer: viewModel.showsLabelScan ? [expiryChoiceView] : []),
            makeSection(
                header: "Remind Me Before",
                rows: [makeRow(reminderStack, verticalInset: AppTheme.Spacing.md, horizontalInset: AppTheme.Spacing.xs)]
            ),
            makeSection(header: "Note", rows: [makeRow(noteField, fillsHeight: true)]),
        ])
        if viewModel.showsAlreadyOpenedOption {
            contentStack.addArrangedSubview(makeAlreadyOpenedSection())
        }
        contentStack.axis = .vertical
        contentStack.spacing = AppTheme.Spacing.xxl
        if viewModel.showsLabelScan {
            // Under the photo well: the well means "item picture", this
            // means "read the text on the pack".
            contentStack.insertArrangedSubview(labelScanControl, at: 1)
            contentStack.setCustomSpacing(AppTheme.Spacing.lg, after: photoHeader)
        }
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.keyboardDismissMode = .interactive
        scrollView.alwaysBounceVertical = true
        contentView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(scrollView)
        scrollView.addSubview(contentView)
        contentView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            contentView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            contentView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),

            contentStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: AppTheme.Spacing.xl),
            contentStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -AppTheme.Spacing.xxl),
            contentStack.leadingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.leadingAnchor, constant: AppTheme.Metrics.screenMargin),
            contentStack.trailingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.trailingAnchor, constant: -AppTheme.Metrics.screenMargin),
        ])

        [nameErrorLabel, categoryErrorLabel, quantityErrorLabel].forEach { $0.isHidden = true }
    }

    /// One card: the switch row, and under it (only while on) the opened
    /// date and "Use within N days" rows.
    private func makeAlreadyOpenedSection() -> UIView {
        let switchRow = makeRow(makeLabeledRow("Already Opened?", control: alreadyOpenedSwitch))

        openedDaysStepper.setContentHuggingPriority(.required, for: .horizontal)
        openedDaysStepper.setContentCompressionResistancePriority(.required, for: .horizontal)
        let daysRow = AdaptiveRowStack(arrangedSubviews: [openedDaysLabel, openedDaysStepper])
        daysRow.spacing = AppTheme.Spacing.md

        [Self.makeSeparator(), makeRow(makeLabeledRow("Opened On", control: openedDatePicker)),
         Self.makeSeparator(), makeRow(daysRow)].forEach(openedDetails.addArrangedSubview)

        let card = UIStackView(arrangedSubviews: [switchRow, openedDetails])
        card.axis = .vertical
        let footer = UILabel()
        footer.text = "The reminder uses whichever comes first: the printed date or the opened date plus these days."
        footer.font = AppTheme.Font.caption()
        footer.textColor = AppTheme.Color.textSecondary
        footer.adjustsFontForContentSizeCategory = true
        footer.numberOfLines = 0
        return makeSection(header: "Opened", rows: [card], footer: [footer])
    }

    @objc private func alreadyOpenedChanged() {
        if alreadyOpenedSwitch.isOn {
            // Suggest from what's typed so far (remembered, catalog, category).
            openedDaysStepper.value = Double(viewModel.suggestedOpenedDays(
                name: nameField.text ?? "", category: selectedCategory
            ))
            openedDatePicker.date = Date()
            updateOpenedDaysLabel()
        }
        UIView.animate(withDuration: 0.25) {
            self.openedDetails.isHidden = !self.alreadyOpenedSwitch.isOn
            self.openedDetails.alpha = self.alreadyOpenedSwitch.isOn ? 1 : 0
        }
    }

    @objc private func updateOpenedDaysLabel() {
        let days = Int(openedDaysStepper.value)
        let text = days == 1 ? "Use within 1 day" : "Use within \(days) days"
        openedDaysLabel.text = text
        openedDaysStepper.accessibilityValue = days == 1 ? "1 day" : "\(days) days"
    }

    /// Caption header, a rounded card holding `rows` (hairlines between
    /// them), then optional footer views (inline errors) under the card.
    private func makeSection(header: String, rows: [UIView], footer: [UIView] = []) -> UIView {
        let headerLabel = UILabel()
        headerLabel.text = header
        headerLabel.font = AppTheme.Font.caption()
        headerLabel.textColor = AppTheme.Color.textSecondary
        headerLabel.adjustsFontForContentSizeCategory = true
        headerLabel.numberOfLines = 0
        headerLabel.accessibilityTraits = .header
        let headerContainer = Self.inset(headerLabel, horizontal: AppTheme.Spacing.lg)

        let cardStack = UIStackView()
        cardStack.axis = .vertical
        for (index, row) in rows.enumerated() {
            if index > 0 { cardStack.addArrangedSubview(Self.makeSeparator()) }
            cardStack.addArrangedSubview(row)
        }
        cardStack.backgroundColor = AppTheme.Color.groupedCardBackground
        cardStack.layer.cornerRadius = AppTheme.Metrics.cardCornerRadius
        cardStack.layer.cornerCurve = .continuous
        cardStack.clipsToBounds = true

        let section = UIStackView(arrangedSubviews: [headerContainer, cardStack])
        section.axis = .vertical
        section.spacing = AppTheme.Spacing.sm
        if !footer.isEmpty {
            let footerStack = UIStackView(arrangedSubviews: footer)
            footerStack.axis = .vertical
            footerStack.spacing = AppTheme.Spacing.xs
            section.addArrangedSubview(Self.inset(footerStack, horizontal: AppTheme.Spacing.lg))
        }
        return section
    }

    /// One card row: `content` inset by the row padding, at least 52pt tall
    /// (comfortably over the 44pt touch-target minimum). Text fields pass
    /// `fillsHeight` so the whole row — not just the text's line — is
    /// tappable.
    private func makeRow(
        _ content: UIView,
        fillsHeight: Bool = false,
        verticalInset: CGFloat = AppTheme.Spacing.sm,
        horizontalInset: CGFloat = AppTheme.Spacing.lg
    ) -> UIView {
        let row = UIView()
        content.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(content)

        var constraints = [
            content.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: horizontalInset),
            content.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -horizontalInset),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: AppTheme.Metrics.formRowHeight),
        ]
        if fillsHeight {
            constraints += [
                content.topAnchor.constraint(equalTo: row.topAnchor),
                content.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            ]
        } else {
            // Hug the content (plus insets) but never drop below the
            // minimum row height; centre it when the minimum wins.
            let hug = row.heightAnchor.constraint(equalToConstant: 0)
            hug.priority = .fittingSizeLevel
            constraints += [
                hug,
                content.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                content.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: verticalInset),
                content.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -verticalInset),
            ]
        }
        NSLayoutConstraint.activate(constraints)
        return row
    }

    /// "Label ……… control" row content, e.g. a title with a trailing
    /// compact date picker.
    private func makeLabeledRow(_ title: String, control: UIView) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = AppTheme.Font.body()
        label.textColor = AppTheme.Color.textPrimary
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        // The caption names the control for VoiceOver ("Already Opened?,
        // switch") and isn't read again on its own. A compact date picker
        // keeps its own inner "Date Picker" button, so there the caption
        // stays readable just before it.
        control.accessibilityLabel = title
        label.isAccessibilityElement = control is UIDatePicker
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)

        let stack = AdaptiveRowStack(arrangedSubviews: [label, control])
        stack.spacing = AppTheme.Spacing.md
        return stack
    }

    private static func makeFormTextField(placeholder: String) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.font = AppTheme.Font.body()
        field.adjustsFontForContentSizeCategory = true
        field.textColor = AppTheme.Color.textPrimary
        field.borderStyle = .none
        field.clearButtonMode = .whileEditing
        return field
    }

    /// Hairline between rows, inset from the leading edge like a grouped
    /// table's separator.
    private static func makeSeparator() -> UIView {
        let line = UIView()
        line.backgroundColor = AppTheme.Color.separator
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: AppTheme.Metrics.hairline).isActive = true
        return inset(line, horizontal: AppTheme.Spacing.lg, trailing: 0)
    }

    private static func inset(_ view: UIView, horizontal: CGFloat, trailing: CGFloat? = nil) -> UIView {
        let container = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: horizontal),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -(trailing ?? horizontal)),
        ])
        return container
    }

    private static func makeErrorLabel() -> UILabel {
        let label = UILabel()
        label.textColor = AppTheme.Color.expired
        label.font = AppTheme.Font.caption()
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }

    private static func quantityText(for value: Double) -> String {
        ItemFormChanges.quantityText(for: value)
    }

    // MARK: Actions

    private func bindActions() {
        categoryRow.addTarget(self, action: #selector(categoryRowTapped), for: .touchUpInside)
        quantityStepper.addTarget(self, action: #selector(quantityStepperChanged), for: .valueChanged)
        quantityField.addTarget(self, action: #selector(syncStepperToQuantityText), for: .editingChanged)
        nameField.addTarget(self, action: #selector(refreshPhotoWell), for: .editingChanged)
        nameField.addTarget(self, action: #selector(nameChanged), for: .editingChanged)
        reminderControl.addTarget(self, action: #selector(reminderSegmentChanged), for: .valueChanged)
        // Re-tapping the already-selected Custom segment reopens the editor —
        // stock .valueChanged doesn't fire when the selection doesn't change.
        reminderControl.onSegmentReselected = { [weak self] index in
            guard let self, index == ItemEditorViewController.customSegmentIndex else { return }
            presentCustomReminderAlert()
        }
        expiryDatePicker.addTarget(self, action: #selector(formValuesChanged), for: .valueChanged)
        expiryDatePicker.addTarget(self, action: #selector(reminderBoundsChanged), for: .valueChanged)
        purchaseDatePicker.addTarget(self, action: #selector(reminderBoundsChanged), for: .valueChanged)
        [nameField, quantityField].forEach {
            $0.addTarget(self, action: #selector(formValuesChanged), for: .editingChanged)
        }
        alreadyOpenedSwitch.addTarget(self, action: #selector(alreadyOpenedChanged), for: .valueChanged)
        openedDaysStepper.addTarget(self, action: #selector(updateOpenedDaysLabel), for: .valueChanged)

        // What the user changes is theirs: a later scan won't replace it.
        nameField.addAction(UIAction { [weak self] _ in self?.viewModel.fieldEdited(.name) }, for: .editingChanged)
        quantityField.addAction(UIAction { [weak self] _ in self?.viewModel.fieldEdited(.size) }, for: .editingChanged)
        quantityStepper.addAction(UIAction { [weak self] _ in self?.viewModel.fieldEdited(.size) }, for: .valueChanged)
        expiryDatePicker.addAction(UIAction { [weak self] _ in self?.viewModel.fieldEdited(.expiry) }, for: .valueChanged)
        bindLabelScan()
    }

    private func bindViewModel() {
        viewModel.$isLoading
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isLoading in
                guard let self else { return }
                self.navigationItem.rightBarButtonItem = isLoading ? self.loadingBarButtonItem : self.saveBarButtonItem
                self.navigationItem.leftBarButtonItem?.isEnabled = !isLoading
                if !isLoading { self.updateSaveButtonEnabled() }
                [self.nameField, self.quantityField, self.noteField].forEach { $0.isEnabled = !isLoading }
                self.labelScanControl.isEnabled = !isLoading
                [self.photoWell, self.categoryRow, self.unitButton, self.quantityStepper, self.purchaseDatePicker, self.expiryDatePicker, self.reminderControl]
                    .forEach { $0.isEnabled = !isLoading }
            }
            .store(in: &cancellables)

        viewModel.$userPhotoData
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshPhotoWell() }
            .store(in: &cancellables)

        viewModel.$errorMessage
            .receive(on: DispatchQueue.main)
            .compactMap { $0 }
            .sink { [weak self] message in
                self?.feedbackGenerator.notificationOccurred(.error)
                self?.presentError(message)
            }
            .store(in: &cancellables)
    }

    private func presentError(_ message: String) {
        let alert = UIAlertController(title: "Couldn't Save", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    @objc private func cancelTapped() {
        viewModel.cancelLabelScan()
        viewModel.onCancel?()
    }

    @objc private func formValuesChanged() {
        updateSaveButtonEnabled()
    }

    private func updateSaveButtonEnabled() {
        let validation = currentValidation()
        saveBarButtonItem.isEnabled = validation.isValid
    }

    private func currentValidation() -> ItemFormValidation {
        viewModel.validate(
            name: nameField.text ?? "",
            category: selectedCategory,
            quantityText: quantityField.text ?? "",
            expiryDate: expiryDatePicker.date
        )
    }

    @objc private func saveTapped() {
        view.endEditing(true)
        let validation = currentValidation()
        showFieldErrors(validation)
        guard validation.isValid else {
            feedbackGenerator.notificationOccurred(.error)
            return
        }

        feedbackGenerator.prepare()
        let selectedIndex = reminderControl.selectedSegmentIndex
        let reminderDays: Int
        if selectedIndex == ItemEditorViewController.customSegmentIndex {
            reminderDays = customReminderDays
        } else if ItemEditorViewController.reminderOptions.indices.contains(selectedIndex) {
            reminderDays = ItemEditorViewController.reminderOptions[selectedIndex]
        } else {
            // No segment selected (e.g. the previously-selected preset was
            // disabled because it'd fire before the purchase date) — fall back
            // to "on the expiry day" rather than force-indexing with -1.
            reminderDays = 0
        }
        viewModel.requestSave(
            name: nameField.text ?? "",
            category: selectedCategory,
            quantity: Double(quantityField.text ?? "") ?? 1,
            unit: selectedUnit,
            purchaseDate: purchaseDatePicker.date,
            expiryDate: expiryDatePicker.date,
            note: noteField.text ?? "",
            reminderDaysBefore: reminderDays,
            opened: viewModel.showsAlreadyOpenedOption && alreadyOpenedSwitch.isOn
                ? .init(openedAt: openedDatePicker.date, days: Int(openedDaysStepper.value))
                : nil
        )
    }

    private func showFieldErrors(_ validation: ItemFormValidation) {
        nameErrorLabel.text = validation.nameError
        nameErrorLabel.isHidden = validation.nameError == nil
        categoryErrorLabel.text = validation.categoryError
        categoryErrorLabel.isHidden = validation.categoryError == nil
        quantityErrorLabel.text = validation.quantityError
        quantityErrorLabel.isHidden = validation.quantityError == nil
    }

    // MARK: Label scan

    private func bindLabelScan() {
        guard viewModel.showsLabelScan else { return }
        viewModel.currentFormValues = { [weak self] in
            guard let self else { return nil }
            return ItemFormSnapshot(
                name: nameField.text ?? "",
                category: selectedCategory,
                quantityText: quantityField.text ?? "",
                unit: selectedUnit,
                expiryDate: expiryDatePicker.date
            )
        }
        viewModel.onFormChanges = { [weak self] changes, reason in
            self?.apply(changes, reason: reason)
        }
        labelScanControl.onScan = { [weak self] in
            self?.view.endEditing(true)
            self?.viewModel.scanLabel(from: .liveCamera)
        }
        labelScanControl.onUndo = { [weak self] in
            self?.viewModel.undoLastScan()
        }
        if !viewModel.offersLiveLabelScanner {
            labelScanControl.menu = makeLabelScanMenu()
        }
        expiryChoiceView.onSelect = { [weak self] date in
            self?.viewModel.chooseExpiry(date)
        }

        viewModel.$scanState
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshLabelScan(announce: true) }
            .store(in: &cancellables)
        viewModel.$scannedFields
            .receive(on: DispatchQueue.main)
            .sink { [weak self] fields in
                self?.refreshLabelScan(announce: false)
                self?.updateScanHints(fields)
            }
            .store(in: &cancellables)
        viewModel.$expiryChoice
            .receive(on: DispatchQueue.main)
            .sink { [weak self] choice in self?.expiryChoiceView.show(choice) }
            .store(in: &cancellables)
    }

    /// Where there's no live scanner (Simulator, older phones): one photo.
    private func makeLabelScanMenu() -> UIMenu {
        var actions: [UIAction] = []
        if ItemPhotoPicker.isCameraAvailable {
            actions.append(UIAction(title: "Take Photo", image: UIImage(systemName: "camera")) { [weak self] _ in
                self?.view.endEditing(true)
                self?.viewModel.scanLabel(from: .camera)
            })
        }
        actions.append(UIAction(title: "Choose from Library", image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in
            self?.view.endEditing(true)
            self?.viewModel.scanLabel(from: .library)
        })
        return UIMenu(children: actions)
    }

    private func refreshLabelScan(announce: Bool) {
        let message = viewModel.scanMessage()
        labelScanControl.update(
            isReading: viewModel.scanState == .reading,
            message: message,
            canUndo: viewModel.canUndoScan
        )
        if announce, let message {
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }

    /// Puts scanned (or restored) values into the form, then updates
    /// everything that follows them as if the user had typed: the batch
    /// hint, the automatic picture, Save, and the reminder bounds.
    private func apply(_ changes: ItemFormChanges, reason: FormChangeReason) {
        if let name = changes.name {
            nameField.text = name
            nameErrorLabel.isHidden = true
        }
        if let category = changes.category {
            showCategory(category)
        }
        if let quantityText = changes.quantityText {
            quantityField.text = quantityText
            syncStepperToQuantityText()
            quantityErrorLabel.isHidden = true
        }
        if let unit = changes.unit {
            selectedUnit = unit
            updateUnitButton()
        }
        if let expiryDate = changes.expiryDate {
            expiryDatePicker.setDate(expiryDate, animated: reason == .expiryChoice)
        }
        if changes.name != nil {
            nameChanged()
            refreshPhotoWell()
        }
        formValuesChanged()
        updateReminderAvailability()

        guard reason == .scan else { return }
        feedbackGenerator.notificationOccurred(.success)
        highlightRows(changes.fields)
    }

    /// A pale green tint on the rows a scan filled, fading after a moment,
    /// so the user sees what to check.
    private func highlightRows(_ fields: Set<ScanField>) {
        let rows = fields.compactMap { scanRows[$0] }
        rows.forEach { $0.backgroundColor = AppTheme.Color.goodSoft }
        UIView.animate(withDuration: 0.6, delay: 2, options: [.allowUserInteraction, .beginFromCurrentState]) {
            rows.forEach { $0.backgroundColor = .clear }
        }
    }

    private func updateScanHints(_ scanned: Set<ScanField>) {
        let hint = "Filled from scan."
        nameField.accessibilityHint = scanned.contains(.name) ? hint : nil
        quantityField.accessibilityHint = scanned.contains(.size) ? hint : nil
        unitButton.accessibilityHint = scanned.contains(.size) ? hint : nil
        expiryDatePicker.accessibilityHint = scanned.contains(.expiry) ? hint : nil
        categoryRow.isFromScan = scanned.contains(.category)
    }

    // MARK: Batch hint

    /// Refreshes the hint once typing pauses for 300 ms, so it doesn't
    /// flicker through "Mi", "Mil", "Milk".
    @objc private func nameChanged() {
        batchHintTask?.cancel()
        batchHintTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.refreshBatchHint()
        }
    }

    private func refreshBatchHint() {
        let hint = viewModel.batchHint(forName: nameField.text ?? "")
        let wasHidden = batchHintLabel.isHidden
        batchHintLabel.text = hint
        batchHintLabel.isHidden = hint == nil
        guard let hint, wasHidden, !hasAnnouncedBatchHint else { return }
        hasAnnouncedBatchHint = true
        UIAccessibility.post(notification: .announcement, argument: hint)
    }

    // MARK: Photo

    /// Shows the user's photo if there is one, else previews the automatic
    /// picture for the name as typed (the same rule save uses), and
    /// rebuilds the menu so Remove Photo only appears for a user photo.
    @objc private func refreshPhotoWell() {
        photoWell.menu = makePhotoMenu()
        photoPreviewTask?.cancel()
        if let userPhoto = viewModel.userPhotoData {
            photoWell.setContent(.userPhoto(userPhoto))
            return
        }
        let name = nameField.text ?? ""
        photoPreviewTask = Task { [weak self] in
            guard let self else { return }
            let automatic = await viewModel.automaticPhotoData(forName: name)
            guard !Task.isCancelled, viewModel.userPhotoData == nil else { return }
            photoWell.setContent(automatic.map { .automatic($0) } ?? .empty)
        }
    }

    private func makePhotoMenu() -> UIMenu {
        var choose: [UIMenuElement] = []
        if ItemPhotoPicker.isCameraAvailable {
            choose.append(UIAction(title: "Take Photo", image: UIImage(systemName: "camera")) { [weak self] _ in
                self?.view.endEditing(true)
                self?.viewModel.choosePhoto(from: .camera)
            })
        }
        choose.append(UIAction(title: "Choose from Library", image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in
            self?.view.endEditing(true)
            self?.viewModel.choosePhoto(from: .library)
        })
        guard viewModel.canRemovePhoto else { return UIMenu(children: choose) }
        let remove = UIAction(title: "Remove Photo", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
            self?.viewModel.removeUserPhoto()
        }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: choose),
            UIMenu(options: .displayInline, children: [remove]),
        ])
    }

    // MARK: Quantity stepper

    /// The stepper's own value only tells us the direction of the tap; the
    /// new quantity comes from the text, so fractions survive (2.5 → 3.5).
    @objc private func quantityStepperChanged() {
        let direction = quantityStepper.value > lastStepperValue ? 1 : -1
        let quantity = viewModel.steppedQuantity(fromText: quantityField.text ?? "", direction: direction)
        quantityField.text = Self.quantityText(for: quantity)
        syncStepperToQuantityText()
        quantityErrorLabel.isHidden = true
        formValuesChanged()
    }

    /// Keeps the stepper's value (and so its −/+ enabled states at the
    /// range ends) in step with whatever is typed in the field.
    @objc private func syncStepperToQuantityText() {
        let range = ItemEditorViewModel.quantityStepperRange
        let typed = Double(quantityField.text ?? "") ?? range.lowerBound
        quantityStepper.value = min(range.upperBound, max(range.lowerBound, typed))
        lastStepperValue = quantityStepper.value
    }

    // MARK: Unit picker

    private func updateUnitButton() {
        unitButton.configuration?.title = selectedUnit.displayName
        unitButton.accessibilityValue = selectedUnit.displayName
        unitButton.menu = UIMenu(children: Item.Unit.allCases.map { unit in
            UIAction(title: unit.displayName, state: unit == selectedUnit ? .on : .off) { [weak self] _ in
                self?.selectedUnit = unit
                self?.updateUnitButton()
                self?.viewModel.fieldEdited(.size)
            }
        })
    }

    // MARK: Category picker

    @objc private func categoryRowTapped() {
        openCategoryPicker(fromKeyboard: false)
    }

    private func openCategoryPicker(fromKeyboard: Bool) {
        view.endEditing(true)
        isCategoryPickerFromKeyboard = fromKeyboard
        didChooseCategoryInPicker = false
        viewModel.onChooseCategory?(selectedCategory, fromKeyboard)
    }

    /// Called by the coordinator once the user picks (or creates) a
    /// category in the picker.
    func setCategory(_ category: String) {
        showCategory(category)
        didChooseCategoryInPicker = true
        viewModel.fieldEdited(.category)
    }

    private func showCategory(_ category: String) {
        selectedCategory = category
        categoryRow.category = category
        categoryErrorLabel.isHidden = true
        updateSaveButtonEnabled()
    }

    // MARK: Keyboard order

    /// The keyboard path through the form, in order: Return/Next moves to
    /// the following case. Dates and Reminder are tap controls, so they're
    /// not on it. Category's text input is the picker's search field.
    private enum FormInput: CaseIterable {
        case name, category, quantity, note

        var next: FormInput? {
            let all = Self.allCases
            guard let index = all.firstIndex(of: self), index + 1 < all.count else { return nil }
            return all[index + 1]
        }
    }

    private func formInput(for textField: UITextField) -> FormInput? {
        switch textField {
        case nameField: .name
        case quantityField: .quantity
        case noteField: .note
        default: nil
        }
    }

    private func focus(_ input: FormInput) {
        switch input {
        case .name: nameField.becomeFirstResponder()
        case .category: openCategoryPicker(fromKeyboard: true)
        case .quantity: quantityField.becomeFirstResponder()
        case .note: noteField.becomeFirstResponder()
        }
    }

    /// The decimal pad has no Return key; this toolbar supplies "Next".
    private func makeNextToolbar() -> UIToolbar {
        let toolbar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        let next = UIBarButtonItem(title: "Next", style: .done, target: self, action: #selector(quantityNextTapped))
        next.accessibilityIdentifier = "item-quantity-next"
        toolbar.items = [UIBarButtonItem(systemItem: .flexibleSpace), next]
        toolbar.sizeToFit()
        return toolbar
    }

    @objc private func quantityNextTapped() {
        _ = textFieldShouldReturn(quantityField)
    }

    // MARK: Reminder bounds

    private var maxReminderDays: Int {
        viewModel.maxReminderDaysBefore(purchaseDate: purchaseDatePicker.date, expiryDate: expiryDatePicker.date)
    }

    @objc private func reminderBoundsChanged() {
        updateReminderAvailability()
    }

    /// Greys out any preset that would fire before the purchase date, and
    /// keeps the current selection valid — recomputed whenever either date
    /// changes. The Custom segment stays tappable; its value is validated
    /// when entered.
    private func updateReminderAvailability() {
        let maxDays = maxReminderDays
        for (index, days) in ItemEditorViewController.reminderOptions.enumerated() {
            reminderControl.setEnabled(days <= maxDays, forSegmentAt: index)
        }

        // Disabling the currently-selected segment in the loop above makes
        // UIKit reset the selection to `.noSegment` (-1). Treat that the same
        // as a preset that no longer fits: snap to the longest still-valid
        // option so the control is never left with nothing selected — which
        // would otherwise make `saveTapped` index `reminderOptions[-1]` and
        // crash (e.g. a brand-new item whose expiry defaults to today, so the
        // default 7d preset gets disabled).
        let selected = reminderControl.selectedSegmentIndex
        let presetNoLongerFits = selected >= 0
            && selected != ItemEditorViewController.customSegmentIndex
            && ItemEditorViewController.reminderOptions[selected] > maxDays
        if selected == UISegmentedControl.noSegment || presetNoLongerFits {
            let fallback = ItemEditorViewController.reminderOptions.lastIndex { $0 <= maxDays } ?? 0
            reminderControl.selectedSegmentIndex = fallback
            previousSegmentIndex = fallback
            customValueLabel.isHidden = true
        }

        // At least one preset disabled once the gap drops below the largest preset.
        reminderWarningLabel.isHidden = maxDays >= (ItemEditorViewController.reminderOptions.last ?? 0)
    }

    // MARK: Custom reminder

    @objc private func reminderSegmentChanged() {
        if reminderControl.selectedSegmentIndex == ItemEditorViewController.customSegmentIndex {
            presentCustomReminderAlert()
        } else {
            previousSegmentIndex = reminderControl.selectedSegmentIndex
            customValueLabel.isHidden = true
        }
    }

    private func presentCustomReminderAlert() {
        // Where to land if the user cancels or enters an invalid value:
        // stay on Custom if it already holds a committed value (its caption
        // is visible), otherwise fall back to the preset selected before.
        let revertIndex = customValueLabel.isHidden
            ? previousSegmentIndex
            : ItemEditorViewController.customSegmentIndex

        let alert = UIAlertController(
            title: "Custom Reminder",
            message: "Days before expiry (0 = on the expiry day)",
            preferredStyle: .alert
        )
        alert.addTextField { [weak self] field in
            field.keyboardType = .numberPad
            field.placeholder = "Days"
            if let self { field.text = "\(self.customReminderDays)" }
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            self?.reminderControl.selectedSegmentIndex = revertIndex
        })
        alert.addAction(UIAlertAction(title: "Set", style: .default) { [weak self] _ in
            guard let self else { return }
            let text = alert.textFields?.first?.text ?? ""
            guard let days = Int(text), days >= 0 else {
                reminderControl.selectedSegmentIndex = revertIndex
                return
            }
            guard viewModel.isReminderValid(
                daysBefore: days,
                purchaseDate: purchaseDatePicker.date,
                expiryDate: expiryDatePicker.date
            ) else {
                presentReminderTooEarly()
                reminderControl.selectedSegmentIndex = revertIndex
                return
            }
            customReminderDays = days
            updateCustomValueLabel()
        })
        present(alert, animated: true)
    }

    private func updateCustomValueLabel() {
        customValueLabel.text = customReminderDays == 0
            ? "On the expiry day"
            : "\(customReminderDays) day\(customReminderDays == 1 ? "" : "s") before expiry"
        customValueLabel.isHidden = false
    }

    private func presentReminderTooEarly() {
        let maxDays = maxReminderDays
        let alert = UIAlertController(
            title: "Reminder Too Early",
            message: "A reminder that many days before expiry would fall before the purchase date. The longest you can choose is \(maxDays) day\(maxDays == 1 ? "" : "s").",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

extension ItemEditorViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if let next = formInput(for: textField)?.next {
            focus(next)
        } else {
            // Last field: Done just hides the keyboard — Save stays in the
            // nav bar so a stray Return never saves by accident.
            textField.resignFirstResponder()
        }
        return true
    }
}

/// A `UISegmentedControl` that also reports taps on the already-selected
/// segment. Stock `UISegmentedControl` only fires `.valueChanged` when the
/// selection actually moves, so re-tapping the Custom segment to re-edit
/// its value would otherwise be a no-op.
final class ReselectableSegmentedControl: UISegmentedControl {

    /// Called with the tapped segment index when a tap lands on the segment
    /// that was already selected (and the selection therefore didn't change).
    var onSegmentReselected: ((Int) -> Void)?

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let previousIndex = selectedSegmentIndex
        super.touchesEnded(touches, with: event)

        // Only a genuine re-tap on the still-selected segment: a tap that
        // moved the selection already went through .valueChanged, and a tap
        // on a disabled segment lands on a different index.
        guard previousIndex != UISegmentedControl.noSegment,
              selectedSegmentIndex == previousIndex,
              let location = touches.first?.location(in: self),
              bounds.contains(location),
              segmentIndex(at: location) == previousIndex
        else { return }
        onSegmentReselected?(previousIndex)
    }

    /// The index of the segment under `point` (in the control's own
    /// coordinates), or `nil` if it can't be worked out.
    ///
    /// Segments are sized by their content (`apportionsSegmentWidthsByContent`),
    /// so the index can't come from equal slices of the width. UIKit has no
    /// public API for segment frames; the segments' accessibility frames are
    /// the public view of where they really are.
    func segmentIndex(at point: CGPoint) -> Int? {
        guard numberOfSegments > 0 else { return nil }
        guard accessibilityElementCount() == numberOfSegments else {
            // No per-segment frames: only safe when the widths are equal.
            guard !apportionsSegmentWidthsByContent else { return nil }
            let segmentWidth = bounds.width / CGFloat(numberOfSegments)
            let index = Int(point.x / segmentWidth)
            return min(numberOfSegments - 1, max(0, index))
        }
        let screenX = UIAccessibility.convertToScreenCoordinates(
            CGRect(origin: point, size: .zero), in: self
        ).minX
        let frames = (0..<numberOfSegments).compactMap { index in
            (accessibilityElement(at: index) as? NSObject).map { (index, $0.accessibilityFrame) }
        }
        guard frames.count == numberOfSegments else { return nil }
        // The segment that starts nearest to the left of the point: this
        // also covers the control's edges, just outside the outer segments.
        return frames
            .filter { $0.1.minX <= screenX }
            .max { $0.1.minX < $1.1.minX }?.0
            ?? frames.min { $0.1.minX < $1.1.minX }?.0
    }
}

/// The Category row of the form: icon, the chosen name (or a "Choose"
/// placeholder) and a disclosure chevron, like a Settings row that pushes
/// a list. The whole row is one 44pt+ tap target and one VoiceOver button.
private final class CategoryRowControl: UIControl {

    var category: String = "" {
        didSet { update() }
    }

    /// Adds "Filled from scan." to the VoiceOver hint.
    var isFromScan = false {
        didSet { update() }
    }

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let valueLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)

        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 28),
            iconView.heightAnchor.constraint(equalToConstant: 28),
        ])

        titleLabel.text = "Category"
        titleLabel.font = AppTheme.Font.body()
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = AppTheme.Color.textPrimary
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        valueLabel.font = AppTheme.Font.body()
        valueLabel.adjustsFontForContentSizeCategory = true
        valueLabel.textAlignment = .right
        valueLabel.lineBreakMode = .byTruncatingTail

        let chevron = UIImageView(image: UIImage(
            systemName: "chevron.right",
            withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
        ))
        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)

        let titleGroup = UIStackView(arrangedSubviews: [iconView, titleLabel])
        titleGroup.alignment = .center
        titleGroup.spacing = AppTheme.Spacing.md

        // Title and value sit side by side, and stack (value below) at
        // accessibility text sizes so the value is never cut to "C…".
        let labels = AdaptiveRowStack(arrangedSubviews: [titleGroup, valueLabel])
        labels.spacing = AppTheme.Spacing.md
        labels.onAxisChange = { [valueLabel] isStacked in
            valueLabel.textAlignment = isStacked ? .natural : .right
            valueLabel.numberOfLines = isStacked ? 0 : 1
        }

        let stack = UIStackView(arrangedSubviews: [labels, chevron])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = AppTheme.Spacing.sm
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: AppTheme.Spacing.lg),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -AppTheme.Spacing.lg),
            stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: AppTheme.Spacing.sm),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -AppTheme.Spacing.sm),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "item-category-row"
        update()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? .systemFill : .clear }
    }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : 0.5 }
    }

    private func update() {
        let hasValue = !category.isEmpty
        valueLabel.text = hasValue ? category : "Choose"
        valueLabel.textColor = hasValue ? AppTheme.Color.textSecondary : .placeholderText
        iconView.image = hasValue ? CategoryIcon.image(for: category) : UIImage(systemName: "square.grid.2x2")
        iconView.tintColor = AppTheme.Color.textSecondary
        accessibilityLabel = "Category"
        accessibilityValue = hasValue ? category : "None"
        accessibilityHint = (isFromScan ? "Filled from scan. " : "") + "Opens a searchable list of categories."
    }
}

/// Horizontal "label … value" row that stacks vertically (leading-aligned)
/// at accessibility text sizes, as Settings does, so values aren't truncated.
private final class AdaptiveRowStack: UIStackView {

    /// Called with `true` when the row is stacked vertically.
    var onAxisChange: ((Bool) -> Void)? {
        didSet { updateAxis() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (stack: AdaptiveRowStack, _) in
            stack.updateAxis()
        }
        updateAxis()
    }

    convenience init(arrangedSubviews views: [UIView]) {
        self.init(frame: .zero)
        views.forEach(addArrangedSubview)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateAxis() {
        let isStacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        axis = isStacked ? .vertical : .horizontal
        alignment = isStacked ? .leading : .center
        onAxisChange?(isStacked)
    }
}
