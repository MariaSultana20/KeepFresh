import SwiftUI

/// Home's "Your Progress" card: how much of what the user marked in the
/// period was used rather than thrown away.
struct ProgressCard: View {
    let progress: PeriodProgress
    /// False until the first item is marked Used or Thrown Away, ever.
    let hasAnyEvents: Bool
    /// Nil hides the period menu.
    var onPeriodChange: ((ProgressPeriod) -> Void)?
    /// Nil makes the card body inert.
    var onOpen: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .statCardBackground()
    }

    @ViewBuilder
    private var header: some View {
        let title = Text("Your Progress")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
        if hasAnyEvents, onPeriodChange != nil {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    title
                    Spacer(minLength: 8)
                    periodMenu
                }
                VStack(alignment: .leading, spacing: 4) {
                    title
                    periodMenu
                }
            }
        } else {
            title
        }
    }

    private var periodMenu: some View {
        Menu {
            Picker("Period", selection: Binding(
                get: { progress.period },
                set: { onPeriodChange?($0) }
            )) {
                ForEach(ProgressPeriod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                Text(progress.period.title)
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(.subheadline)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .tint(Color(uiColor: AppTheme.Color.primary))
        .accessibilityLabel("Period")
        .accessibilityValue(progress.period.title)
    }

    @ViewBuilder
    private var content: some View {
        if !hasAnyEvents {
            EmptyStateRepresentable(
                symbolName: "chart.pie",
                title: "No progress yet",
                message: "Mark items as Used or Thrown Away to see how much you save.",
                isInsideCard: true
            )
        } else if progress.total == 0 {
            EmptyStateRepresentable(
                symbolName: "chart.pie",
                title: "Nothing marked \(progress.period.title.lowercased())",
                message: "Items you mark as Used or Thrown Away show up here.",
                isInsideCard: true
            )
        } else if let onOpen {
            Button(action: onOpen) { summary(showsChevron: true) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens Insights")
        } else {
            summary(showsChevron: false)
        }
    }

    private func summary(showsChevron: Bool) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        return layout {
            SavedRing(used: progress.used, discarded: progress.discarded)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(progress.used) used · \(progress.discarded) thrown away")
                        .font(.body)
                        .foregroundStyle(Color.primary)
                    if progress.usedJustInTime > 0 {
                        Text("\(progress.usedJustInTime) used just in time")
                            .font(.subheadline)
                            .foregroundStyle(Color.statusText(.expiringSoon))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#Preview("Progress") {
    let interval = DateInterval(start: .now.addingTimeInterval(-86_400 * 10), end: .now)
    ScrollView {
        VStack(spacing: 16) {
            ProgressCard(
                progress: PeriodProgress(period: .month, interval: interval, used: 8, discarded: 2, usedJustInTime: 3),
                hasAnyEvents: true, onPeriodChange: { _ in }, onOpen: {}
            )
            ProgressCard(
                progress: PeriodProgress(period: .week, interval: interval, used: 0, discarded: 0, usedJustInTime: 0),
                hasAnyEvents: true, onPeriodChange: { _ in }
            )
            ProgressCard(
                progress: PeriodProgress(period: .month, interval: interval, used: 0, discarded: 0, usedJustInTime: 0),
                hasAnyEvents: false
            )
        }
        .padding()
    }
}
