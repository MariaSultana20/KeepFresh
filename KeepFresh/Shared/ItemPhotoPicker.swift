import AVFoundation
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// Presents the camera or the photo library and hands back the chosen photo
/// already shrunk for storage (see `ItemPhotoProcessor`). Owned by whoever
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

    private weak var presenter: UIViewController?
    private var completion: ((Data) -> Void)?

    /// Shows `source` over `presenter`; `completion` runs on the main actor
    /// with the stored photo bytes. Not called if the user cancels.
    func present(_ source: ItemPhotoSource, from presenter: UIViewController, completion: @escaping (Data) -> Void) {
        self.presenter = presenter
        self.completion = completion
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
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            presentCamera()
        case .notDetermined:
            Task {
                // Shows the system prompt with NSCameraUsageDescription.
                if await AVCaptureDevice.requestAccess(for: .video) {
                    presentCamera()
                }
            }
        case .denied, .restricted:
            presentCameraAccessAlert()
        @unknown default:
            presentCameraAccessAlert()
        }
    }

    private func presentCamera() {
        guard Self.isCameraAvailable else { return }
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        // The system's square crop step matches the square photo well.
        picker.allowsEditing = true
        picker.delegate = self
        presenter?.present(picker, animated: true)
    }

    private func presentCameraAccessAlert() {
        let alert = UIAlertController(
            title: "Camera Access Is Off",
            message: "To take item photos, allow KeepFresh to use the camera in Settings. You can still choose a photo from your library.",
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

    /// Shrinks off the main thread (a full-size photo takes a noticeable
    /// moment), then delivers the bytes or explains the failure.
    private func deliver(_ image: UIImage) {
        Task {
            let data = await Task.detached(priority: .userInitiated) {
                ItemPhotoProcessor.storedPhotoData(from: image)
            }.value
            if let data {
                completion?(data)
            } else {
                presentLoadFailure()
            }
            completion = nil
        }
    }

    private func presentLoadFailure() {
        completion = nil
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
            guard let provider else { return } // cancelled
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
        guard let image = (info[.editedImage] ?? info[.originalImage]) as? UIImage else {
            presentLoadFailure()
            return
        }
        deliver(image)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        completion = nil
    }
}
