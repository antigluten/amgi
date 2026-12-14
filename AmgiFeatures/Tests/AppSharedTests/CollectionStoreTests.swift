//
//  CollectionStoreTests.swift
//  AppSharedTests
//
//  Created by Vladimir Gusev on 11.07.2026.
//

import Testing
import Foundation
import Dependencies
import AnkiKit
import AnkiClients
@testable import AppShared

/// Thread-safe fetch counter for asserting coalescing.
private final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0
    var count: Int { lock.withLock { _count } }
    func bump() { lock.withLock { _count += 1 } }
}

private let sampleTree = [
    DeckTreeNode(
        id: DeckID(1), name: "Korean", fullName: "Korean",
        counts: DeckCounts(newCount: 1, learnCount: 2, reviewCount: 3),
        isFiltered: false, children: []
    )
]

@Suite("CollectionStore")
struct CollectionStoreTests {

    @Test @MainActor
    func concurrentReadersShareOneFetch() async throws {
        let counter = CallCounter()
        try await withDependencies {
            $0.deckClient.fetchTree = {
                counter.bump()
                try await Task.sleep(for: .milliseconds(50))
                return sampleTree
            }
        } operation: {
            let store = CollectionStore()
            async let a = store.tree()
            async let b = store.tree()
            let (treeA, treeB) = try await (a, b)
            #expect(treeA.count == 1)
            #expect(treeB.count == 1)
            #expect(counter.count == 1)
        }
    }

    @MainActor private final class Profile {
        var id = "Alpha"
    }

    @Test @MainActor
    func profileSwitchDoesNotReuseDecksWithTheSameID() async throws {
        let profile = Profile()
        try await withDependencies {
            $0.deckClient.fetchTree = {
                let name = await profile.id
                return [DeckTreeNode(id: DeckID(1), name: name, fullName: name,
                                     counts: .zero, isFiltered: false, children: [])]
            }
        } operation: {
            let store = CollectionStore(profileID: { profile.id })
            for name in ["Alpha", "Bravo", "Alpha"] {
                profile.id = name
                let tree = try await store.tree()
                #expect(tree.first?.name == name)
            }
        }
    }

    @Test(arguments: [false, true]) @MainActor
    func switchingDuringFetchRejectsTheOldResult(switchBack: Bool) async throws {
        let (started, start) = AsyncStream<Void>.makeStream()
        let (release, finish) = AsyncStream<Void>.makeStream()
        let counter = CallCounter()
        try await withDependencies {
            $0.deckClient.fetchTree = {
                counter.bump()
                guard counter.count == 1 else { return [] }
                start.finish()
                for await _ in release {}
                return sampleTree
            }
        } operation: {
            let profile = Profile()
            let store = CollectionStore(profileID: { profile.id })
            let previous = Task { try await store.tree() }
            for await _ in started {}
            profile.id = "Bravo"
            store.invalidateAll()
            if switchBack {
                profile.id = "Alpha"
                store.invalidateAll()
            }
            defer { finish.finish() }
            let current = try await store.tree()
            #expect(current.isEmpty)
            finish.finish()
            await #expect(throws: CancellationError.self) { try await previous.value }
            let cached = try await store.tree()
            #expect(cached.isEmpty)
            #expect(counter.count == 2)
        }
    }

    @Test @MainActor
    func cachedTreeIsReusedUntilInvalidated() async throws {
        let counter = CallCounter()
        try await withDependencies {
            $0.deckClient.fetchTree = {
                counter.bump()
                return sampleTree
            }
        } operation: {
            let store = CollectionStore()
            _ = try await store.tree()
            _ = try await store.tree()
            #expect(counter.count == 1)

            store.apply(CollectionChanges(deck: true))
            _ = try await store.tree()
            #expect(counter.count == 2)
        }
    }

    @Test @MainActor
    func irrelevantChangesDoNotInvalidate() async throws {
        try await withDependencies {
            $0.deckClient.fetchTree = { sampleTree }
        } operation: {
            let store = CollectionStore()
            _ = try await store.tree()
            let before = store.generation
            store.apply(CollectionChanges(tag: true, notetype: true))
            #expect(store.generation == before)
        }
    }

    @Test @MainActor
    func invalidateAllBumpsGeneration() async throws {
        await withDependencies {
            $0.deckClient.fetchTree = { sampleTree }
        } operation: {
            let store = CollectionStore()
            let before = store.generation
            store.invalidateAll()
            #expect(store.generation == before + 1)
        }
    }
}
