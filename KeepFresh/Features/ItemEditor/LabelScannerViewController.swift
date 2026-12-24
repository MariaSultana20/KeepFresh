import AVFoundation
import UIKit
import VisionKit

/// Scan Label with the live camera: VisionKit's text scanner, with a card
/// that ticks off Name, Size and Expiry date as they're read. Tapping a
/// piece of highlighted text makes it the product name. Start Over clears
/// the card to scan another product; the flashlight helps in a dim fridge.
///
/// Reads with the rules only while the camera runs (`readRules`, fast and
/// on every update); the coordinator runs the full read, language model
/// included, once, when the user taps Done. Only for phones where
/// `DataScannerViewController.isSupported` and `.isAvailable`; the photo
/// picker covers the rest.
final class LabelScannerViewController: UIViewController {

    /// Done: the lines to name the product from (the front of the pack) and what the card showed.
    var onDone: ((_ lines: [RecognizedLine], _ reading: LiveLabelReading) -> Void)?
    var onCancel: (() -> Void)?
    var onChooseFromLibrary: (() -> Void)?

    /// How often the lines are read again while the camera runs.
    static let readInterval: Duration = .milliseconds(300)

    private let scanner = DataScannerViewController(
        recognizedDataTypes: [.text()],
        qualityLevel: .accurate,
        recognizesMultipleItems: true,
        isHighFrameRateTrackingEnabled: false,
        isPinchToZoomEnabled: true,
        isGuidanceEnabled: true,
        isHighlightingEnabled: true
    )

    private var reading: LiveLabelReading
    private var latestItems: [RecognizedItem] = []
    private var itemsTask: Task<Void, Never>?
    private var readTask: Task<Void, Never>?

    private let hintLabel = UILabel()
    private let nameRow = FoundRow(title: "Name")
    private let sizeRow = FoundRow(title: "Size")
    private let expiryRow = FoundRow(title: "Expiry date")
    private let doneButton = PrimaryButton(style: .primary)
    private let libraryButton = UIButton(type: .system)
    private let startOverButton = UIButton(type: .system)
    private let torchButton = UIButton(type: .system)
    private var isTorchOn = false
    private let selectionFeedback = UISelectionFeedbackGenerator()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    private static let quantityFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    init(readRules: @escaping ([RecognizedLine]) -> LabelScanResult) {
        self.reading = LiveLabelReading(read: readRules)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        // A camera screen: dark around the viewfinder in either appearance.
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        addChild(scanner)
        scanner.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scanner.view)
        scanner.didMove(toParent: self)
        scanner.delegate = self

        let cancelButton = makeCancelButton()
        let card = makeCard()
        configureTorchButton()
        view.addSubview(cancelButton)
        view.addSubview(torchButton)
        view.addSubview(card)

