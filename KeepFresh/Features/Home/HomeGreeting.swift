import Foundation

/// Home's title line. There is no account in 1.0, so it greets by time of
/// day instead of by name. UIKit-free so it can be unit-tested.
enum HomeGreeting {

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
