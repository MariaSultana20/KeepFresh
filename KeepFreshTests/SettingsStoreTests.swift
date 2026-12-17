import XCTest
@testable import KeepFresh

@MainActor
final class SettingsStoreTests: XCTestCase {

    private var defaults: UserDefaults!
    private let suiteName = "SettingsStoreTests"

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

    func test_freshStore_usesDefaults() {
        let store = UserDefaultsSettingsStore(defaults: defaults)

        XCTAssertEqual(store.settings, AppSettings())
        XCTAssertEqual(store.settings.defaultReminderDaysBefore, 7)
        XCTAssertEqual(store.settings.reminderTime, ReminderTime(hour: 9, minute: 0))
        XCTAssertEqual(store.settings.expiringSoonDays, 7)
        XCTAssertEqual(store.settings.defaultUnit, .piece)
        XCTAssertEqual(store.settings.appearance, .system)
    }

    func test_update_persistsAcrossStoreInstances() {
        let store = UserDefaultsSettingsStore(defaults: defaults)
        store.update {
            $0.defaultReminderDaysBefore = 3
            $0.reminderTime = ReminderTime(hour: 18, minute: 30)
            $0.defaultUnit = .gram
            $0.appearance = .dark
        }

        let reloaded = UserDefaultsSettingsStore(defaults: defaults)

        XCTAssertEqual(reloaded.settings, store.settings)
        XCTAssertEqual(reloaded.settings.reminderTime, ReminderTime(hour: 18, minute: 30))
    }

    func test_decoding_blobMissingKeys_fillsDefaults() throws {
        let json = #"{"defaultReminderDaysBefore": 14}"#
        defaults.set(Data(json.utf8), forKey: UserDefaultsSettingsStore.defaultKey)

        let store = UserDefaultsSettingsStore(defaults: defaults)

        XCTAssertEqual(store.settings.defaultReminderDaysBefore, 14)
        XCTAssertEqual(store.settings.expiringSoonDays, 7)
        XCTAssertEqual(store.settings.appearance, .system)
    }

    func test_decoding_unknownEnumValue_fallsBackToDefault() throws {
        let json = #"{"defaultUnit": "bushel", "appearance": "sepia", "expiringSoonDays": 5}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))

        XCTAssertEqual(settings.defaultUnit, .piece)
        XCTAssertEqual(settings.appearance, .system)
        XCTAssertEqual(settings.expiringSoonDays, 5)
    }

    func test_reminderStyle_defaultsToPerItemAndRoundTrips() throws {
        XCTAssertEqual(AppSettings().reminderStyle, .perItem)

        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"expiringSoonDays": 5}"#.utf8))
        XCTAssertEqual(old.reminderStyle, .perItem)

        let unknown = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"reminderStyle": "weekly"}"#.utf8))
        XCTAssertEqual(unknown.reminderStyle, .perItem)

        var settings = AppSettings()
        settings.reminderStyle = .dailySummary
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded.reminderStyle, .dailySummary)
    }

    func test_progressPeriod_defaultsToMonthAndRoundTrips() throws {
        XCTAssertEqual(AppSettings().progressPeriod, .month)

        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"expiringSoonDays": 5}"#.utf8))
        XCTAssertEqual(old.progressPeriod, .month)

        let unknown = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"progressPeriod": "decade"}"#.utf8))
        XCTAssertEqual(unknown.progressPeriod, .month)

        var settings = AppSettings()
        settings.progressPeriod = .year
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded.progressPeriod, .year)
    }

    func test_corruptBlob_startsFromDefaults() {
        defaults.set(Data("not json".utf8), forKey: UserDefaultsSettingsStore.defaultKey)

        XCTAssertEqual(UserDefaultsSettingsStore(defaults: defaults).settings, AppSettings())
    }

    func test_changes_deliversToEverySubscriber() async {
        let store = InMemorySettingsStore()
        var first = store.changes().makeAsyncIterator()
        var second = store.changes().makeAsyncIterator()

        // Each stream starts with the current value.
        let firstInitial = await first.next()
        let secondInitial = await second.next()
        XCTAssertEqual(firstInitial, AppSettings())
        XCTAssertEqual(secondInitial, AppSettings())

        store.update { $0.expiringSoonDays = 3 }

        let firstChange = await first.next()
        let secondChange = await second.next()
        XCTAssertEqual(firstChange?.expiringSoonDays, 3)
        XCTAssertEqual(secondChange?.expiringSoonDays, 3)
    }

    func test_reset_restoresDefaultsAndPersists() {
        let store = UserDefaultsSettingsStore(defaults: defaults)
        store.update { $0.expiringSoonDays = 14 }

        store.reset()

        XCTAssertEqual(store.settings, AppSettings())
        XCTAssertEqual(UserDefaultsSettingsStore(defaults: defaults).settings, AppSettings())
    }

    func test_reminderTime_clampsOutOfRangeValues() {
        XCTAssertEqual(ReminderTime(hour: 25, minute: -5), ReminderTime(hour: 23, minute: 0))
    }
}
