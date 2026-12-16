import Combine
import UIKit

/// Edits the display name. Presented as a sheet (Cancel / Save in the nav
/// bar), the iOS pattern for a short, focused task that ends — same as the
/// Item Editor. Once the name changes, swipe-to-dismiss is blocked and a
/// swipe instead asks whether to discard, so a stray gesture can't lose an
/// edit. Email is read-only: it belongs to the sign-in provider.
final class EditProfileViewController: UIViewController {

    /// Asks the coordinator to dismiss without saving.
    var onCancel: (() -> Void)?

    private let viewModel: EditProfileViewModel
    private var cancellables = Set<AnyCancellable>()
    private let feedbackGenerator = UINotificationFeedbackGenerator()

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var validationMessage: String?

    private lazy var nameField: UITextField = {
        let field = UITextField()
        field.placeholder = "Your name"
        field.font = AppTheme.Font.body()
        field.adjustsFontForContentSizeCategory = true
        field.textColor = AppTheme.Color.textPrimary
        field.textContentType = .name
        field.autocapitalizationType = .words
        field.autocorrectionType = .no
        field.clearButtonMode = .whileEditing
        field.returnKeyType = .done
        field.enablesReturnKeyAutomatically = true
        field.accessibilityLabel = "Name"
        field.accessibilityIdentifier = "edit-profile-name-field"
        field.text = viewModel.initialDisplayName
        field.addTarget(self, action: #selector(nameChanged), for: .editingChanged)
        field.delegate = self
        return field
    }()

    private lazy var nameCell: UITableViewCell = {
        let cell = UITableViewCell()
        cell.selectionStyle = .none
        nameField.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(nameField)
        let guide = cell.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            nameField.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            nameField.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            nameField.topAnchor.constraint(equalTo: guide.topAnchor),
            nameField.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
            // Whole row stays a comfortable tap target; grows with the font.
            nameField.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
        ])
        return cell
    }()

    private lazy var saveBarButtonItem = UIBarButtonItem(
        title: "Save", style: .done, target: self, action: #selector(saveTapped)
    )
    private lazy var loadingBarButtonItem: UIBarButtonItem = {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.startAnimating()
        return UIBarButtonItem(customView: indicator)
    }()

    init(viewModel: EditProfileViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Edit Profile"
        view.backgroundColor = AppTheme.Color.groupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped)
        )
        navigationItem.rightBarButtonItem = saveBarButtonItem
        saveBarButtonItem.accessibilityIdentifier = "edit-profile-save-button"

        configureTableView()
        bindViewModel()
        updateSaveButtonEnabled()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        navigationController?.presentationController?.delegate = self
        nameField.becomeFirstResponder()
    }

    private func configureTableView() {
        tableView.dataSource = self
        tableView.backgroundColor = AppTheme.Color.groupedBackground
        tableView.keyboardDismissMode = .interactive
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func bindViewModel() {
        viewModel.$isLoading
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isLoading in
                guard let self else { return }
                navigationItem.rightBarButtonItem = isLoading ? loadingBarButtonItem : saveBarButtonItem
                navigationItem.leftBarButtonItem?.isEnabled = !isLoading
                nameField.isEnabled = !isLoading
                if isLoading { isModalInPresentation = true } else { updateSaveButtonEnabled() }
            }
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

    @objc private func nameChanged() {
        if validationMessage != nil {
            validationMessage = nil
            reloadFooter()
        }
        updateSaveButtonEnabled()
    }

    private func updateSaveButtonEnabled() {
        let name = nameField.text ?? ""
        saveBarButtonItem.isEnabled = viewModel.canSave(displayName: name)
        // Unsaved edits: a swipe down asks before discarding them.
        isModalInPresentation = viewModel.hasChanges(displayName: name) || viewModel.isLoading
    }

    private func reloadFooter() {
        UIView.performWithoutAnimation {
            tableView.reloadSections(IndexSet(integer: 0), with: .none)
        }
        // Reloading the section re-adds the cell; keep the field focused.
        if !nameField.isFirstResponder { nameField.becomeFirstResponder() }
    }

    @objc private func cancelTapped() {
        view.endEditing(true)
        onCancel?()
    }

    @objc private func saveTapped() {
        let name = nameField.text ?? ""
        if let error = viewModel.validate(displayName: name) {
            validationMessage = error
            reloadFooter()
            feedbackGenerator.notificationOccurred(.error)
            return
        }
        view.endEditing(true)
        guard viewModel.hasChanges(displayName: name) else {
            // Return on an unchanged name just closes, nothing to save.
            onCancel?()
            return
        }
        feedbackGenerator.prepare()
        viewModel.save(displayName: name)
    }
}

// MARK: - UITableViewDataSource

extension EditProfileViewController: UITableViewDataSource {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 1 }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        nameCell
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "Name"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        validationMessage ?? "Shown on your Home screen."
    }
}

// MARK: - UITextFieldDelegate

extension EditProfileViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        saveTapped()
        return false
    }
}

// MARK: - UIAdaptivePresentationControllerDelegate

extension EditProfileViewController: UIAdaptivePresentationControllerDelegate {
    /// Swipe-down with unsaved edits: offer Discard / Keep Editing, the
    /// same choice Mail and Notes give.
    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        guard !viewModel.isLoading else { return }
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Discard Changes", style: .destructive) { [weak self] _ in
            self?.view.endEditing(true)
            self?.onCancel?()
        })
        sheet.addAction(UIAlertAction(title: "Keep Editing", style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = navigationItem.leftBarButtonItem
        present(sheet, animated: true)
    }
}
