//
//  StatsDayAxis.swift
//  StatsCharts
//

import Charts
import Foundation
import SwiftUI

/// The x axis of the day-offset bar charts (Reviews, Cards Added, Future Due).
///
/// Swift Charts infers a domain from the bars it is given, so a sparse series —
/// one card due in three days — squeezed the axis to `0…3`, clipped the bar
/// at the edge and labelled the ticks as bare offsets (#2). This pins the
/// domain to the selected period instead, pads it by half a bar so the edge
/// bars draw whole, and places ticks on round steps labelled as days.
package struct StatsDayAxis: Equatable, Sendable {
    /// First and last day offset the axis spans, inclusive.
    package let lower: Int
    package let upper: Int

    /// The past-facing charts end at today; the forward-facing one starts there.
    package enum Direction: Sendable { case past, future }

    /// - Parameters:
    ///   - periodDays: the selected period's length in days.
    ///   - spansAllTime: the period is "All Time", whose nominal length is a
    ///     placeholder; the axis follows the data instead.
    ///   - dataDays: the day offsets that carry a bar.
    package init(periodDays: Int, spansAllTime: Bool, direction: Direction, dataDays: [Int]) {
        let dataMin = dataDays.min() ?? 0
        let dataMax = dataDays.max() ?? 0
        switch direction {
        case .past:
            upper = 0
            lower = spansAllTime ? min(dataMin, -7) : min(-max(periodDays, 1), dataMin)
        case .future:
            // Backlog bars are overdue days, so they extend the axis leftwards.
            lower = min(0, dataMin)
            upper = spansAllTime ? max(dataMax, 7) : max(max(periodDays - 1, 1), dataMax)
        }
    }

    /// Half a bar's width in days; bars are drawn as `day ± barHalfWidth`.
    static let barHalfWidth = 0.4

    /// The plotted range, padded so the first and last bars are not clipped.
    package var domain: ClosedRange<Double> {
        (Double(lower) - 0.5)...(Double(upper) + 0.5)
    }

    /// Round tick positions within the axis, always including today when it
    /// is on the axis.
    package var ticks: [Int] {
        let step = Self.step(forSpan: upper - lower)
        var values: [Int] = []
        // Anchor on 0 so ticks read "-30d, -20d, …, Today" rather than
        // starting from an arbitrary first day.
        var tick = Int((Double(lower) / Double(step)).rounded(.up)) * step
        while tick <= upper {
            values.append(tick)
            tick += step
        }
        return values
    }

    /// Where a tick's label hangs: inward at the axis ends, centred elsewhere.
    func labelAnchor(for day: Int) -> UnitPoint {
        if day == upper, upper != lower { return .topTrailing }
        if day == lower, upper != lower { return .topLeading }
        return .top
    }

    /// A step that yields roughly four to six ticks across `span` days.
    static func step(forSpan span: Int) -> Int {
        let candidates = [1, 2, 5, 7, 14, 30, 60, 90, 180, 365, 730, 1825, 3650]
        let target = Double(max(span, 1)) / 5
        return candidates.first { Double($0) >= target } ?? 3650
    }

    /// "Today", then days, months or years by magnitude: `-14d`, `3mo`, `-2y`.
    package static func label(for day: Int) -> String {
        guard day != 0 else { return "Today" }
        let sign = day < 0 ? "-" : ""
        let magnitude = abs(day)
        if magnitude < 120 {
            return "\(sign)\(magnitude)d"
        }
        if magnitude < 730 {
            let months = Int((Double(magnitude) / (365.0 / 12)).rounded())
            return "\(sign)\(months)mo"
        }
        let years = Double(magnitude) / 365
        let rounded = (years * 10).rounded() / 10
        let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
        return "\(sign)\(text)y"
    }
}

extension View {
    /// Pins a day-offset chart's x axis to `axis` and labels its ticks as days.
    func statsDayXAxis(_ axis: StatsDayAxis) -> some View {
        self
            .chartXScale(domain: axis.domain)
            .chartXAxis {
                AxisMarks(values: axis.ticks.map(Double.init)) { value in
                    AxisGridLine()
                    if let raw = value.as(Double.self) {
                        let day = Int(raw.rounded())
                        // Edge labels anchor inward, or the plot area clips them
                        // and "Today" vanishes from the past-facing charts.
                        AxisValueLabel(
                            StatsDayAxis.label(for: day),
                            anchor: axis.labelAnchor(for: day),
                            collisionResolution: .greedy
                        )
                    }
                }
            }
    }
}