        NSLayoutConstraint.activate([
            scanner.view.topAnchor.constraint(equalTo: view.topAnchor),
            scanner.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scanner.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scanner.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            cancelButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: AppTheme.Spacing.sm),
            cancelButton.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            cancelButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            torchButton.centerYAnchor.constraint(equalTo: cancelButton.centerYAnchor),
            torchButton.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            torchButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
            torchButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: AppTheme.Spacing.md),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -AppTheme.Spacing.md),
            card.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -AppTheme.Spacing.sm),
            card.topAnchor.constraint(greaterThanOrEqualTo: cancelButton.bottomAnchor, constant: AppTheme.Spacing.md),
        ])
        refreshCard(announce: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        startScanning()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isTorchOn { setTorch(on: false) }
        stopScanning()
    }

    // MARK: Scanning

    private func startScanning() {
        guard itemsTask == nil else { return }
        do {
            try scanner.startScanning()
        } catch {
            showUnavailable()
            return
        }
        let stream = scanner.recognizedItems
        itemsTask = Task { [weak self] in
            for await items in stream {
                self?.received(items)
            }
        }
    }

    private func stopScanning() {
        itemsTask?.cancel()
        itemsTask = nil
        readTask?.cancel()
        readTask = nil
        scanner.stopScanning()
    }

    /// Keeps the newest items and reads them at most every `readInterval`,
    /// so a busy label doesn't run the rules on every camera frame.
    private func received(_ items: [RecognizedItem]) {
        latestItems = items
        guard readTask == nil else { return }
        readTask = Task { [weak self] in
            try? await Task.sleep(for: Self.readInterval)
            guard let self, !Task.isCancelled else { return }
            readTask = nil
            readLatest()
        }
    }

    private func readLatest() {
        let before = reading
        reading.update(Self.lines(from: latestItems, in: scanner.view.bounds.size))
        if reading.name != before.name || reading.found.size != before.found.size || reading.found.expiry != before.found.expiry {
            refreshCard(announce: true)
        }
    }

    /// The scanner's text items as label lines. Boxes are turned into
    /// Vision's convention (0…1, origin bottom-left) so the rules reader
    /// can rank lines by height as it does for photos.
    static func lines(from items: [RecognizedItem], in size: CGSize) -> [RecognizedLine] {
        guard size.width > 0, size.height > 0 else { return [] }
        return items.flatMap { item -> [RecognizedLine] in
            guard case .text(let text) = item else { return [] }
            let corners = [text.bounds.topLeft, text.bounds.topRight, text.bounds.bottomLeft, text.bounds.bottomRight]
            let minX = corners.map(\.x).min() ?? 0, maxX = corners.map(\.x).max() ?? 0
            let minY = corners.map(\.y).min() ?? 0, maxY = corners.map(\.y).max() ?? 0
            // An item can hold a few lines; each gets an equal share.
            let parts = text.transcript.split(whereSeparator: \.isNewline).map(String.init)
            guard !parts.isEmpty else { return [] }
            let lineHeight = (maxY - minY) / CGFloat(parts.count)
            return parts.enumerated().map { index, part in
                let top = minY + lineHeight * CGFloat(index)
                let box = CGRect(
                    x: minX / size.width,
                    y: 1 - (top + lineHeight) / size.height,
                    width: (maxX - minX) / size.width,
                    height: lineHeight / size.height
                )
                return RecognizedLine(text: part, box: box)
            }
        }
    }

    // MARK: Actions

    @objc private func doneTapped() {
        stopScanning()
        // The front of the pack names the product, not whatever is in view
        // at the end.
        onDone?(reading.nameLines.isEmpty ? reading.lines : reading.nameLines, reading)
    }

    @objc private func cancelTapped() {
        stopScanning()
        onCancel?()
    }

    @objc private func libraryTapped() {
        stopScanning()
        onChooseFromLibrary?()
    }

    @objc private func startOverTapped() {
        reading.reset()
        refreshCard(announce: false)
        UIAccessibility.post(notification: .announcement, argument: "Cleared")
    }

    @objc private func torchTapped() {
        setTorch(on: !isTorchOn)
    }

    /// The back camera's light. The scanner runs that camera, so turning
    /// its torch on lights what's being scanned. If the camera can't be
    /// configured the button goes away rather than doing nothing.
    private func setTorch(on: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else {
            torchButton.isHidden = true
            return
        }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if on {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else {
                device.torchMode = .off
            }
            isTorchOn = on
        } catch {
            isTorchOn = false
            torchButton.isHidden = true
        }
        refreshTorchButton()
    }

    private func configureTorchButton() {
        var configuration = UIButton.Configuration.gray()
        configuration.cornerStyle = .capsule
        configuration.buttonSize = .medium
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
        torchButton.configuration = configuration
        torchButton.translatesAutoresizingMaskIntoConstraints = false
        torchButton.accessibilityLabel = "Flashlight"
        torchButton.addTarget(self, action: #selector(torchTapped), for: .touchUpInside)
        torchButton.isHidden = !(AVCaptureDevice.default(for: .video)?.hasTorch ?? false)
        refreshTorchButton()
    }

    private func refreshTorchButton() {
        torchButton.configuration?.image = UIImage(systemName: isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
        torchButton.accessibilityValue = isTorchOn ? "On" : "Off"
    }

    private func showUnavailable() {
        hintLabel.text = "The camera can't scan right now. You can choose a photo of the label instead."
        UIAccessibility.post(notification: .announcement, argument: hintLabel.text)
    }

    // MARK: Card

    private func refreshCard(announce: Bool) {
        let previous = [nameRow.value, sizeRow.value, expiryRow.value]
        nameRow.value = reading.name
        sizeRow.value = reading.found.size.map(Self.text(for:))
        expiryRow.value = reading.found.expiry.map { expiry in
            // The date the form will get: one that hasn't passed, if any.
            if let ahead = expiry.readingsAhead(today: Date(), calendar: .current).first {
                return Self.dateFormatter.string(from: ahead)
            }
            return "\(Self.dateFormatter.string(from: expiry.date)) (passed)"
        }
        doneButton.isEnabled = reading.hasFindings
        startOverButton.isHidden = !reading.hasFindings

        guard announce else { return }
        let rows = [nameRow, sizeRow, expiryRow]
        let newlyFound = zip(rows, previous).filter { row, old in row.value != nil && row.value != old }.map(\.0)
        guard !newlyFound.isEmpty else { return }
        selectionFeedback.selectionChanged()
        let message = newlyFound.map { "\($0.title): \($0.value ?? "")" }.joined(separator: ", ")
        UIAccessibility.post(notification: .announcement, argument: "Found \(message)")
    }

    private static func text(for size: PackageSize) -> String {
        let quantity = quantityFormatter.string(from: NSNumber(value: size.quantity)) ?? "\(size.quantity)"
        return "\(quantity) \(size.unit.displayName)"
    }

    private func makeCancelButton() -> UIButton {
        var configuration = UIButton.Configuration.gray()
        configuration.title = "Cancel"
        configuration.cornerStyle = .capsule
        configuration.buttonSize = .medium
        let button = UIButton(configuration: configuration)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        return button
    }

    private func makeCard() -> UIView {
        hintLabel.text = "Point at the name, size and date. Tap text to use it as the name."
        hintLabel.font = AppTheme.Font.caption(maximumPointSize: 28)
        hintLabel.textColor = AppTheme.Color.textSecondary
        hintLabel.adjustsFontForContentSizeCategory = true
        hintLabel.numberOfLines = 0

        doneButton.setTitle("Done", for: .normal)
        doneButton.isEnabled = false
        doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)

        var libraryConfiguration = UIButton.Configuration.plain()
        libraryConfiguration.title = "Choose from Library"
        libraryConfiguration.image = UIImage(systemName: "photo.on.rectangle")
        libraryConfiguration.imagePadding = AppTheme.Spacing.sm
        libraryButton.configuration = libraryConfiguration
        libraryButton.tintColor = AppTheme.Color.primary
        libraryButton.titleLabel?.adjustsFontForContentSizeCategory = true
        libraryButton.addTarget(self, action: #selector(libraryTapped), for: .touchUpInside)

        // Next to what it clears, away from Done.
        var startOverConfiguration = UIButton.Configuration.plain()
        startOverConfiguration.title = "Start Over"
        startOverConfiguration.image = UIImage(systemName: "arrow.counterclockwise")
        startOverConfiguration.imagePadding = AppTheme.Spacing.sm
        startOverConfiguration.contentInsets.leading = 0
        startOverConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = AppTheme.Font.body(maximumPointSize: 34)
            return attributes
        }
        startOverButton.configuration = startOverConfiguration
        startOverButton.tintColor = AppTheme.Color.primary
        startOverButton.contentHorizontalAlignment = .leading
        startOverButton.accessibilityHint = "Clears what's been found, to scan another product."
        startOverButton.addTarget(self, action: #selector(startOverTapped), for: .touchUpInside)

        let rows = UIStackView(arrangedSubviews: [hintLabel, nameRow, sizeRow, expiryRow, startOverButton])
        rows.axis = .vertical
        rows.spacing = AppTheme.Spacing.md
        rows.translatesAutoresizingMaskIntoConstraints = false

        // The rows scroll at the largest text sizes so the camera and the
        // buttons always stay on screen.
        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(rows)
        let fitHeight = scrollView.heightAnchor.constraint(equalTo: rows.heightAnchor)
        fitHeight.priority = .defaultLow

        let stack = UIStackView(arrangedSubviews: [scrollView, doneButton, libraryButton])
        stack.axis = .vertical
        stack.spacing = AppTheme.Spacing.sm
        stack.setCustomSpacing(AppTheme.Spacing.lg, after: scrollView)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let card = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        card.layer.cornerRadius = AppTheme.Metrics.cardCornerRadius
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            rows.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            rows.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            rows.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            fitHeight,
            scrollView.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, multiplier: 0.4),

            stack.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: AppTheme.Spacing.lg),
            stack.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -AppTheme.Spacing.sm),
            stack.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: AppTheme.Spacing.lg),
            stack.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -AppTheme.Spacing.lg),
            doneButton.heightAnchor.constraint(greaterThanOrEqualToConstant: AppTheme.Metrics.buttonHeight),
            libraryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            startOverButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        return card
    }
}

