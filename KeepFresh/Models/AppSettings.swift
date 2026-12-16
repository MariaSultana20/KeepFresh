import Foundation

/// App-wide preferences the user picks in Settings.
///
/// Stored as one JSON blob by `UserDefaultsSettingsStore`. Decoding falls back
/// to the default for every missing key, so a blob saved by an older build (or
/// a field added later) never fails to load.
struct AppSettings: Codable, Equatable {
    /// Reminder lead time pre-selected for new items (0 = on the expiry day).
    var defaultReminderDaysBefore = 7
    /// Time of day every expiry reminder fires.
    var reminderTime = ReminderTime.default
    /// Items expiring within this many days count as "Expiring Soon".
    var expiringSoonDays = 7
    /// Unit pre-selected for new items.
    var defaultUnit: Item.Unit = .piece
    var appearance: Appearance = .system
    /// The period Home's Progress card summarises.
    var progressPeriod: ProgressPeriod = .month
    /// Days a product lasts once opened, remembered per `ItemNameKey` the
    /// last time the user marked it as opened — their own figure beats any
    /// catalog suggestion next time.
    var openedDaysByNameKey: [String: Int] = [:]
    /// One notification per item, or one a day listing them all.
    var reminderStyle: ReminderStyle = .perItem

    static let defaultReminderOptions = [0, 1, 3, 7, 14, 30]
    static let expiringSoonOptions = [3, 5, 7, 14]

    init() {}

    enum Appearance: String, Codable, CaseIterable {
        case system, light, dark
    }

    enum ReminderStyle: String, Codable, CaseIterable {
        case perItem, dailySummary
    }

    private enum CodingKeys: String, CodingKey {
        case defaultReminderDaysBefore, reminderTime, expiringSoonDays, defaultUnit, appearance, progressPeriod
        case openedDaysByNameKey, reminderStyle
    }

    init(from decoder: Decoder) throws {
        let defaults = AppSettings()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        defaultReminderDaysBefore = try container.decodeIfPresent(Int.self, forKey: .defaultReminderDaysBefore)
            ?? defaults.defaultReminderDaysBefore
        reminderTime = try container.decodeIfPresent(ReminderTime.self, forKey: .reminderTime)
            ?? defaults.reminderTime
        expiringSoonDays = try container.decodeIfPresent(Int.self, forKey: .expiringSoonDays)
            ?? defaults.expiringSoonDays
        // An unknown raw value (e.g. a unit removed in a later build) falls back too.
        defaultUnit = (try? container.decodeIfPresent(Item.Unit.self, forKey: .defaultUnit)) ?? defaults.defaultUnit
        appearance = (try? container.decodeIfPresent(Appearance.self, forKey: .appearance)) ?? defaults.appearance
        progressPeriod = (try? container.decodeIfPresent(ProgressPeriod.self, forKey: .progressPeriod))
            ?? defaults.progressPeriod
        openedDaysByNameKey = try container.decodeIfPresent([String: Int].self, forKey: .openedDaysByNameKey)
            ?? defaults.openedDaysByNameKey
        reminderStyle = (try? container.decodeIfPresent(ReminderStyle.self, forKey: .reminderStyle))
            ?? defaults.reminderStyle
    }
}

/// A wall-clock time (no date, no time zone), e.g. 9:00 for "remind me at 9 AM".
struct ReminderTime: Codable, Equatable, Hashable {
    var hour: Int
    var minute: Int

    init(hour: Int, minute: Int) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    /// 9:00 AM.
    static let `default` = ReminderTime(hour: 9, minute: 0)
}
