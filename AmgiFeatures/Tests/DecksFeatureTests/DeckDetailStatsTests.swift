//
//  DeckDetailStatsTests.swift
//  DecksFeatureTests
//

import AnkiKit
import Testing
@testable import DecksFeature

@Suite struct DeckDetailStatsTests {
    @Test func emptyReviewWindowReportsNoRecentReviews() {
        let subtitle = DeckDetailStats.buildSubtitle(graphs: GraphsSnapshot(), isEmpty: false)
        #expect(subtitle == "No recent reviews")
    }
}
