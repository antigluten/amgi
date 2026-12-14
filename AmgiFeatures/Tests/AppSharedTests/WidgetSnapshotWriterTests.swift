import AnkiClients
import AnkiKit
import AppCore
import Dependencies
import Foundation
import Testing
@testable import AppShared

@MainActor
struct WidgetSnapshotWriterTests {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    @Test func invalidationDoesNotRemoveDirectoriesMasqueradingAsFiles() throws {
        let files = FileManager.default
        defer { try? files.removeItem(at: directory) }
        let marker = directory.appendingPathComponent("widget-owner.json")
        let snapshot = directory.appendingPathComponent("widget-snapshot-42.json")
        for url in [marker, snapshot] {
            try files.createDirectory(at: url, withIntermediateDirectories: true)
            try Data([1]).write(to: url.appendingPathComponent("keep"))
        }
        let store = WidgetSnapshotStore(directory: directory)
        #expect(throws: CocoaError.self) { try store.invalidate() }
        for url in [marker, snapshot] {
            #expect(files.fileExists(atPath: url.appendingPathComponent("keep").path))
        }
    }

    @Test(arguments: [false, true])
    func transitionDuringFetchCannotPublishOrSweepNewOwner(fail: Bool) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        let lifecycle = CollectionLifecycle(profileID: { "A" })
        await withDependencies {
            $0.deckClient.fetchAll = { [DeckInfo(id: DeckID(42), name: "A")] }
            $0.statsClient.fetchGraphs = { search, _ in
                if search.isEmpty && !fail { return GraphsSnapshot() }
                try await MainActor.run {
                    try #require(lifecycle.beginTransition())
                    try store.invalidate()
                    let owner = try store.activate(profileID: "B")
                    for id: Int64 in [0, 42, 99] {
                        try store.write(WidgetSnapshot(
                            deckId: id, deckName: "B", newCount: 0, learnCount: 0, reviewCount: 19,
                            reviewedToday: 0, streak: 0, lastSevenDays: [], snapshotDate: .now
                        ), owner: owner)
                    }
                }
                if fail { throw CancellationError() }
                return GraphsSnapshot()
            }
        } operation: {
            await writeWidgetSnapshot(lifecycle: lifecycle, store: store, reload: {
                Issue.record("An invalidated writer reloaded the widget")
            })
        }
        #expect(store.allSnapshots().map(\.deckId).sorted() == [0, 42, 99])
        #expect(store.read(deckId: 42)?.deckName == "B")
        #expect(store.read(deckId: 0)?.totalDue == 19)
    }

    @Test
    func failedRefreshDoesNotExposePriorOwnerOrReuseTheirForecast() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        let a = CollectionLifecycle(profileID: { "A" })
        let b = CollectionLifecycle(profileID: { "B" })
        await withDependencies {
            $0.deckClient.fetchAll = { [DeckInfo(id: DeckID(42), name: "Shared")] }
            $0.statsClient.fetchGraphs = { _, _ in GraphsSnapshot(futureDue: .init(futureDue: [1: 91])) }
        } operation: {
            await writeWidgetSnapshot(lifecycle: a, store: store, reload: {})
        }
        #expect(store.read(deckId: 42)?.forecast?.futureDue == [1: 91])
        await withDependencies {
            $0.deckClient.fetchAll = { throw CancellationError() }
        } operation: {
            await writeWidgetSnapshot(lifecycle: b, store: store, reload: {})
        }
        #expect(store.allSnapshots().isEmpty)
        await withDependencies {
            $0.deckClient.fetchAll = { [DeckInfo(id: DeckID(42), name: "Shared")] }
            $0.statsClient.fetchGraphs = { _, _ in GraphsSnapshot(futureDue: .init(futureDue: [1: 17])) }
        } operation: {
            await writeWidgetSnapshot(lifecycle: b, store: store, reload: {})
        }
        #expect(store.read(deckId: 42)?.forecast?.futureDue == [1: 17])
    }
}
