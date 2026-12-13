//
//  ChartAccessibility.swift
//  StatsCharts
//

import Foundation
import Theme

enum ChartSpeech {
    static func day(_ offset: Int) -> String {
        switch offset {
        case 0: L("Today")
        case 1: L("Tomorrow")
        case -1: L("Yesterday")
        case ..<0: L("\(-offset) days ago")
        default: L("In \(offset) days")
        }
    }

    /// What a spoken count is counting. A closed set rather than a noun
    /// string, so each phrase is one localizable entry with its own plural
    /// rules instead of an English "s" suffix.
    enum Noun {
        case card, review, day, press
    }

    static func count(_ value: Int, _ noun: Noun) -> String {
        switch noun {
        case .card: L("\(value) cards")
        case .review: L("\(value) reviews")
        case .day: L("\(value) days")
        case .press: L("\(value) presses")
        }
    }

    static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }
}