// MARK: - DataScannerViewControllerDelegate

extension LabelScannerViewController: DataScannerViewControllerDelegate {

    func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: RecognizedItem) {
        guard case .text(let text) = item else { return }
        // A tapped block of several lines: its first line is the name.
        let firstLine = text.transcript.split(whereSeparator: \.isNewline).first.map(String.init) ?? text.transcript
        reading.chooseName(firstLine)
        refreshCard(announce: true)
    }

    func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
        showUnavailable()
    }
}

// MARK: - FoundRow

/// One line of the scanner's card: a checkmark once the value is read.
private final class FoundRow: UIView {

    let title: String
    var value: String? {
        didSet { refresh() }
    }

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let valueLabel = UILabel()

    init(title: String) {
        self.title = title
        super.init(frame: .zero)

        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)

        titleLabel.text = title
        titleLabel.font = AppTheme.Font.caption(maximumPointSize: 28)
        titleLabel.textColor = AppTheme.Color.textSecondary
        titleLabel.adjustsFontForContentSizeCategory = true

        valueLabel.font = AppTheme.Font.headline(maximumPointSize: 34)
        valueLabel.adjustsFontForContentSizeCategory = true
        valueLabel.numberOfLines = 0

        let text = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
        text.axis = .vertical
        text.spacing = 2

        let stack = UIStackView(arrangedSubviews: [iconView, text])
        stack.spacing = AppTheme.Spacing.md
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        isAccessibilityElement = true
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func refresh() {
        let found = value != nil
        iconView.image = UIImage(systemName: found ? "checkmark.circle.fill" : "circle.dashed")
        iconView.tintColor = found ? AppTheme.Color.primary : AppTheme.Color.textSecondary
        valueLabel.text = value ?? "Not found yet"
        valueLabel.textColor = found ? AppTheme.Color.textPrimary : AppTheme.Color.textSecondary
        accessibilityLabel = title
        accessibilityValue = value ?? "Not found yet"
    }
}
