import Foundation

/// The "Turn on reminders?" sheet's words, built around the user's own item
/// so the system prompt that follows makes sense.
struct ReminderOffer: Equatable {
    let title: String
    let message: String
}

/// Decides whether to explain reminders before iOS asks for permission.
///
/// iOS shows its prompt once per install, so it's worth asking at the right
/// moment: there is a reminder to deliver, permission was never asked for,
/// and the user hasn't already answered this offer.
@MainActor
final class ReminderOfferService {

    private let itemRepository: ItemRepository
    private let permissionProvider: NotificationPermissionProvider
    private let firstRunStore: FirstRunStore
    private let calendar: Calendar
    private let locale: Locale

    init(
        itemRepository: ItemRepository, permissionProvider: NotificationPermissionProvider,
        firstRunStore: FirstRunStore, calendar: Calendar = .current, locale: Locale = .current
    ) {
        self.itemRepository = itemRepository
        self.permissionProvider = permissionProvider
        self.firstRunStore = firstRunStore
        self.calendar = calendar
        self.locale = locale
    }

    /// The offer to show for these planned reminders, or nil for none.
    func offer(for planned: [PlannedReminder]) async throws -> ReminderOffer? {
        guard !firstRunStore.hasOfferedReminders,
              let next = planned.min(by: { $0.fireDate < $1.fireDate }),
              await permissionProvider.status() == .notSetUp
        else { return nil }
        let when = whenText(next.fireDate)
        guard next.itemIDs.count == 1, let id = next.itemIDs.first,
              let item = try await itemRepository.item(id: id)
        else {
            return ReminderOffer(
                title: "Get a reminder before things expire?",
                message: "KeepFresh can send you a notification in time to use them. The first would arrive on \(when)."
            )
        }
        return ReminderOffer(
            title: "Get a reminder before \(item.name) expires?",
            message: "KeepFresh can send you a notification on \(when), and one for everything else you add."
        )
    }

    /// The sheet is on screen: don't offer again. Settings can still turn
    /// reminders on later.
    func markOffered() {
        firstRunStore.hasOfferedReminders = true
    }

    /// Shows the system prompt.
    func turnOn() async -> NotificationPermissionStatus {
        await permissionProvider.requestPermission()
    }

    /// "January 3 at 9:00 AM", in the user's own format.
    private func whenText(_ date: Date) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        style = style.month(.wide).day()
        let time = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).hour().minute()
        return "\(date.formatted(style)) at \(date.formatted(time))"
    }
}
