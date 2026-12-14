import Foundation
import Testing
import WidgetKit
@testable import AppCore
@testable import WidgetFeature

struct WidgetSnapshotTimelineTests {
    private struct Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let now: Date
        let store: WidgetSnapshotStore
        let owner: UUID
        let provider: WidgetTimelineProvider
        let intent: AmgiWidgetIntent

        func file(_ id: Int64) -> URL {
            directory.appendingPathComponent("widget-snapshot-\(id).json")
        }

        init(deckIDs: [Int64], deck: DeckEntity? = DeckEntity(id: "42", name: "Japanese")) throws {
            let dir = directory
            let store = WidgetSnapshotStore(directory: dir)
            self.store = store
            let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12)))
            self.now = now
            provider = WidgetTimelineProvider(snapshotForDeck: { store.read(deckId: $0) })
            let intent = AmgiWidgetIntent()
            intent.deck = deck
            self.intent = intent
            let forecast = WidgetSnapshot.Forecast(rolloverHour: 4, dayZero: AnkiDay.start(of: now, rolloverHour: 4), days: [
                .init(newCount: 4, learnCount: 2, reviewCount: 3),
                .init(newCount: 4, learnCount: 0, reviewCount: 11),
            ])
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            do {
                owner = try store.activate(profileID: "A")
                for id in deckIDs {
                    try store.write(WidgetSnapshot(
                        deckId: id, deckName: id == 0 ? "All Decks" : "Japanese",
                        newCount: 4, learnCount: 2, reviewCount: 3, reviewedToday: 7,
                        streak: 5, lastSevenDays: [1, 2, 3, 4, 5, 6, 7],
                        snapshotDate: now, forecast: forecast
                    ), owner: owner)
                }
            } catch {
                try? FileManager.default.removeItem(at: dir)
                throw error
            }
        }

        func seedLegacySnapshot(deckID: Int64, name: String) throws {
            let json = """
            {"deckId":\(deckID),"deckName":"\(name)","newCount":0,"learnCount":0,"reviewCount":81,
             "reviewedToday":12,"streak":4,"lastSevenDays":[0,0,0,3,1,5,12],
             "snapshotDate":"2026-06-10T12:00:00Z",
             "forecast":{"rolloverHour":4,"dayZero":"2026-06-10T04:00:00Z","futureDue":{"1":9},
                         "days":[{"newCount":0,"learnCount":0,"reviewCount":81},
                                 {"newCount":0,"learnCount":0,"reviewCount":90}]}}
            """
            let data = Data(json.utf8)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let snapshot = try decoder.decode(WidgetSnapshot.self, from: data)
            try #require(snapshot.totalDue == 81)
            try data.write(to: file(deckID), options: .atomic)
        }

        func cleanup() { try? FileManager.default.removeItem(at: directory) }
    }

    private func expectForecast(_ timeline: Timeline<WidgetEntry>, deckId: Int64) {
        #expect(timeline.entries.map(\.snapshot?.deckId) == [deckId, deckId])
        #expect(timeline.entries.map(\.snapshot?.reviewCount) == [3, 11])
        #expect(timeline.entries.map(\.snapshot?.reviewedToday) == [7, 0])
        #expect(timeline.policy == .atEnd)
    }

    @Test
    func presentDeckRendersItsOwnForecast() throws {
        let fixture = try Fixture(deckIDs: [0, 42])
        defer { fixture.cleanup() }
        expectForecast(fixture.provider.timeline(for: fixture.intent, now: fixture.now), deckId: 42)
    }

    @Test
    func deletedDeckWithStaleEntityFallsBackToAllDecks() throws {
        let fixture = try Fixture(deckIDs: [0, 42])
        defer { fixture.cleanup() }
        try FileManager.default.removeItem(at: fixture.file(42))
        expectForecast(fixture.provider.timeline(for: fixture.intent, now: fixture.now), deckId: 0)
    }

    @Test
    func nilDeckRendersAllDecks() throws {
        let fixture = try Fixture(deckIDs: [0], deck: nil)
        defer { fixture.cleanup() }
        expectForecast(fixture.provider.timeline(for: fixture.intent, now: fixture.now), deckId: 0)
    }

    @Test
    func noSnapshotsYieldsUnavailableEntryAndBacksOffAnHour() throws {
        let fixture = try Fixture(deckIDs: [])
        defer { fixture.cleanup() }
        let timeline = fixture.provider.timeline(for: fixture.intent, now: fixture.now)
        #expect(timeline.entries.map(\.date) == [fixture.now])
        #expect(timeline.entries.first?.snapshot == nil)
        #expect(timeline.policy == .after(fixture.now.addingTimeInterval(3600)))
    }

    @Test
    func unscopedAggregateIsUnavailableForAllDecksAndMissingDeckFallback() throws {
        let fixture = try Fixture(deckIDs: [])
        defer { fixture.cleanup() }
        try fixture.seedLegacySnapshot(deckID: 0, name: "All Decks")
        let allDecks = AmgiWidgetIntent()
        allDecks.deck = nil
        for intent in [allDecks, fixture.intent] {
            let live = fixture.provider.snapshot(for: intent, isPreview: false)
            let timeline = fixture.provider.timeline(for: intent, now: fixture.now)
            #expect(live.snapshot == nil)
            #expect(timeline.entries.map(\.snapshot?.totalDue) == [nil])
        }
    }

    @Test
    func unscopedDeckCannotReplaceCurrentProfileDeckWithSameID() throws {
        let fixture = try Fixture(deckIDs: [0, 42])
        defer { fixture.cleanup() }
        expectForecast(fixture.provider.timeline(for: fixture.intent, now: fixture.now), deckId: 42)

        try fixture.seedLegacySnapshot(deckID: 42, name: "Japanese")
        let live = fixture.provider.snapshot(for: fixture.intent, isPreview: false)
        #expect(live.snapshot?.deckId == 0)
        expectForecast(fixture.provider.timeline(for: fixture.intent, now: fixture.now), deckId: 0)
    }

    @Test
    func previousOwnerCannotSupplyAggregateDeckOrPickerEntriesAfterSwitch() throws {
        let fixture = try Fixture(deckIDs: [0, 42])
        defer { fixture.cleanup() }
        let oldAggregate = try Data(contentsOf: fixture.file(0))
        let oldDeck = try Data(contentsOf: fixture.file(42))
        try fixture.store.invalidate()
        #expect(fixture.store.allSnapshots().isEmpty)
        _ = try fixture.store.activate(profileID: "B")
        try oldAggregate.write(to: fixture.file(0))
        try oldDeck.write(to: fixture.file(42))
        #expect(fixture.provider.snapshot(for: fixture.intent, isPreview: false).snapshot == nil)
        #expect(fixture.store.allSnapshots().isEmpty)
    }

    @Test
    func unreadableAggregateUsesSampleOnlyForPreview() throws {
        let fixture = try Fixture(deckIDs: [])
        defer { fixture.cleanup() }
        try Data("{}".utf8).write(to: fixture.file(0))
        let live = fixture.provider.snapshot(for: fixture.intent, isPreview: false)
        let preview = fixture.provider.snapshot(for: fixture.intent, isPreview: true)
        #expect(live.snapshot == nil)
        #expect(preview.snapshot?.totalDue == WidgetSnapshot.placeholder.totalDue)
    }

    @Test
    func zeroDueDeckRemainsAvailableInsteadOfFallingBackToAggregate() throws {
        let fixture = try Fixture(deckIDs: [0])
        defer { fixture.cleanup() }
        try fixture.store.write(WidgetSnapshot(
            deckId: 42, deckName: "Japanese", newCount: 0, learnCount: 0, reviewCount: 0,
            reviewedToday: 0, streak: 0, lastSevenDays: [], snapshotDate: fixture.now
        ), owner: fixture.owner)
        let live = fixture.provider.snapshot(for: fixture.intent, isPreview: false)
        let timeline = fixture.provider.timeline(for: fixture.intent, now: fixture.now)
        #expect(live.snapshot?.totalDue == 0)
        #expect(timeline.entries.map(\.snapshot?.totalDue) == [0])
        #expect(timeline.policy == .after(fixture.now.addingTimeInterval(3600)))
    }
}
