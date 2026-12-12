//
//  StatsDayAxisTests.swift
//  StatsFeatureTests
//

import StatsCharts
import Testing

/// #2: the day charts' x axis follows the selected period, not the bars.
struct StatsDayAxisTests {
    @Test func aSingleFutureBarStillSpansTheWholeMonth() {
        let axis = StatsDayAxis(periodDays: 31, spansAllTime: false, direction: .future, dataDays: [3])
        #expect(axis.lower == 0)
        #expect(axis.upper == 30)
        #expect(axis.domain == -0.5...30.5)
        #expect(axis.ticks == [0, 7, 14, 21, 28])
    }

    @Test func pastChartsEndAtToday() {
        let axis = StatsDayAxis(periodDays: 31, spansAllTime: false, direction: .past, dataDays: [-2])
        #expect(axis.lower == -31)
        #expect(axis.upper == 0)
        #expect(axis.ticks == [-28, -21, -14, -7, 0])
    }

    @Test func backlogExtendsTheFutureAxisLeftwards() {
        let axis = StatsDayAxis(periodDays: 7, spansAllTime: false, direction: .future, dataDays: [-5, 2])
        #expect(axis.lower == -5)
        #expect(axis.ticks.contains(0))
    }

    @Test func allTimeFollowsTheData() {
        let axis = StatsDayAxis(periodDays: 36_500, spansAllTime: true, direction: .past, dataDays: [-400, -3])
        #expect(axis.lower == -400)
        #expect(axis.ticks.allSatisfy { $0 >= -400 && $0 <= 0 })
        #expect(axis.ticks.count >= 3 && axis.ticks.count <= 6)
    }

    @Test func aOneDayPeriodHasAPlottableRange() {
        let axis = StatsDayAxis(periodDays: 1, spansAllTime: false, direction: .future, dataDays: [0])
        #expect(axis.domain.lowerBound < axis.domain.upperBound)
        #expect(axis.ticks.first == 0)
    }

    @Test(arguments: [
        (0, "Today"), (7, "7d"), (-14, "-14d"), (119, "119d"),
        (-180, "-6mo"), (365, "12mo"), (730, "2y"), (-912, "-2.5y"),
    ])
    func labelsReadAsDays(day: Int, expected: String) {
        #expect(StatsDayAxis.label(for: day) == expected)
    }
}
