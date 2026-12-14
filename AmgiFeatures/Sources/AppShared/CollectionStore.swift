//
//  CollectionStore.swift
//  AppShared
//
//  Created by Vladimir Gusev on 11.07.2026.
//

import AnkiClients
public import AnkiKit
public import Dependencies
import Foundation
public import Observation

/// Single refresh authority for Collection reads — deck tree (+ its due
/// counts) in v1. Screens key `.task(id: store.generation)` so an
/// Invalidation re-runs their load; mutations hand their
/// `CollectionChanges` to `apply(_:)`; sync/import/review-end call
/// `invalidateAll()`.
@Observable
@MainActor
public final class CollectionStore {
    /// Bumped by every Invalidation that affects the deck tree.
    public private(set) var generation = 0

    /// Nonisolated so `CollectionStoreKey`'s lazy statics can be initialized
    /// from any thread.
    public nonisolated init(profileID: @escaping @MainActor @Sendable () -> String = ProfileScope.current) {
        self.profileID = profileID
    }

    private let profileID: @MainActor @Sendable () -> String

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient

    private struct Revision: Equatable {
        let profile: String
        let generation: Int
    }

    @ObservationIgnored private var cached: (revision: Revision, tree: [DeckTreeNode])?
    @ObservationIgnored private var inFlight: (revision: Revision, task: Task<[DeckTreeNode], any Error>)?

    /// Read-through deck tree. Concurrent callers share one fetch; a
    /// generation bump makes both the cache and any in-flight fetch stale.
    public func tree() async throws -> [DeckTreeNode] {
        let revision = Revision(profile: profileID(), generation: generation)
        if let cached, cached.revision == revision { return cached.tree }
        let task: Task<[DeckTreeNode], any Error>
        if let inFlight, inFlight.revision == revision {
            task = inFlight.task
        } else {
            let client = deckClient
            task = Task { try await client.fetchTree() }
            inFlight = (revision, task)
        }
        defer {
            if inFlight?.task == task { inFlight = nil }
        }
        let tree = try await task.value
        guard generation == revision.generation, profileID() == revision.profile else {
            throw CancellationError()
        }
        cached = (revision, tree)
        return tree
    }

    public func apply(_ changes: CollectionChanges) {
        guard changes.affectsDeckTree else { return }
        generation += 1
    }

    public func invalidateAll() {
        generation += 1
    }
}

private enum CollectionStoreKey: DependencyKey {
    // `static let` is initialized lazily by whichever thread touches it
    // first, which is not guaranteed to be the main thread. The old
    // `MainActor.assumeIsolated { ... }` would therefore trip "Incorrect
    // actor executor assumption" and abort the process if first resolved
    // from any Task.detached (there are 15+) or a background test.
    static let liveValue = CollectionStore()
    static let testValue = CollectionStore()
}

extension DependencyValues {
    public var collectionStore: CollectionStore {
        get { self[CollectionStoreKey.self] }
        set { self[CollectionStoreKey.self] = newValue }
    }
}
