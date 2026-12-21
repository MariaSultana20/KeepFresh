import Foundation

/// Home's title line. There is no account in 1.0, so it greets by time of
/// day instead of by name. UIKit-free so it can be unit-tested.
enum HomeGreeting {

    /// The moment Home greets for. Only App Store screenshots change it, so
    /// the greeting matches their 9:41 status bar (see `DemoSupport`).
    @MainActor static var now: () -> Date = { Date() }

    /// 5:00–11:59 morning, 12:00–16:59 afternoon, otherwise evening
    /// (late night included: "Good night" reads as a goodbye).
    static func text(for date: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }
}
