//
//  AddedChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import UI
import Charts
public import AnkiKit

public struct AddedChart: View {
    let added: AddedSeries
    let period: StatsPeriod

    public init(added: AddedSeries, period: StatsPeriod) {
        self.added = added
        self.period = period
    }

    @Environment(\.palette) private var palette

    public var body: some View {
        let days = period.pastDays(in: added.added.keys)
        let filteredData = days.dayCounts(in: added.added)
        let totalAdded = filteredData.reduce(0) { $0 + $1.count }
        let avgPerDay = Double(totalAdded) / Double(max(filteredData.count, 1))
        AmgiCard(
            background: .surface,
            cornerRadius: AmgiRadius.inset,
            contentInsets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Cards Added", bundle: .module).amgiFont(.bodyEmphasis)

                if filteredData.isEmpty {
                    Text("No cards added", bundle: .module).foregroundStyle(palette.textSecondary).frame(height: 180)
                } else {
                    Chart(filteredData, id: \.day) { item in
                        BarMark(
                            x: .value(L("Day"), item.day),
                            y: .value(L("Cards"), item.count)
                        )
                        .foregroundStyle(palette.accent.gradient)
                        .accessibilityLabel(ChartSpeech.day(item.day))
                        .accessibilityValue(ChartSpeech.count(item.count, .card))
                    }
                    .chartXScale(domain: days.dayChartDomain)
                    .chartXAxis {
                        AxisMarks(values: days.dayChartTicks) { _ in
                            AxisGridLine()
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 180)
                }

                HStack(spacing: 16) {
                    footerItem(L("Total"), value: "\(totalAdded)")
                    footerItem(L("Avg/day"), value: String(format: "%.1f", avgPerDay))
                }
            }
        }
    }
}

private extension AddedChart {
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
    AddedChart(added: .sample, period: .month)
        .padding()
}
#endif
