/// What `-uiTestSeed sample` puts in the app. Keep in step with
/// `UITestSupport.sampleItems()` / `sampleShoppingList()` / `sampleEvents()`
/// in the app target.
///
/// Expiry is relative to the day the test runs, so statuses never drift:
/// Yogurt expired yesterday; Milk (two batches, in 2 and 12 days) and
/// Chicken Breast (3 days) expire soon; Basmati Rice, Frozen Peas and the
/// second Milk are good under the default 7-day window.
enum SampleData {
    // Item rows on the Items tab, labelled "<name>, <category>, <status>".
    static let yogurtRow = "Yogurt, Dairy, Expired"
    static let milkSoonRow = "Milk, Dairy, Expiring Soon"
    static let milkGoodRow = "Milk, Dairy, Good"
    static let chickenRow = "Chicken Breast, Meat & Seafood, Expiring Soon"
    static let riceRow = "Basmati Rice, Pantry, Good"
    static let peasRow = "Frozen Peas, Frozen, Good"

    /// Every item, counting both Milk batches.
    static let itemCount = 6
    /// Home's status summary with the default 7-day window.
    static let homeSummary = "1 expired, 2 expiring soon, 3 good"

    /// The Progress segment: this month's history is 3 used, 1 thrown away.
    static let progressSegment = "Progress, 75% used this month"

    // Shopping list.
    static let toBuyLine = "Eggs"
    static let inCartLine = "Butter"
}
