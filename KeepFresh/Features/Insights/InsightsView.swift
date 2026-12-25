import SwiftUI

/// The Insights screen on its own: `InsightsContent` in a scroll view,
/// loading its own events. Home shows `InsightsContent` directly, inside
/// its own scroll view and with events it already fetched.
struct InsightsView: View {
    let viewModel: InsightsViewModel
    var calendar: Calendar = .current
    var onSelectDay: (Date) -> Void = { _ in }
    var onChangeReminder: () -> Void = {}
    var onShowHistory: () -> Void = {}

    @State private var loadError: String?

    var body: some View {
        ScrollView {
            InsightsContent(
                viewModel: viewModel, calendar: calendar, onSelectDay: onSelectDay,
                onChangeReminder: onChangeReminder, onShowHistory: onShowHistory
            )
        }
        .background(Color(uiColor: AppTheme.Color.background))
        .onAppear { Task { await reload() } }
        .onReceive(NotificationCenter.default.publisher(for: .itemsDidChange)) { _ in
            Task { await reload() }
        }
        .alert("Couldn't Load Items", isPresented: Binding(
            get: { loadError != nil },
            set: { if !$0 { loadError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(loadError ?? "")
        }
    }

    private func reload() async {
        do {
            try await viewModel.load()
        } catch {
            loadError = error.localizedDescription
        }
    }
}

/// A month of activity in grouped cards, with no scroll view of its own
/// and no loading: whoever shows it feeds `viewModel` and scrolls it.
/// Navigation goes out through the callbacks.
struct InsightsContent: View {
    let viewModel: InsightsViewModel
    var calendar: Calendar = .current
    /// A day in the activity calendar was tapped.
    var onSelectDay: (Date) -> Void = { _ in }
    var onChangeReminder: () -> Void = {}
    var onShowHistory: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            monthSwitcher
            if viewModel.hasLoaded {
                if viewModel.isMonthEmpty {
                    EmptyStateRepresentable(
                        symbolName: "chart.bar",
                        title: viewModel.emptyTitle,
                        message: InsightsViewModel.emptyMessage
                    )
                    .padding(.top, 24)
                } else {
                    sections
                }
                if !viewModel.events.isEmpty {
                    historyRow
                }
            }
        }
        .padding(.horizontal, AppTheme.Metrics.screenMargin)
        .padding(.vertical, 16)
        // Home hosts this at its measured height (no ScrollView). Without
        // this, a fixed-height layout pass can come out shorter than the
        // measured one at large text sizes, and SwiftUI centres the content,
        // leaving a gap above the month and below See History.
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Month switcher

    /// ‹ December 2026 ›. When the title doesn't fit on one line between
    /// the arrows (AX sizes), it gets its own line above them.
    private var monthSwitcher: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                previousMonthButton
                Spacer(minLength: 8)
                monthTitle
                Spacer(minLength: 8)
                nextMonthButton
            }
            VStack(spacing: 4) {
                monthTitle
                HStack {
                    previousMonthButton
                    Spacer()
                    nextMonthButton
                }
            }
        }
        .font(.body.weight(.semibold))
        .tint(Color(uiColor: AppTheme.Color.primary))
    }

    private var monthTitle: some View {
        Text(viewModel.monthTitle)
            .font(.headline)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
    }

    private var previousMonthButton: some View {
        Button(action: viewModel.showPreviousMonth) {
            Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
        }
        .disabled(!viewModel.canGoBack)
        .accessibilityLabel("Previous Month")
    }

    private var nextMonthButton: some View {
        Button(action: viewModel.showNextMonth) {
            Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
        }
        .disabled(!viewModel.canGoForward)
        .accessibilityLabel("Next Month")
    }

    // MARK: Sections

    @ViewBuilder
    private var sections: some View {
        let progress = viewModel.progress
        card("Summary") { summary(progress) }
        card("Activity") {
            ActivityCalendarGrid(days: viewModel.activity, calendar: calendar, onSelectDay: onSelectDay)
        }
        card("When You Throw Things Away") {
            if viewModel.hasDiscards {
                DiscardTimingChart(counts: viewModel.discardTiming)
                if viewModel.showsReminderHint {
                    Text(InsightsViewModel.reminderHint)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Change Reminder", action: onChangeReminder)
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .tint(Color(uiColor: AppTheme.Color.primary))
                        .accessibilityHint("Opens the default reminder setting")
                }
            } else {
                noDataLine(viewModel.noDiscardsText)
            }
        }
        card("Waste by Category") {
            if viewModel.hasDiscards {
                CategoryBarsChart(counts: viewModel.wasteByCategory)
            } else {
                noDataLine(viewModel.noDiscardsText)
            }
        }
        card("6-Month Trend") {
            MonthlyTrendChart(months: viewModel.monthlyTrend, calendar: calendar)
        }
        card("Most Wasted") { mostWasted }
    }

    private func summary(_ progress: PeriodProgress) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 20))
        let tiles = [
            ("Used", progress.used, Color.statUsed),
            ("Thrown Away", progress.discarded, Color.statDiscarded),
            ("Used Just in Time", progress.usedJustInTime, Color.statusText(.expiringSoon)),
        ]
        return layout {
            SavedRing(used: progress.used, discarded: progress.discarded, diameter: 120)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(tiles, id: \.0) { title, value, color in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(value)")
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle(color)
                        Text(title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var mostWasted: some View {
        let items = viewModel.mostWasted
        if items.isEmpty {
            noDataLine("Nothing thrown away more than once in the last 90 days.")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(items) { item in
                    // Side by side, the count squeezes long names into
                    // mid-word breaks at AX sizes; stack them there instead.
                    let layout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    layout {
                        Text(item.name)
                            .font(.body)
                        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                        Text("Thrown away \(StatFormat.count(item.count, "time"))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 8 : 0)
                    .accessibilityElement(children: .combine)
                    if item.id != items.last?.id { Divider() }
                }
            }
            if let hint = viewModel.mostWastedHint {
                Text(hint)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var historyRow: some View {
        Button(action: onShowHistory) {
            HStack {
                Text("See History").foregroundStyle(Color.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .statCardBackground()
    }

    // MARK: Building blocks

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .statCardBackground()
    }

    private func noDataLine(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview("Insights") {
    let calendar = Calendar.current
    let events = (0..<12).map { offset in
        ItemEvent(
            itemID: UUID(), itemName: offset % 3 == 0 ? "Bread" : "Milk", category: offset % 2 == 0 ? "Bakery" : "Dairy",
            quantity: 1, unit: .piece, kind: offset % 3 == 0 ? .discarded : .used,
            date: calendar.date(byAdding: .day, value: -offset, to: .now)!,
            statusAtEvent: .expiringSoon, daysFromExpiry: offset % 3 == 0 ? -2 : 1
        )
    }
    NavigationStack {
        InsightsView(viewModel: InsightsViewModel(repository: InMemoryItemEventRepository(seedEvents: events)))
            .navigationTitle("Insights")
            .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Insights, empty") {
    InsightsView(viewModel: InsightsViewModel(repository: InMemoryItemEventRepository()))
}
