import SwiftUI

/// Thrown-away items per category (top 5 + Other), with category icons.
struct CategoryBarsChart: View {
    let counts: [CategoryCount]

    var body: some View {
        HorizontalBarList(bars: counts.map { count in
            HorizontalBarList.Bar(
                id: count.id,
                label: count.category,
                value: count.count,
                color: .statDiscarded,
                icon: count.isOther ? Image(systemName: "ellipsis.circle") : CategoryIcon.image(for: count.category).map(Image.init(uiImage:))
            )
        })
    }
}

#Preview("Waste by category") {
    CategoryBarsChart(counts: [
        CategoryCount(category: "Bakery", count: 4),
        CategoryCount(category: "Dairy", count: 3),
        CategoryCount(category: "Fruit & Vegetables", count: 2),
        CategoryCount(category: "Other", count: 1, isOther: true),
    ])
    .padding()
}
