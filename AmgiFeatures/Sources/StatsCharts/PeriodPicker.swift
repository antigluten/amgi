//
//  PeriodPicker.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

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
