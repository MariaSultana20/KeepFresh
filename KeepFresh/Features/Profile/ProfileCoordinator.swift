import UIKit

/// Owns the Profile tab's navigation stack and the Edit Profile sheet.
@MainActor
final class ProfileCoordinator {

    /// Bubbled up to AppCoordinator, same as before when this lived on
    /// HomeCoordinator.
    var onSignOut: (() -> Void)?
    var onUserUpdated: ((AuthUser) -> Void)?

    private let navigationController: UINavigationController
    private let authService: AuthServiceProtocol
    private var user: AuthUser

    /// Held so a successful Edit Profile save can refresh the
    /// already-presented Profile screen in place, the same way
    /// AppCoordinator holds a weak `tabBarController` to present over it
    /// from more than one call site.
    private weak var profileViewController: ProfileViewController?

    init(navigationController: UINavigationController, user: AuthUser, authService: AuthServiceProtocol) {
        self.navigationController = navigationController
        self.user = user
        self.authService = authService
    }

    func start() {
        navigationController.tabBarItem = UITabBarItem(
            title: "Profile", image: UIImage(systemName: "person.crop.circle.fill"), tag: 4
        )
        let profileViewController = ProfileViewController(user: user)
        profileViewController.onSignOutTapped = { [weak self] in
            self?.onSignOut?()
        }
        profileViewController.onEditProfileTapped = { [weak self] in
            self?.showEditProfile()
        }
        self.profileViewController = profileViewController
        navigationController.setViewControllers([profileViewController], animated: false)
    }

    /// Edit Profile is a sheet with Cancel/Save, like the Item Editor: a
    /// short task that ends, rather than a place to navigate to.
    private func showEditProfile() {
        let viewModel = EditProfileViewModel(authService: authService, user: user)
        viewModel.onSaved = { [weak self] updatedUser in
            guard let self else { return }
            user = updatedUser
            profileViewController?.update(user: updatedUser)
            onUserUpdated?(updatedUser)
            navigationController.dismiss(animated: true)
        }
        let editProfileViewController = EditProfileViewController(viewModel: viewModel)
        editProfileViewController.onCancel = { [weak self] in
            self?.navigationController.dismiss(animated: true)
        }
        let sheet = UINavigationController(rootViewController: editProfileViewController)
        sheet.modalPresentationStyle = .pageSheet
        navigationController.present(sheet, animated: true)
    }
}
