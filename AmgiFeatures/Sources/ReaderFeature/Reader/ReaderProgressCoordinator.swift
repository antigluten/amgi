//
//  ReaderProgressCoordinator.swift
//  ReaderFeature
//
//  Created by Vladimir Gusev on 05.05.2026.
//

import AppCore
import AppShared
import OSLog
import Reader
import AnkiClients
import Dependencies
import Foundation

/// Bridges the local `ReaderProgressStore` (UserDefaults) and the
/// `ReaderProgressSyncClient` (Anki collection config). The library and
/// chapter views talk to this single API so save/load semantics stay
/// consistent — last-write-wins per book using `updatedAt`.
@MainActor
struct ReaderProgressCoordinator {
    let store: ReaderProgressStore?
    private let lifecycle: CollectionLifecycle
    private let token: CollectionLifecycle.Token?

    @Dependency(\.readerProgressSyncClient) private var sync

    init(
        userDefaults: UserDefaults = .standard,
        lifecycle: CollectionLifecycle = .shared,
        profileCreatedAt: Date = AccountStore.shared.current.createdAt
    ) {
        self.lifecycle = lifecycle
        token = lifecycle.current
        store = token.map { token in
            let creation = profileCreatedAt.timeIntervalSinceReferenceDate.bitPattern
            return ReaderProgressStore(
                userDefaults: userDefaults,
                keyNamespace: "amgi.reader.v2.\(token.profileID).\(creation).progress"
            )
        }
    }

    /// Returns the resolved progress for a book, preferring the more
    /// recent of local vs. collection. If the collection has the newer
    /// payload, it's also written back to local so subsequent reads
    /// don't have to round-trip.
    func resolved(bookID: String) async -> ReaderSavedProgress? {
        guard let token, let store, lifecycle.beginAccess(token) else { return nil }
        defer { lifecycle.endAccess() }
        let collection = try? await sync.loadManifest()?.entries[bookID]
        guard lifecycle.current == token else { return nil }
        let local = store.load(bookID: bookID)
        guard !Task.isCancelled else { return local }

        let winner: ReaderSavedProgress?
        switch (local, collection) {
        case let (l?, c?): winner = c.updatedAt > l.updatedAt ? c : l
        case let (l?, nil): winner = l
        case let (nil, c?): winner = c
        default: winner = nil
        }

        if let winner, winner != local {
            store.save(bookID: bookID, payload: winner)
        }
        return winner
    }

    /// Saves locally first, then mirrors to the Anki collection config in
    /// the background. Both sides receive the same payload so collisions
    /// resolve identically on every device.
    @discardableResult
    func save(bookID: String, chapterID: Int64, progress: Double) -> Task<Void, Never>? {
        guard let store, let token, lifecycle.current == token else { return nil }
        store.save(bookID: bookID, chapterID: chapterID, progress: progress)
        store.markPendingPush(bookID: bookID)
        return Task(priority: .background) { await push(bookID: bookID) }
    }

    /// Re-pushes any progress whose collection-side write never landed.
    /// Called at reader-library appear.
    func flushPendingPushes() async {
        guard let store else { return }
        for bookID in store.pendingPushBookIDs() {
            guard !Task.isCancelled, lifecycle.current == token else { return }
            await push(bookID: bookID)
        }
    }

    private func push(bookID: String) async {
        guard let token, let store, lifecycle.beginAccess(token) else { return }
        defer { lifecycle.endAccess() }
        guard let payload = store.load(bookID: bookID) else {
            store.clearPendingPush(bookID: bookID)
            return
        }
        do {
            _ = try await sync.pushBookProgress(bookID, payload)
            if store.load(bookID: bookID) == payload {
                store.clearPendingPush(bookID: bookID)
            }
        } catch {
            Log.reader.error("Reading-progress push failed for \(bookID, privacy: .public): \(error)")
        }
    }
}
