//
//  ReviewsChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import UI
import Charts
public import AnkiKit

public struct ReviewsChart: View {
    let reviews: ReviewCountsAndTimes
    let period: StatsPeriod

    public init(reviews: ReviewCountsAndTimes, period: StatsPeriod) {
        self.reviews = reviews
        self.period = period
    }

    @Environment(\.palette) private var palette

    private struct ReviewEntry: Identifiable {
        static let typeCount = 5

        var id: Int { day * Self.typeCount + typeIndex }
        let day: Int
        let typeIndex: Int
        let type: String
        let count: Int
        let color: Color
        /// Where this segment starts in its day's stack. The bars are drawn
        /// as explicit ranges so the day axis can be pinned (#2).
        var stackBase = 0
    }

    private var entries: [ReviewEntry] {
        let maxDay = period.days
        let types: [(String, KeyPath<ReviewCountsAndTimes.Reviews, Int>, Color)] = [
            ("Learn", \.learn, palette.cardStateNew),
            ("Relearn", \.relearn, palette.cardStateRelearn),
            ("Young", \.young, palette.cardStateLearning),
            ("Mature", \.mature, palette.cardStateMature),
            ("Filtered", \.filtered, palette.textTertiary),
        ]
        var result: [ReviewEntry] = []
        for (day, rev) in reviews.count {
            guard day <= 0, abs(day) <= maxDay else { continue }
            for (typeIndex, (name, kp, color)) in types.enumerated() {
                let value = rev[keyPath: kp]
                if value > 0 {
                    result.append(ReviewEntry(
                        day: day, typeIndex: typeIndex,
                        type: name, count: value, color: color
                    ))
                }
            }
        }
        result.sort { ($0.day, $0.typeIndex) < ($1.day, $1.typeIndex) }
        var runningDay: Int?
        var base = 0
        for index in result.indices {
            if result[index].day != runningDay {
                runningDay = result[index].day
                base = 0
            }
            result[index].stackBase = base
            base += result[index].count
        }
        return result
    }

    private func totalReviews(_ entries: [ReviewEntry]) -> Int {
        entries.reduce(0) { $0 + $1.count }
    }

    private func avgPerDay(_ entries: [ReviewEntry]) -> Double {
        guard !entries.isEmpty else { return 0 }
        let uniqueDays = Set(entries.map(\.day)).count
        return Double(totalReviews(entries)) / Double(max(uniqueDays, 1))
    }

    public var body: some View {
        let entries = self.entries
        AmgiCard(
            background: .surface,
            cornerRadius: AmgiRadius.inset,
            contentInsets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Reviews").amgiFont(.bodyEmphasis)

                if entries.isEmpty {
                    Text("No review data").foregroundStyle(palette.textSecondary).frame(height: 180)
                } else {
                    Chart(entries) { entry in
                        bar(for: entry)
                    }
                    .chartForegroundStyleScale([
                        "Learn": palette.cardStateNew,
                        "Relearn": palette.cardStateRelearn,
                        "Young": palette.cardStateLearning,
                        "Mature": palette.cardStateMature,
                        "Filtered": palette.textTertiary,
                    ])
                    .statsDayXAxis(StatsDayAxis(
                        periodDays: period.days,
                        spansAllTime: period == .all,
                        direction: .past,
                        dataDays: entries.map(\.day)
                    ))
                    .frame(height: 180)
                }

                HStack(spacing: 16) {
                    footerItem("Total", value: "\(totalReviews(entries))")
                    footerItem("Avg/day", value: String(format: "%.1f", avgPerDay(entries)))
                }
            }
        }
    }
}

private extension ReviewsChart {
    private func bar(for entry: ReviewEntry) -> some ChartContent {
        let start: Double = Double(entry.day) - StatsDayAxis.barHalfWidth
        let end: Double = Double(entry.day) + StatsDayAxis.barHalfWidth
        let top: Int = entry.stackBase + entry.count
        // A rectangle rather than a bar: `BarMark` has no four-range form,
        // and the explicit ranges are what let the axis be pinned.
        return RectangleMark(
            xStart: .value("Day", start),
            xEnd: .value("Day", end),
            yStart: .value("Count", entry.stackBase),
            yEnd: .value("Count", top)
        )
        .foregroundStyle(by: .value("Type", entry.type))
        .accessibilityLabel("\(entry.type), \(ChartSpeech.day(entry.day))")
        .accessibilityValue(ChartSpeech.count(entry.count, "review"))
    }

    func footerItem(_ label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).amgiFont(.captionBold).monospacedDigit()
            Text(label).amgiFont(.caption).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    ReviewsChart(reviews: .sampleYear, period: .month)
        .padding()
}
#endif
