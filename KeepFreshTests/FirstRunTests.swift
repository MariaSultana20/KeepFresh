import UIKit
import XCTest
@testable import KeepFresh

@MainActor
final class FirstRunStoreTests: XCTestCase {

    private var defaults: UserDefaults!
    private let suiteName = "FirstRunStoreTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func test_newInstall_hasSeenNothing() {
        let store = UserDefaultsFirstRunStore(defaults: defaults)

        XCTAssertFalse(store.hasSeenWelcome)
        XCTAssertFalse(store.hasOfferedReminders)
    }

    func test_flags_persistAcrossLaunches_andResetTogether() {
        let store = UserDefaultsFirstRunStore(defaults: defaults)
        store.hasSeenWelcome = true
        store.hasOfferedReminders = true

        let nextLaunch = UserDefaultsFirstRunStore(defaults: defaults)
        XCTAssertTrue(nextLaunch.hasSeenWelcome)
        XCTAssertTrue(nextLaunch.hasOfferedReminders)

        nextLaunch.reset()
        XCTAssertFalse(UserDefaultsFirstRunStore(defaults: defaults).hasSeenWelcome)
        XCTAssertFalse(UserDefaultsFirstRunStore(defaults: defaults).hasOfferedReminders)
    }
}

@MainActor
final class ReminderOfferServiceTests: XCTestCase {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private let milk = Item(name: "Milk", category: "Dairy", expiryDate: Date(), reminderDaysBefore: 1)

    private func reminder(for items: [Item], day: Int = 3) -> PlannedReminder {
        PlannedReminder(
            id: "reminder.\(day)",
            fireDate: calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: 9))!,
            title: "", body: "", itemIDs: items.map(\.id),
            categoryID: ReminderCategory.item, threadID: ReminderCategory.thread
        )
    }

    private func makeService(
        items: [Item], permission: NotificationPermissionStatus = .notSetUp,
        firstRun: InMemoryFirstRunStore? = nil
    ) -> ReminderOfferService {
        ReminderOfferService(
            itemRepository: InMemoryItemRepository(seedItems: items),
            permissionProvider: FakeNotificationPermissionProvider(current: permission),
            firstRunStore: firstRun ?? InMemoryFirstRunStore(), calendar: calendar, locale: Locale(identifier: "en_US")
        )
    }

    func test_firstReminder_offersWithTheItemAndDate() async throws {
        let offer = try await makeService(items: [milk]).offer(for: [reminder(for: [milk])])

        XCTAssertEqual(offer?.title, "Get a reminder before Milk expires?")
        let message = try XCTUnwrap(offer?.message)
        XCTAssertTrue(message.contains("January 3 at 9:00"), message)
    }

    func test_severalReminders_offersForTheSoonest() async throws {
        let bread = Item(name: "Bread", category: "Bakery", expiryDate: Date(), reminderDaysBefore: 1)
        let offer = try await makeService(items: [milk, bread])
            .offer(for: [reminder(for: [milk], day: 9), reminder(for: [bread], day: 5)])

        XCTAssertEqual(offer?.title, "Get a reminder before Bread expires?")
    }

    func test_summaryOfSeveralItems_usesGeneralWords() async throws {
        let bread = Item(name: "Bread", category: "Bakery", expiryDate: Date(), reminderDaysBefore: 1)
        let offer = try await makeService(items: [milk, bread]).offer(for: [reminder(for: [milk, bread])])

        XCTAssertEqual(offer?.title, "Get a reminder before things expire?")
    }

    func test_nothingPlanned_noOffer() async throws {
        let offer = try await makeService(items: [milk]).offer(for: [])
        XCTAssertNil(offer)
    }

    func test_permissionAlreadyAnswered_noOffer() async throws {
        for status in [NotificationPermissionStatus.on, .off] {
            let offer = try await makeService(items: [milk], permission: status).offer(for: [reminder(for: [milk])])
            XCTAssertNil(offer, "\(status)")
        }
    }

    func test_offeredBefore_noOffer() async throws {
        let service = makeService(items: [milk])
        service.markOffered()

        let offer = try await service.offer(for: [reminder(for: [milk])])
        XCTAssertNil(offer)
    }
}

/// The welcome's words must fit without scrolling, whatever the picture has
/// to give up for them.
@MainActor
final class WelcomeLayoutTests: XCTestCase {

    /// An iPhone SE, below its status bar.
    private let smallScreen = CGSize(width: 375, height: 647)
    private let regularScreen = CGSize(width: 402, height: 780)

    func test_smallScreen_shrinksThePicture_soTheTextFits() throws {
        let (scrollView, hero) = try layOut(smallScreen, textSize: .large)

        XCTAssertLessThanOrEqual(scrollView.contentSize.height, scrollView.bounds.height)
        XCTAssertEqual(hero.size, WelcomeHeroView.sizes.last)
        XCTAssertEqual(hero.superview?.isHidden, false)
    }

    func test_smallScreenWithLargeText_dropsThePicture() throws {
        let (scrollView, hero) = try layOut(smallScreen, textSize: .extraExtraExtraLarge)

        XCTAssertLessThanOrEqual(scrollView.contentSize.height, scrollView.bounds.height)
        XCTAssertEqual(hero.superview?.isHidden, true)
    }

    func test_regularScreen_keepsTheFullPicture() throws {
        let (_, hero) = try layOut(regularScreen, textSize: .large)

        XCTAssertEqual(hero.size, WelcomeHeroView.sizes.first)
        XCTAssertEqual(hero.superview?.isHidden, false)
    }

    private func layOut(
        _ size: CGSize, textSize: UIContentSizeCategory
    ) throws -> (UIScrollView, WelcomeHeroView) {
        let controller = WelcomeViewController()
        controller.traitOverrides.preferredContentSizeCategory = textSize
        controller.view.frame = CGRect(origin: .zero, size: size)
        // Fitting the picture asks for a second pass, as it does on screen.
        for _ in 0..<2 {
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
        }
        let scrollView = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? UIScrollView }.first)
        return (scrollView, try XCTUnwrap(find(WelcomeHeroView.self, in: controller.view)))
    }

    private func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        (view as? T) ?? view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }
}
