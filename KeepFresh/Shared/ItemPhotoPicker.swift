import AVFoundation
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// Presents the camera or the photo library and hands back the chosen photo:
/// shrunk for storage (see `ItemPhotoProcessor`) for an item photo, or the
/// full image, uncropped, for Scan Label to read. Owned by whoever
/// presents it (a coordinator, or Item Details) and kept alive while the
/// picker is on screen, because it's the picker's delegate.
///
/// - Library: `PHPickerViewController` runs in a separate process and only
///   gives the app the photo the user picks, so it needs no photo-library
///   permission and never shows a permission prompt.
/// - Camera: needs camera permission (`NSCameraUsageDescription`). It's
///   asked the first time the user taps Take Photo, not at launch. If it was
///   turned off, an alert offers Settings; the library still works.
@MainActor
final class ItemPhotoPicker: NSObject {

    /// False in the Simulator and on devices without a usable camera: hide
    /// Take Photo there rather than offer an action that can't work.
    static var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    /// What the photo is for: it changes the camera's crop step and what
    /// comes back.
    enum Purpose {
        /// The item's picture: square crop, shrunk to stored bytes.
        case itemPhoto
        /// A package label to read: no crop (the date is often at an edge),
        /// full image.
        case labelScan
    }

    private weak var presenter: UIViewController?
    private var purpose = Purpose.itemPhoto
    /// The chosen image, before any shrinking. Nil when nothing is pending.
    private var onImage: ((UIImage) -> Void)?

    /// Shows `source` over `presenter`; `completion` runs on the main actor
    /// with the stored photo bytes. Not called if the user cancels.
    func present(_ source: ItemPhotoSource, from presenter: UIViewController, completion: @escaping (Data) -> Void) {
        start(source, purpose: .itemPhoto, from: presenter) { [weak self] image in
            self?.deliverStoredPhoto(image, to: completion)
        }
    }

    /// Shows `source` for Scan Label; `completion` gets the full photo.
    /// Not called if the user cancels.
    func presentForLabelScan(_ source: ItemPhotoSource, from presenter: UIViewController, completion: @escaping (UIImage) -> Void) {
        start(source, purpose: .labelScan, from: presenter, onImage: completion)
    }

    /// Whether the camera may be used, asking the first time and offering
    /// Settings if it was turned off. For the live label scanner, which
    /// uses the camera without this picker.
    func requestCameraAccess(for purpose: Purpose, from presenter: UIViewController) async -> Bool {
        self.presenter = presenter
        self.purpose = purpose
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            // Shows the system prompt with NSCameraUsageDescription.
            return await AVCaptureDevice.requestAccess(for: .video)
        case .denied, .restricted:
            presentCameraAccessAlert()
            return false
        @unknown default:
            presentCameraAccessAlert()
            return false
        }
    }

    private func start(_ source: ItemPhotoSource, purpose: Purpose, from presenter: UIViewController, onImage: @escaping (UIImage) -> Void) {
        self.presenter = presenter
        self.purpose = purpose
        self.onImage = onImage
        switch source {
        case .library: presentLibrary()
        case .camera: presentCameraIfAllowed()
        }
    }

    // MARK: Library

    private func presentLibrary() {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        configuration.preferredAssetRepresentationMode = .current // HEIC/JPEG as is, no transcoding wait
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        presenter?.present(picker, animated: true)
    }

    // MARK: Camera

    private func presentCameraIfAllowed() {
        guard let presenter else { return }
        Task {
            if await requestCameraAccess(for: purpose, from: presenter) {
                presentCamera()
            } else {
                onImage = nil
            }
        }
    }

    private func presentCamera() {
        guard Self.isCameraAvailable else { return }
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        // The system's square crop step matches the square photo well; a
        // label photo stays whole so text at the edges isn't cut off.
        picker.allowsEditing = purpose == .itemPhoto
        picker.delegate = self
        presenter?.present(picker, animated: true)
    }

    private func presentCameraAccessAlert() {
        let alert = UIAlertController(
            title: "Camera Access Is Off",
            message: purpose == .labelScan
                ? "To scan labels, allow KeepFresh to use the camera in Settings. You can still choose a photo of a label from your library."
                : "To take item photos, allow KeepFresh to use the camera in Settings. You can still choose a photo from your library.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Not Now", style: .cancel))
        alert.addAction(UIAlertAction(title: "Open Settings", style: .default) { _ in
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        })
        presenter?.present(alert, animated: true)
    }

    // MARK: Result

    private func deliver(_ image: UIImage) {
        let onImage = onImage
        self.onImage = nil
        onImage?(image)
    }

    /// Shrinks off the main thread (a full-size photo takes a noticeable
    /// moment), then delivers the bytes or explains the failure.
    private func deliverStoredPhoto(_ image: UIImage, to completion: @escaping (Data) -> Void) {
        Task {
            let data = await Task.detached(priority: .userInitiated) {
                ItemPhotoProcessor.storedPhotoData(from: image)
            }.value
            if let data {
                completion(data)
            } else {
                presentLoadFailure()
            }
        }
    }

    private func presentLoadFailure() {
        onImage = nil
        let alert = UIAlertController(
            title: "Couldn't Use Photo",
            message: "This photo couldn't be loaded. Try another one.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        presenter?.present(alert, animated: true)
    }
}

extension ItemPhotoPicker: PHPickerViewControllerDelegate {
    nonisolated func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        let provider = results.first?.itemProvider
        Task { @MainActor in
            picker.dismiss(animated: true)
            guard let provider else { // cancelled
                onImage = nil
                return
            }
            guard provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) else {
                presentLoadFailure()
                return
            }
            // Raw bytes (Sendable) rather than a UIImage across threads;
            // UIImage(data:) keeps the EXIF orientation.
            let data: Data? = await withCheckedContinuation { continuation in
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            if let data, let image = UIImage(data: data) {
                deliver(image)
            } else {
                presentLoadFailure()
            }
        }
    }
}

extension ItemPhotoPicker: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        let edited = purpose == .itemPhoto ? info[.editedImage] : nil
        guard let image = (edited ?? info[.originalImage]) as? UIImage else {
            presentLoadFailure()
            return
        }
        deliver(image)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        onImage = nil
    }
}
