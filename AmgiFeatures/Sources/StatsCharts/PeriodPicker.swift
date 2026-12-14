//
//  PeriodPicker.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

import Charts
import SwiftUI
import Theme

public enum StatsPeriod: String, CaseIterable, Sendable {
    case day = "Today"
    case week = "7 Days"
    case month = "1 Month"
    case threeMonths = "3 Months"
    case year = "1 Year"
    case all = "All Time"

    public var days: Int {
        switch self {
        case .day: 1
        case .week: 7
        case .month: 31
        case .threeMonths: 92
        case .year: 365
        case .all: 36500
        }
    }

    func pastDays(in offsets: some Collection<Int>) -> ClosedRange<Int> {
        let first = self == .all ? min(0, offsets.min() ?? 0) : 1 - days
        return first...0
    }

    func dueDays(in offsets: some Collection<Int>, includeBacklog: Bool) -> ClosedRange<Int> {
        let first = includeBacklog ? min(0, offsets.min() ?? 0) : 0
        let last = self == .all ? max(0, offsets.max() ?? 0) : days - 1
        return first...last
    }

    /// The period's display name. `rawValue` stays the stable English
    /// identifier; this is what the menu shows.
    public var title: String {
        switch self {
        case .day: L("Today")
        case .week: L("7 Days")
        case .month: L("1 Month")
        case .threeMonths: L("3 Months")
        case .year: L("1 Year")
        case .all: L("All Time")
        }
    }

    public var shortLabel: String {
        switch self {
        case .day: "1D"
        case .week: "7D"
        case .month: "1M"
        case .threeMonths: "3M"
        case .year: "1Y"
        case .all: L("All")
        }
    }
}

extension ClosedRange where Bound == Int {
    func dayCounts(in series: [Int: Int]) -> [(day: Int, count: Int)] {
        series.lazy
            .filter { self.contains($0.key) }
            .map { (day: $0.key, count: $0.value) }
            .sorted { $0.day < $1.day }
    }

    var dayChartDomain: ClosedRange<Double> {
        (Double(lowerBound) - 0.5)...(Double(upperBound) + 0.5)
    }

    var dayChartTicks: AxisMarkValues {
        count < 5 ? .stride(by: 1) : .automatic(desiredCount: 5)
    }
}
