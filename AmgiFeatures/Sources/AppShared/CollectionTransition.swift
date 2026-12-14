import AppCore
import Dependencies
import Foundation

@MainActor
package struct CollectionTransition {
    package enum Failure: Error { case rollback }

    var available: () -> Bool
    var begin: (_ switching: Bool) -> Bool
    var revokeSnapshots: () throws -> Void
    var drain: @MainActor () async -> Void
    var finish: (_ switching: Bool) -> Void
    var markUnavailable: () -> Void
    var selectedID: () -> String
    var contains: (String) -> Bool
    var removeFiles: (String) throws -> Void
    var resetSpotlight: (String) -> Void

    package static var live: Self {
        let lifecycle = CollectionLifecycle.shared
        @Dependency(\.collectionStore) var collectionStore
        return Self(
            available: { lifecycle.current != nil },
            begin: { switching in
                guard lifecycle.beginTransition() else { return false }
                if switching { WordSpotlightController.shared.beginProfileSwitch() }
                return true
            },
            revokeSnapshots: invalidateWidgetSnapshots,
            drain: { await lifecycle.drain() },
            finish: { switching in
                collectionStore.invalidateAll()
                lifecycle.finishTransition(collectionUnchanged: !switching)
                if switching, lifecycle.current != nil { WordSpotlightController.shared.finishProfileSwitch() }
            },
            markUnavailable: { lifecycle.markUnavailable() },
            selectedID: { AccountStore.shared.selectedID },
            contains: { id in AccountStore.shared.accounts.contains { $0.id == id } },
            removeFiles: { id in
                try CollectionFiles.remove(in: AccountStore.collectionRoot, profileID: id)
            },
            resetSpotlight: { WordSpotlightController.shared.reset(profileID: $0) }
        )
    }

    package func recoverAtStartup(profileID: String, clearCredentials: (String) throws -> Void) async throws {
        try await reset(profileID: profileID, cancelSync: {}, close: {}, clearCredentials: clearCredentials)
    }

    package func reset(
        profileID: String,
        cancelSync: @MainActor () async -> Void,
        close: @MainActor () async throws -> Void,
        clearCredentials: (String) throws -> Void
    ) async throws {
        let needsClose = available()
        guard selectedID() == profileID, begin(false) else { throw CancellationError() }
        defer { finish(false) }
        try revokeSnapshots()
        await drain()
        await cancelSync()
        guard selectedID() == profileID, contains(profileID) else { throw CancellationError() }
        if needsClose { try await close() }
        markUnavailable()
        guard selectedID() == profileID else { throw CancellationError() }
        try removeFiles(profileID)
        resetSpotlight(profileID)
        try clearCredentials(profileID)
    }

    package func switchProfile(
        from previous: String,
        to target: String,
        cancelSync: @MainActor () async -> Void,
        close: @MainActor () throws -> Void,
        open: (String) throws -> Void,
        commit: () -> Void
    ) async throws -> Bool {
        guard previous != target, available(), begin(true) else { return false }
        defer { finish(true) }
        try revokeSnapshots()
        await drain()
        await cancelSync()
        guard selectedID() == previous, contains(target) else { return false }
        try close()
        do {
            try open(target)
        } catch {
            do {
                try open(previous)
            } catch {
                markUnavailable()
                throw Failure.rollback
            }
            throw error
        }
        commit()
        return true
    }
}
