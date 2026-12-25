import Foundation
import TipKit

/// The app's hints for things people don't find on their own. Kept to two:
/// anything already visible as a button doesn't need one.
///
/// TipKit remembers what was shown, closed or used, on the device only.
/// Each tip goes away for good once the user closes it, does what it says,
/// or has seen it a few times.
enum AppTips {

    /// How often an ignored tip is shown before it gives up.
    static let maxDisplayCount = 3

    /// Call once at launch. Until then no tip appears, which is what
    /// screenshots, demos and most UI tests want.
    @MainActor
    static func configure() throws {
        guard !ScreenshotSupport.isActive else { return }
        #if DEBUG
        if UITestSupport.isActive {
            // `-uiTestTips`: tips on, with an empty history on every launch.
            guard UITestSupport.showsTips else { return }
            let url = FileManager.default.temporaryDirectory.appending(path: "tips-\(UUID().uuidString)")
            try Tips.configure([.displayFrequency(.immediate), .datastoreLocation(.url(url))])
            return
        }
        #endif
        try Tips.configure([.displayFrequency(.immediate)])
    }
}

/// Items: rows can be swiped to mark them Used or Thrown Away.
struct SwipeItemTip: Tip {
    /// Below this the list is still new, and the item page has the same
    /// actions as buttons.
    static let minimumItems = 3

    var title: Text { Text("Finish an item with a swipe") }
    var message: Text? { Text("Swipe right when you've used it, or left if you threw it away.") }
    var image: Image? { Image(systemName: "hand.draw") }
    var options: [any TipOption] { [Tips.MaxDisplayCount(AppTips.maxDisplayCount)] }

    /// VoiceOver users get these as row actions instead, so a swipe hint
    /// would mislead them. The tip sits above the list, so it also stays
    /// away when large text needs that space.
    static func isUseful(itemCount: Int, isSelecting: Bool, isVoiceOverRunning: Bool, isLargeText: Bool) -> Bool {
        itemCount >= minimumItems && !isSelecting && !isVoiceOverRunning && !isLargeText
    }
}

/// Item Details: opening a product changes how long it lasts.
struct MarkAsOpenedTip: Tip {
    /// One donation per item page opened.
    static let itemViewed = Tips.Event(id: "itemViewed")

    var title: Text { Text("Opened it?") }
    var message: Text? { Text("Many things don't last long once opened. Mark it, and KeepFresh moves the use-by date and the reminder.") }
    var image: Image? { Image(systemName: "seal") }
    var options: [any TipOption] { [Tips.MaxDisplayCount(AppTips.maxDisplayCount)] }

    /// Not on the first item page: that one follows the first save, when the
    /// reminder sheet is already explaining something.
    var rules: [Rule] {
        #Rule(Self.itemViewed) { $0.donations.count >= 2 }
    }
}
