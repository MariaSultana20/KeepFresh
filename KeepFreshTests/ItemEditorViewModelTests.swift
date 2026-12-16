import XCTest
@testable import KeepFresh

/// Exercises `ItemEditorViewModel`'s validation rules and its Add-vs-Edit
/// save behavior — the same "UIKit-free means testable" pattern
/// `AuthViewModel` already benefits from. Per
/// `claude/KeepFresh-Add-Item-Review-and-Plan.md` item 6: lock this down
/// now, before Edit mode's UI wiring makes any regression here harder to
/// catch by eye than by a failing test.
@MainActor
final class ItemEditorViewModelTests: XCTestCase {

    private func expiryDate(daysFromNow: Int = 5) -> Date {
        Date().addingTimeInterval(TimeInterval(daysFromNow) * 86_400)
    }

    // MARK: - Focus

    func test_shouldAutoFocusName_isTrueInAddMode() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        XCTAssertTrue(viewModel.shouldAutoFocusName)
    }

    func test_shouldAutoFocusName_isFalseInEditMode() {
        let item = Item(name: "Milk", category: "Dairy", quantity: 1, unit: .liter, purchaseDate: nil, expiryDate: expiryDate(), reminderDaysBefore: 1)
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService(), existingItem: item)
        XCTAssertFalse(viewModel.shouldAutoFocusName)
    }

    // MARK: - Quantity stepper

    private func makeAddViewModel() -> ItemEditorViewModel {
        ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
    }

    func test_steppedQuantity_incrementAddsOne() {
        XCTAssertEqual(makeAddViewModel().steppedQuantity(fromText: "2", direction: 1), 3)
    }

    func test_steppedQuantity_decrementSubtractsOne() {
        XCTAssertEqual(makeAddViewModel().steppedQuantity(fromText: "3", direction: -1), 2)
    }

    func test_steppedQuantity_decrementNeverGoesBelowOne() {
        XCTAssertEqual(makeAddViewModel().steppedQuantity(fromText: "1", direction: -1), 1)
        XCTAssertEqual(makeAddViewModel().steppedQuantity(fromText: "1.5", direction: -1), 1)
    }

    func test_steppedQuantity_keepsFraction() {
        XCTAssertEqual(makeAddViewModel().steppedQuantity(fromText: "2.5", direction: 1), 3.5)
    }

    func test_steppedQuantity_invalidOrEmptyTextBecomesOne() {
        XCTAssertEqual(makeAddViewModel().steppedQuantity(fromText: "", direction: 1), 1)
        XCTAssertEqual(makeAddViewModel().steppedQuantity(fromText: "abc", direction: -1), 1)
        XCTAssertEqual(makeAddViewModel().steppedQuantity(fromText: "0", direction: 1), 1)
    }

    func test_steppedQuantity_clampsAtUpperBound() {
        XCTAssertEqual(makeAddViewModel().steppedQuantity(fromText: "999", direction: 1), 999)
    }

    // MARK: - Validation

    func test_validate_emptyName_producesNameError() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        let result = viewModel.validate(name: "   ", category: "Dairy", quantityText: "1", expiryDate: expiryDate())
        XCTAssertNotNil(result.nameError)
        XCTAssertFalse(result.isValid)
    }

    func test_validate_emptyCategory_producesCategoryError() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        let result = viewModel.validate(name: "Milk", category: "   ", quantityText: "1", expiryDate: expiryDate())
        XCTAssertNotNil(result.categoryError)
        XCTAssertFalse(result.isValid)
    }

    func test_validate_zeroQuantity_producesQuantityError() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        let result = viewModel.validate(name: "Milk", category: "Dairy", quantityText: "0", expiryDate: expiryDate())
        XCTAssertNotNil(result.quantityError)
    }

    func test_validate_negativeQuantity_producesQuantityError() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        let result = viewModel.validate(name: "Milk", category: "Dairy", quantityText: "-2", expiryDate: expiryDate())
        XCTAssertNotNil(result.quantityError)
    }

    func test_validate_nonNumericQuantity_producesQuantityError() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        let result = viewModel.validate(name: "Milk", category: "Dairy", quantityText: "abc", expiryDate: expiryDate())
        XCTAssertNotNil(result.quantityError)
    }

    func test_validate_nilExpiryDate_producesExpiryDateError() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        let result = viewModel.validate(name: "Milk", category: "Dairy", quantityText: "1", expiryDate: nil)
        XCTAssertNotNil(result.expiryDateError)
    }

    func test_validate_allFieldsValid_isValid() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        let result = viewModel.validate(name: "Milk", category: "Dairy", quantityText: "1", expiryDate: expiryDate())
        XCTAssertTrue(result.isValid)
    }

    // MARK: - Reminder bounds

    /// Fixed, timezone-stable calendar so day arithmetic is deterministic.
    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        return utcCalendar.date(from: components)!
    }

    func test_maxReminderDaysBefore_isTheDayGap() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        let result = viewModel.maxReminderDaysBefore(
            purchaseDate: date(2026, 11, 14), expiryDate: date(2026, 11, 19), calendar: utcCalendar
        )
        XCTAssertEqual(result, 5)
    }

    func test_maxReminderDaysBefore_sameDay_isZero() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        let result = viewModel.maxReminderDaysBefore(
            purchaseDate: date(2026, 11, 14), expiryDate: date(2026, 11, 14), calendar: utcCalendar
        )
        XCTAssertEqual(result, 0)
    }

    func test_maxReminderDaysBefore_expiryBeforePurchase_clampsToZero() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        let result = viewModel.maxReminderDaysBefore(
            purchaseDate: date(2026, 11, 14), expiryDate: date(2026, 11, 10), calendar: utcCalendar
        )
        XCTAssertEqual(result, 0)
    }

    func test_isReminderValid_withinGap_isTrue() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        XCTAssertTrue(viewModel.isReminderValid(
            daysBefore: 3, purchaseDate: date(2026, 11, 14), expiryDate: date(2026, 11, 19), calendar: utcCalendar
        ))
    }

    func test_isReminderValid_atExactBoundary_isTrue() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        XCTAssertTrue(viewModel.isReminderValid(
            daysBefore: 5, purchaseDate: date(2026, 11, 14), expiryDate: date(2026, 11, 19), calendar: utcCalendar
        ))
    }

    func test_isReminderValid_beyondGap_isFalse() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        XCTAssertFalse(viewModel.isReminderValid(
            daysBefore: 6, purchaseDate: date(2026, 11, 14), expiryDate: date(2026, 11, 19), calendar: utcCalendar
        ))
    }

    // MARK: - Add mode

    func test_addMode_initialValues_areDefaults() {
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())
        XCTAssertFalse(viewModel.isEditing)
        XCTAssertEqual(viewModel.navigationTitle, "Add Item")
        XCTAssertEqual(viewModel.saveButtonTitle, "Add Item")
        XCTAssertEqual(viewModel.initialName, "")
        XCTAssertEqual(viewModel.initialQuantity, 1)
        XCTAssertEqual(viewModel.initialUnit, .piece)
        XCTAssertEqual(viewModel.initialReminderDaysBefore, 7)
        // New items can't be backdated — there should be a floor.
        XCTAssertNotNil(viewModel.minimumExpiryDate)
    }

    func test_addMode_save_createsANewItemWithFreshIdentity() async throws {
        let repository = InMemoryItemRepository()
        let viewModel = ItemEditorViewModel(itemRepository: repository, notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService())

        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { item in
            savedItem = item
            didSave.fulfill()
        }

        viewModel.save(
            name: "Milk", category: "Dairy", quantity: 2, unit: .liter,
            purchaseDate: Date(), expiryDate: expiryDate(), note: "   ", reminderDaysBefore: 3
        )

        await fulfillment(of: [didSave], timeout: 1)

        let saved = try XCTUnwrap(savedItem)
        XCTAssertEqual(saved.name, "Milk")
        XCTAssertEqual(saved.quantity, 2)
        XCTAssertEqual(saved.unit, .liter)
        XCTAssertNil(saved.note) // blank note trims to nil, not an empty string
        // Expiry in 5 days with a 3-day lead time: one reminder is scheduled.
        XCTAssertEqual(saved.notificationIdentifiers, [NotificationScheduling.identifier(for: saved)])

        let stored = try await repository.fetchAll()
        XCTAssertEqual(stored, [saved])
    }

    // MARK: - Edit mode

    func test_editMode_initialValues_comeFromTheExistingItem() {
        let existing = Item(
            name: "Yogurt", category: "Dairy", quantity: 4, unit: .pack,
            purchaseDate: Date(), expiryDate: expiryDate(daysFromNow: -2), // already expired
            note: "Family size", reminderDaysBefore: 1
        )
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), existingItem: existing
        )

        XCTAssertTrue(viewModel.isEditing)
        XCTAssertEqual(viewModel.navigationTitle, "Edit Item")
        XCTAssertEqual(viewModel.saveButtonTitle, "Save Changes")
        XCTAssertEqual(viewModel.initialName, "Yogurt")
        XCTAssertEqual(viewModel.initialQuantity, 4)
        XCTAssertEqual(viewModel.initialUnit, .pack)
        XCTAssertEqual(viewModel.initialNote, "Family size")
        XCTAssertEqual(viewModel.initialReminderDaysBefore, 1)
        // Existing (possibly already-expired) records stay freely editable —
        // no "can't be in the past" floor on the expiry picker.
        XCTAssertNil(viewModel.minimumExpiryDate)
    }

    func test_editMode_save_preservesIdAndCreatedAtAndReschedulesReminder() async throws {
        let existing = Item(
            name: "Yogurt", category: "Dairy", expiryDate: expiryDate(),
            notificationIdentifiers: ["expiry.abc.2026-09-20"],
            createdAt: Date().addingTimeInterval(-86_400)
        )
        let repository = InMemoryItemRepository(seedItems: [existing])
        let viewModel = ItemEditorViewModel(
            itemRepository: repository, notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), existingItem: existing
        )

        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { item in
            savedItem = item
            didSave.fulfill()
        }

        viewModel.save(
            name: "Whole Milk Yogurt", category: "Dairy", quantity: 1, unit: .piece,
            purchaseDate: Date(), expiryDate: expiryDate(daysFromNow: 10), note: "", reminderDaysBefore: 7
        )

        await fulfillment(of: [didSave], timeout: 1)

        let saved = try XCTUnwrap(savedItem)
        XCTAssertEqual(saved.id, existing.id)
        XCTAssertEqual(saved.createdAt, existing.createdAt)
        // The old reminder is replaced by one keyed to the new expiry date.
        XCTAssertEqual(saved.notificationIdentifiers, [NotificationScheduling.identifier(for: saved)])
        XCTAssertEqual(saved.name, "Whole Milk Yogurt") // every other field is replaced

        let stored = try await repository.fetchAll()
        XCTAssertEqual(stored.count, 1) // updates in place, doesn't duplicate
    }

    func test_editMode_save_keepsOpenedInfo() async throws {
        let openedAt = Date().addingTimeInterval(-86_400)
        let existing = Item(
            name: "Milk", category: "Dairy", expiryDate: expiryDate(daysFromNow: 20),
            openedAt: openedAt, openedShelfLifeDays: 7
        )
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(seedItems: [existing]),
            notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), existingItem: existing
        )

        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { item in
            savedItem = item
            didSave.fulfill()
        }

        // Editing the printed date keeps the opened info.
        viewModel.save(
            name: "Milk", category: "Dairy", quantity: 1, unit: .piece,
            purchaseDate: Date(), expiryDate: expiryDate(daysFromNow: 25), note: "", reminderDaysBefore: 1
        )
        await fulfillment(of: [didSave], timeout: 1)

        let saved = try XCTUnwrap(savedItem)
        XCTAssertEqual(saved.openedAt, openedAt)
        XCTAssertEqual(saved.openedShelfLifeDays, 7)
    }

    // MARK: - Product photo

    private let stubPhoto = Data([0xFF, 0xD8, 0xFF]) // JPEG header bytes — stand-in photo

    func test_addMode_save_attachesFetchedPhoto() async throws {
        let repository = InMemoryItemRepository()
        let imageService = InMemoryProductImageService(stubbedImageData: stubPhoto)
        let viewModel = ItemEditorViewModel(
            itemRepository: repository, notificationService: InMemoryNotificationService(), productImageService: imageService
        )

        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { savedItem = $0; didSave.fulfill() }

        viewModel.save(
            name: "Nutella", category: "Pantry", quantity: 1, unit: .piece,
            purchaseDate: Date(), expiryDate: expiryDate(), note: "", reminderDaysBefore: 3
        )
        await fulfillment(of: [didSave], timeout: 1)

        XCTAssertEqual(try XCTUnwrap(savedItem).imageData, stubPhoto)
        XCTAssertEqual(imageService.requestedNames, ["Nutella"]) // looked up by trimmed name
    }

    func test_addMode_save_withNoPhotoFound_leavesImageNilAndStillSaves() async throws {
        let repository = InMemoryItemRepository()
        let viewModel = ItemEditorViewModel(
            itemRepository: repository, notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService() // nil stub → "no match"
        )

        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { savedItem = $0; didSave.fulfill() }

        viewModel.save(
            name: "Totally Made Up Product", category: "Other", quantity: 1, unit: .piece,
            purchaseDate: Date(), expiryDate: expiryDate(), note: "", reminderDaysBefore: 3
        )
        await fulfillment(of: [didSave], timeout: 1)

        XCTAssertNil(try XCTUnwrap(savedItem).imageData)
        let stored = try await repository.fetchAll()
        XCTAssertEqual(stored.count, 1) // the missing photo didn't block the save
    }

    func test_editMode_save_sameNameWithNoPhotoFound_preservesExistingPhoto() async throws {
        let existing = Item(
            name: "Yogurt", category: "Dairy", expiryDate: expiryDate(), imageData: stubPhoto
        )
        let repository = InMemoryItemRepository(seedItems: [existing])
        let viewModel = ItemEditorViewModel(
            itemRepository: repository, notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), // nil stub → "no match"
            existingItem: existing
        )

        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { savedItem = $0; didSave.fulfill() }

        viewModel.save(
            name: "yogurt", category: "Dairy", quantity: 1, unit: .piece,
            purchaseDate: Date(), expiryDate: expiryDate(daysFromNow: 10), note: "", reminderDaysBefore: 7
        )
        await fulfillment(of: [didSave], timeout: 1)

        // A miss for the same product must not wipe the photo it already had.
        XCTAssertEqual(try XCTUnwrap(savedItem).imageData, stubPhoto)
    }

    func test_editMode_save_renamedWithNoPhotoFound_clearsOldPhoto() async throws {
        let existing = Item(
            name: "Milk", category: "Dairy", expiryDate: expiryDate(), imageData: stubPhoto
        )
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(seedItems: [existing]),
            notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), // nil stub → "no match"
            existingItem: existing
        )

        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { savedItem = $0; didSave.fulfill() }

        viewModel.save(
            name: "Garden Hose", category: "Other", quantity: 1, unit: .piece,
            purchaseDate: Date(), expiryDate: expiryDate(daysFromNow: 10), note: "", reminderDaysBefore: 7
        )
        await fulfillment(of: [didSave], timeout: 1)

        // The milk picture no longer describes the item: show the category icon.
        XCTAssertNil(try XCTUnwrap(savedItem).imageData)
    }

    // MARK: - User photo

    private let userPhoto = Data([0x89, 0x50, 0x4E, 0x47]) // PNG header bytes — stand-in user photo

    func test_editMode_save_withUserPhoto_keepsItAndSkipsAutomaticLookup() async throws {
        let existing = Item(
            name: "Milk", category: "Dairy", expiryDate: expiryDate(), imageData: userPhoto, hasUserPhoto: true
        )
        let imageService = InMemoryProductImageService(stubbedImageData: stubPhoto) // catalog would match
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(seedItems: [existing]),
            notificationService: InMemoryNotificationService(),
            productImageService: imageService,
            existingItem: existing
        )

        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { savedItem = $0; didSave.fulfill() }

        // Renamed too: a rename clears an automatic picture, never the user's own.
        viewModel.save(
            name: "Oat Milk", category: "Dairy", quantity: 1, unit: .piece,
            purchaseDate: Date(), expiryDate: expiryDate(daysFromNow: 10), note: "", reminderDaysBefore: 7
        )
        await fulfillment(of: [didSave], timeout: 1)

        let saved = try XCTUnwrap(savedItem)
        XCTAssertEqual(saved.imageData, userPhoto)
        XCTAssertTrue(saved.hasUserPhoto)
        XCTAssertEqual(imageService.requestedNames, [])
    }

    private func saveAndWait(_ viewModel: ItemEditorViewModel, name: String) async throws -> Item {
        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { savedItem = $0; didSave.fulfill() }
        viewModel.save(
            name: name, category: "Dairy", quantity: 1, unit: .piece,
            purchaseDate: Date(), expiryDate: expiryDate(daysFromNow: 10), note: "", reminderDaysBefore: 7
        )
        await fulfillment(of: [didSave], timeout: 1)
        return try XCTUnwrap(savedItem)
    }

    func test_initialUserPhoto_isOnlyTheUsersOwnPhoto() {
        let automatic = Item(name: "Milk", category: "Dairy", expiryDate: expiryDate(), imageData: stubPhoto)
        let own = Item(name: "Milk", category: "Dairy", expiryDate: expiryDate(), imageData: userPhoto, hasUserPhoto: true)

        let automaticVM = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService(), existingItem: automatic)
        let ownVM = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: InMemoryProductImageService(), existingItem: own)

        XCTAssertNil(automaticVM.userPhotoData)
        XCTAssertFalse(automaticVM.canRemovePhoto)
        XCTAssertEqual(ownVM.userPhotoData, userPhoto)
        XCTAssertTrue(ownVM.canRemovePhoto)
    }

    func test_choosePhoto_forwardsTheSourceToTheCoordinator() {
        let viewModel = makeAddViewModel()
        var requested: [ItemPhotoSource] = []
        viewModel.onChoosePhoto = { requested.append($0) }

        viewModel.choosePhoto(from: .camera)
        viewModel.choosePhoto(from: .library)

        XCTAssertEqual(requested, [.camera, .library])
    }

    func test_addMode_save_withUserPhoto_savesItInsteadOfAutomaticPicture() async throws {
        let imageService = InMemoryProductImageService(stubbedImageData: stubPhoto)
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: imageService)

        viewModel.setUserPhoto(userPhoto)
        let saved = try await saveAndWait(viewModel, name: "Milk")

        XCTAssertEqual(saved.imageData, userPhoto)
        XCTAssertTrue(saved.hasUserPhoto)
        XCTAssertEqual(imageService.requestedNames, [])
    }

    func test_editMode_removeUserPhoto_bringsBackTheAutomaticPicture() async throws {
        let existing = Item(name: "Milk", category: "Dairy", expiryDate: expiryDate(), imageData: userPhoto, hasUserPhoto: true)
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(seedItems: [existing]), notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(stubbedImageData: stubPhoto), existingItem: existing
        )

        viewModel.removeUserPhoto()
        XCTAssertFalse(viewModel.canRemovePhoto)
        let saved = try await saveAndWait(viewModel, name: "Milk")

        XCTAssertEqual(saved.imageData, stubPhoto)
        XCTAssertFalse(saved.hasUserPhoto)
    }

    func test_editMode_removeUserPhoto_withNoCatalogMatch_showsCategoryIcon() async throws {
        let existing = Item(name: "Milk", category: "Dairy", expiryDate: expiryDate(), imageData: userPhoto, hasUserPhoto: true)
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(seedItems: [existing]), notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), existingItem: existing // nil stub → "no match"
        )

        viewModel.removeUserPhoto()
        let saved = try await saveAndWait(viewModel, name: "Milk")

        // The removed photo must not survive as if it were the automatic one.
        XCTAssertNil(saved.imageData)
        XCTAssertFalse(saved.hasUserPhoto)
    }

    func test_automaticPhotoData_usesTheCurrentName() async {
        let imageService = InMemoryProductImageService(stubbedImageData: stubPhoto)
        let viewModel = ItemEditorViewModel(itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(), productImageService: imageService)

        let preview = await viewModel.automaticPhotoData(forName: "  Oat Milk ")
        let empty = await viewModel.automaticPhotoData(forName: "   ")

        XCTAssertEqual(preview, stubPhoto)
        XCTAssertNil(empty)
        XCTAssertEqual(imageService.requestedNames, ["Oat Milk"])
    }

    // MARK: Defaults from Settings

    func test_addMode_usesDefaultsFromSettings() {
        var settings = AppSettings()
        settings.defaultUnit = .kilogram
        settings.defaultReminderDaysBefore = 3
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), settings: settings
        )
        XCTAssertEqual(viewModel.initialUnit, .kilogram)
        XCTAssertEqual(viewModel.initialReminderDaysBefore, 3)
    }

    func test_editMode_keepsItemValuesOverSettings() {
        var settings = AppSettings()
        settings.defaultUnit = .kilogram
        settings.defaultReminderDaysBefore = 3
        let item = Item(name: "Milk", category: "Dairy", unit: .liter, expiryDate: Date(), reminderDaysBefore: 1)
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), existingItem: item, settings: settings
        )
        XCTAssertEqual(viewModel.initialUnit, .liter)
        XCTAssertEqual(viewModel.initialReminderDaysBefore, 1)
    }

    // MARK: Batch hint

    private let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func day(_ month: Int, _ day: Int) -> Date {
        utc.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    private func milk(expiring date: Date) -> Item {
        Item(name: "Milk", category: "Dairy", quantity: 1, unit: .liter, expiryDate: date, reminderDaysBefore: 1)
    }

    private func loadedAddViewModel(with items: [Item]) async -> ItemEditorViewModel {
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(seedItems: items),
            notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService()
        )
        await viewModel.loadExistingItems()
        return viewModel
    }

    func test_batchHint_countsBatchesAndNamesTheSoonestDate() async {
        let viewModel = await loadedAddViewModel(with: [milk(expiring: day(12, 20)), milk(expiring: day(12, 18))])
        let hint = viewModel.batchHint(forName: "  milk ", calendar: utc, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(hint, "You have 2 Milk · next Dec 18")
    }

    func test_batchHint_forOneBatch_saysWhenItExpires() async {
        let viewModel = await loadedAddViewModel(with: [milk(expiring: day(12, 20))])
        let hint = viewModel.batchHint(forName: "Milk", calendar: utc, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(hint, "You already have Milk · expires Dec 20")
    }

    func test_batchHint_isNilForBlankOrUnknownNames() async {
        let viewModel = await loadedAddViewModel(with: [milk(expiring: day(12, 20))])
        XCTAssertNil(viewModel.batchHint(forName: ""))
        XCTAssertNil(viewModel.batchHint(forName: "Bread"))
        // Plurals are different products, as in the Items list.
        XCTAssertNil(viewModel.batchHint(forName: "Milks"))
    }

    func test_batchHint_isNeverShownInEditMode() async {
        let existing = milk(expiring: day(12, 20))
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(seedItems: [existing, milk(expiring: day(12, 22))]),
            notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(),
            existingItem: existing
        )
        await viewModel.loadExistingItems()
        XCTAssertTrue(viewModel.existingItems.isEmpty)
        XCTAssertNil(viewModel.batchHint(forName: "Milk"))
    }

    // MARK: Merge on save

    func test_saveDecision_asksToMergeOnlyWhenNameDayAndUnitMatch() async {
        let existing = milk(expiring: day(12, 20))
        let viewModel = await loadedAddViewModel(with: [existing])
        // Same key (case/spacing folded), same day at another hour, same unit.
        let sameDayLater = day(12, 20).addingTimeInterval(3 * 3600)
        XCTAssertEqual(viewModel.saveDecision(name: " MILK", unit: .liter, expiryDate: sameDayLater, calendar: utc), .askMerge(existing: existing))
        XCTAssertEqual(viewModel.saveDecision(name: "Milk", unit: .milliliter, expiryDate: day(12, 20), calendar: utc), .save)
        XCTAssertEqual(viewModel.saveDecision(name: "Milk", unit: .liter, expiryDate: day(12, 21), calendar: utc), .save)
        XCTAssertEqual(viewModel.saveDecision(name: "Oat Milk", unit: .liter, expiryDate: day(12, 20), calendar: utc), .save)
    }

    func test_saveDecision_isAlwaysSaveInEditMode() async {
        let existing = milk(expiring: day(12, 20))
        let twin = milk(expiring: day(12, 20))
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(seedItems: [existing, twin]),
            notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(),
            existingItem: existing
        )
        await viewModel.loadExistingItems()
        XCTAssertEqual(viewModel.saveDecision(name: "Milk", unit: .liter, expiryDate: day(12, 20), calendar: utc), .save)
    }

    /// An Add-mode view model that has loaded a repository holding `existing`.
    private func mergeScenario(existing: Item) async -> (ItemEditorViewModel, InMemoryItemRepository) {
        let repository = InMemoryItemRepository(seedItems: [existing])
        let viewModel = ItemEditorViewModel(
            itemRepository: repository, notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService()
        )
        await viewModel.loadExistingItems()
        return (viewModel, repository)
    }

    private func requestMilkSave(_ viewModel: ItemEditorViewModel, quantity: Double, expiring date: Date) {
        viewModel.requestSave(
            name: "milk", category: "Dairy", quantity: quantity, unit: .liter, purchaseDate: Date(),
            expiryDate: date, note: "new note", reminderDaysBefore: 0
        )
    }

    func test_mergePendingSave_addsTheQuantityAndKeepsTheExistingBatch() async throws {
        let date = expiryDate()
        var existing = milk(expiring: date)
        existing.quantity = 2
        existing.note = "top shelf"
        existing.notificationIdentifiers = ["expiry.kept"]
        let (viewModel, repository) = await mergeScenario(existing: existing)

        var asked: (Item, Double, Item.Unit)?
        viewModel.onAskMerge = { asked = ($0, $1, $2) }
        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { savedItem = $0; didSave.fulfill() }

        requestMilkSave(viewModel, quantity: 1.5, expiring: date)
        XCTAssertEqual(asked?.0, existing)
        XCTAssertEqual(asked?.1, 1.5)
        XCTAssertEqual(asked?.2, .liter)

        viewModel.mergePendingSave()
        await fulfillment(of: [didSave], timeout: 1)

        let merged = try XCTUnwrap(savedItem)
        XCTAssertEqual(merged.id, existing.id)
        XCTAssertEqual(merged.quantity, 3.5)
        XCTAssertEqual(merged.note, "top shelf")
        XCTAssertEqual(merged.reminderDaysBefore, existing.reminderDaysBefore)
        XCTAssertEqual(merged.notificationIdentifiers, ["expiry.kept"])
        let stored = try await repository.fetchAll()
        XCTAssertEqual(stored, [merged])
    }

    func test_savePendingSeparately_addsANewBatch() async throws {
        let date = expiryDate()
        let existing = milk(expiring: date)
        let (viewModel, repository) = await mergeScenario(existing: existing)
        viewModel.onAskMerge = { _, _, _ in }
        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { savedItem = $0; didSave.fulfill() }

        requestMilkSave(viewModel, quantity: 1, expiring: date)
        viewModel.savePendingSeparately()
        await fulfillment(of: [didSave], timeout: 1)

        let saved = try XCTUnwrap(savedItem)
        XCTAssertNotEqual(saved.id, existing.id)
        let stored = try await repository.fetchAll()
        XCTAssertEqual(stored.count, 2)
    }

    func test_cancelPendingSave_savesNothing() async throws {
        let date = expiryDate()
        let existing = milk(expiring: date)
        let (viewModel, repository) = await mergeScenario(existing: existing)
        viewModel.onAskMerge = { _, _, _ in }
        viewModel.onSaved = { _ in XCTFail("Cancel must not save") }

        requestMilkSave(viewModel, quantity: 1, expiring: date)
        viewModel.cancelPendingSave()
        // Answering again after Cancel does nothing either.
        viewModel.mergePendingSave()
        viewModel.savePendingSeparately()

        let stored = try await repository.fetchAll()
        XCTAssertEqual(stored, [existing])
        XCTAssertFalse(viewModel.isLoading)
    }

    func test_requestSave_withoutAMatch_savesWithoutAsking() async throws {
        let (viewModel, repository) = await mergeScenario(existing: milk(expiring: expiryDate(daysFromNow: 9)))
        viewModel.onAskMerge = { _, _, _ in XCTFail("Different day: no question") }
        let didSave = expectation(description: "onSaved")
        viewModel.onSaved = { _ in didSave.fulfill() }

        requestMilkSave(viewModel, quantity: 1, expiring: expiryDate(daysFromNow: 5))
        await fulfillment(of: [didSave], timeout: 1)

        let stored = try await repository.fetchAll()
        XCTAssertEqual(stored.count, 2)
    }

    // MARK: Prefill (Buy Again)

    func test_buyAgainPrefill_copiesTheProductButNeverTheExpiry() {
        var source = Item(
            name: "Oat Milk", category: "Dairy", quantity: 2, unit: .liter,
            purchaseDate: day(11, 1), expiryDate: day(11, 20), note: "Top shelf", reminderDaysBefore: 3
        )
        source.imageData = Data([1, 2, 3])
        source.hasUserPhoto = true
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), prefill: ItemPrefill(buyingAgain: source)
        )

        XCTAssertFalse(viewModel.isEditing)
        XCTAssertEqual(viewModel.initialName, "Oat Milk")
        XCTAssertEqual(viewModel.initialCategory, "Dairy")
        XCTAssertEqual(viewModel.initialQuantity, 2)
        XCTAssertEqual(viewModel.initialUnit, .liter)
        XCTAssertEqual(viewModel.userPhotoData, Data([1, 2, 3]))
        // A new purchase: today's dates, empty note, the usual reminder.
        XCTAssertTrue(Calendar.current.isDateInToday(viewModel.initialExpiryDate))
        XCTAssertTrue(Calendar.current.isDateInToday(viewModel.initialPurchaseDate))
        XCTAssertEqual(viewModel.initialNote, "")
        XCTAssertEqual(viewModel.initialReminderDaysBefore, AppSettings().defaultReminderDaysBefore)
    }

    func test_buyAgainPrefill_skipsTheAutomaticPicture() {
        var source = milk(expiring: day(11, 20))
        source.imageData = Data([9])
        source.hasUserPhoto = false
        XCTAssertNil(ItemPrefill(buyingAgain: source).userPhoto)
    }

    func test_prefill_isIgnoredInEditMode() {
        let existing = milk(expiring: day(12, 20))
        var other = milk(expiring: day(12, 25))
        other.name = "Bread"
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), existingItem: existing,
            prefill: ItemPrefill(buyingAgain: other)
        )
        XCTAssertEqual(viewModel.initialName, "Milk")
    }

    // MARK: - Already opened

    func test_alreadyOpenedOption_onlyInAddMode() {
        XCTAssertTrue(makeAddViewModel().showsAlreadyOpenedOption)
        let item = Item(name: "Milk", category: "Dairy", expiryDate: expiryDate())
        let editing = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), existingItem: item
        )
        XCTAssertFalse(editing.showsAlreadyOpenedOption)
    }

    func test_suggestedOpenedDays_remembersThenCatalogThenCategory() {
        var settings = AppSettings()
        settings.openedDaysByNameKey[ItemNameKey.key(for: "Oat Milk")] = 4
        let catalog = ProductCatalog(entries: [
            ProductCatalog.Entry(id: "ketchup", name: "Ketchup", category: "Pantry", synonyms: [], image: nil, openedDays: 180),
        ])
        let viewModel = ItemEditorViewModel(
            itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService(),
            productImageService: InMemoryProductImageService(), settings: settings, catalog: { catalog }
        )
        XCTAssertEqual(viewModel.suggestedOpenedDays(name: " oat milk ", category: "Dairy"), 4)
        XCTAssertEqual(viewModel.suggestedOpenedDays(name: "Ketchup", category: "Pantry"), 180)
        XCTAssertEqual(viewModel.suggestedOpenedDays(name: "Mystery", category: "Meat & Seafood"), 2)
    }

    func test_requestSave_alreadyOpened_savesOpenedAndNeverAsksToMerge() async throws {
        let date = expiryDate(daysFromNow: 20)
        let existing = milk(expiring: date)
        let (viewModel, repository) = await mergeScenario(existing: existing)
        var askedMerge = false
        viewModel.onAskMerge = { _, _, _ in askedMerge = true }
        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { savedItem = $0; didSave.fulfill() }

        let openedAt = Date()
        viewModel.requestSave(
            name: "milk", category: "Dairy", quantity: 1, unit: .liter, purchaseDate: Date(),
            expiryDate: date, note: "", reminderDaysBefore: 0,
            opened: .init(openedAt: openedAt, days: 5)
        )
        await fulfillment(of: [didSave], timeout: 1)

        XCTAssertFalse(askedMerge)
        let saved = try XCTUnwrap(savedItem)
        XCTAssertEqual(saved.openedAt, openedAt)
        XCTAssertEqual(saved.openedShelfLifeDays, 5)
        XCTAssertEqual(saved.expiryDate, date, "The printed date is kept")
        XCTAssertNotEqual(saved.id, existing.id)
        XCTAssertEqual(saved.notificationIdentifiers, [NotificationScheduling.identifier(for: saved)])
        XCTAssertLessThan(saved.effectiveExpiryDate, date, "The opened date now sets the deadline")
        let count = try await repository.fetchAll().count
        XCTAssertEqual(count, 2)
    }

    func test_save_withoutOpened_staysSealed() async throws {
        let viewModel = makeAddViewModel()
        let didSave = expectation(description: "onSaved")
        var savedItem: Item?
        viewModel.onSaved = { savedItem = $0; didSave.fulfill() }
        viewModel.save(
            name: "Milk", category: "Dairy", quantity: 1, unit: .liter,
            purchaseDate: Date(), expiryDate: expiryDate(), note: "", reminderDaysBefore: 0
        )
        await fulfillment(of: [didSave], timeout: 1)
        XCTAssertFalse(try XCTUnwrap(savedItem).isOpened)
    }
}

