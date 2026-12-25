import Foundation

/// The "% used this month" chip on Home's Progress switch. Pure and
/// UIKit-free: the view maps `tier` to colours.
struct HomeProgressBadge: Equatable {

    /// Green, amber or red. Worked out from the shown (rounded) number, so the
    /// colour and the number always agree.
    enum Tier: Equatable {
        /// 75 % or more.
        case good
        /// 50–74 %.
        case fair
        /// Under 50 %.
        case low

        init(percent: Int) {
            switch percent {
            case 75...: self = .good
            case 50..<75: self = .fair
            default: self = .low
            }
        }
    }

    let percent: Int

    var tier: Tier { Tier(percent: percent) }

    /// This calendar month's badge, the same month Insights opens on. Nil
    /// when nothing was marked Used or Thrown Away this month.
    init?(events: [ItemEvent], stats: HomeStatsCalculator) {
        let month = stats.progress(events, inMonthOf: stats.now)
        guard let percent = month.savedPercent else { return nil }
        self.percent = percent
    }

    init(percent: Int) {
        self.percent = percent
    }

    /// "80%", "80 %" in French, with the locale's digits.
    func text(locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: Double(percent) / 100)) ?? "\(percent)%"
    }

    /// VoiceOver value for the Progress segment: "80% used this month".
    func accessibilityValue(locale: Locale = .current) -> String {
        "\(text(locale: locale)) used this month"
    }
}
