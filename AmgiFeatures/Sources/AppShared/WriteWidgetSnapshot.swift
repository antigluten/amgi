//
//  WriteWidgetSnapshot.swift
//  AppShared
//
//  Created by Vladimir Gusev on 07.04.2026.
//

import OSLog
import AppCore
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Theme
import WidgetKit

@MainActor
package func invalidateWidgetSnapshots() throws {
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
    try WidgetSnapshotStore.shared?.invalidate()
    WidgetCenter.shared.reloadAllTimelines()
}

@MainActor
public func writeWidgetSnapshot() async {
    // The host's lifecycle hooks also fire when it hosts a test bundle.
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
          let store = WidgetSnapshotStore.shared else { return }
    await writeWidgetSnapshot(lifecycle: .shared, store: store) {
        WidgetCenter.shared.reloadAllTimelines()
    }
}

@MainActor
func writeWidgetSnapshot(
    lifecycle: CollectionLifecycle, store: WidgetSnapshotStore, reload: () -> Void
) async {
    guard let token = lifecycle.current, lifecycle.beginAccess(token) else { return }
    defer { lifecycle.endAccess() }

    @Dependency(\.deckClient) var deckClient
    @Dependency(\.statsClient) var statsClient

    do {
        let owner = try store.activate(profileID: token.profileID)
        defer { if lifecycle.current == token { reload() } }
        let decks: [DeckInfo] = try await deckClient.fetchAll()
        guard lifecycle.current == token else { return }
        defer {
            if lifecycle.current == token {
                store.removeSnapshots(notIn: Set([0] + decks.map(\.id.rawValue)), owner: owner)
            }
        }

        let graphs = try await statsClient.fetchGraphs("", 28)
        guard lifecycle.current == token else { return }

        let streak = StreakCalculator.streak(reviews: graphs.reviews.count)
        let lastSevenDays = StreakCalculator.lastNDaysTotals(
            reviews: graphs.reviews.count, days: 7
        )

        let reviewedToday = graphs.today.answerCount
        let now = Date()
        let rolloverHour = graphs.rolloverHour
        let dayZero = AnkiDay.start(of: now, rolloverHour: rolloverHour)

        // All-decks aggregate (deckId = 0).
        let counts = decks.topLevelCounts
        let aggregateBase = WidgetSnapshot.DayCounts(
            newCount: counts.newCount,
            learnCount: counts.learnCount,
            reviewCount: counts.reviewCount
        )
        let allDecksSnapshot = WidgetSnapshot(
            deckId: 0,
            deckName: L("All Decks"),
            newCount: aggregateBase.newCount,
            learnCount: aggregateBase.learnCount,
            reviewCount: aggregateBase.reviewCount,
            reviewedToday: reviewedToday,
            streak: streak,
            lastSevenDays: lastSevenDays,
            snapshotDate: now,
            forecast: WidgetSnapshot.Forecast(
                rolloverHour: rolloverHour,
                dayZero: dayZero,
                days: forecastDays(base: aggregateBase, futureDue: graphs.futureDue.futureDue),
                futureDue: graphs.futureDue.futureDue
            )
        )
        try store.write(allDecksSnapshot, owner: owner)

        // Write per-deck snapshots. Each deck needs its own future-due
        // histogram for the forecast; a failed per-deck fetch degrades to a
        // forecast-less snapshot rather than failing the whole write.
        //
        // The engine's graphs RPC takes one search string, so there is no
        // batch form without a new proto method — but a forecast is a
        // projection over whole Anki days, so recomputing it mid-day is
        // wasted work. Counts below come from the already-fetched deck list
        // and still update on every foreground; only the forecast is reused
        // when the stored one was written in the current Anki day. That
        // turns N RPCs per foreground into N once a day.
        for deck in decks {
            let base = WidgetSnapshot.DayCounts(
                newCount: deck.counts.newCount,
                learnCount: deck.counts.learnCount,
                reviewCount: deck.counts.reviewCount
            )
            let storedForecast = store.read(deckId: deck.id.rawValue)?.forecast
            let forecastIsCurrent = storedForecast.map {
                $0.rolloverHour == rolloverHour && $0.dayZero == dayZero
            } ?? false
            let deckFutureDue: [Int: Int]?
            if forecastIsCurrent, let reusable = storedForecast?.futureDue {
                // Same Anki day: re-project the stored histogram against the
                // deck's current counts rather than re-fetching it.
                deckFutureDue = reusable
            } else {
                deckFutureDue = (try? await statsClient.fetchGraphs(deckSearch(deck.name), 1))?
                    .futureDue.futureDue
                guard lifecycle.current == token else { return }
            }
            let snapshot = WidgetSnapshot(
                deckId: deck.id.rawValue,
                deckName: deck.name,
                newCount: base.newCount,
                learnCount: base.learnCount,
                reviewCount: base.reviewCount,
                reviewedToday: reviewedToday,
                streak: streak,
                lastSevenDays: lastSevenDays,
                snapshotDate: now,
                forecast: deckFutureDue.map { futureDue in
                    WidgetSnapshot.Forecast(
                        rolloverHour: rolloverHour,
                        dayZero: dayZero,
                        days: forecastDays(base: base, futureDue: futureDue),
                        futureDue: futureDue
                    )
                }
            )
            try store.write(snapshot, owner: owner)
        }
    } catch {
        Log.widget.error("Failed: \(error)")
    }
}

/// Due counts for the write day plus the next `horizon` Anki-days, assuming
/// no reviews happen in between: unfinished learn/review cards carry over,
/// and each day adds its future-due bucket.
private func forecastDays(
    base: WidgetSnapshot.DayCounts,
    futureDue: [Int: Int],
    horizon: Int = 7
) -> [WidgetSnapshot.DayCounts] {
    var days = [base]
    var carriedReviews = base.learnCount + base.reviewCount
    for day in 1...horizon {
        carriedReviews += futureDue[day] ?? 0
        // ponytail: future newCount = today's remaining new; ignores the
        // daily new-limit reset. Upgrade path: surface the deck's new/day
        // limit through DeckInfo if the approximation ever bothers anyone.
        days.append(WidgetSnapshot.DayCounts(
            newCount: base.newCount,
            learnCount: 0,
            reviewCount: carriedReviews
        ))
    }
    return days
}

/// Anki search string matching one deck (and its subdecks) by name.
private func deckSearch(_ name: String) -> String {
    DeckSearch.term(name)
}
