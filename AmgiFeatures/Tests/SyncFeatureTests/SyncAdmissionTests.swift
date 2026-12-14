import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Testing
@testable import SyncFeature

@MainActor
@Suite(.timeLimit(.minutes(1))) struct SyncAdmissionTests {
    @Test func transitionWaitsForShortcutAndRejectsReentry() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let (started, signal) = AsyncStream<Void>.makeStream()
        let (resume, finish) = AsyncStream<Void>.makeStream()
        let (aborted, abort) = AsyncStream<Void>.makeStream()
        let blocked = Task { for await _ in resume {} }
        await withDependencies {
            $0.syncClient.sync = {
                signal.finish()
                await blocked.value
                return SyncSummary()
            }
            $0.syncClient.abortSync = { abort.finish() }
        } operation: {
            let lifecycle = CollectionLifecycle(profileID: { "test" })
            let coordinator = SyncCoordinator(lifecycle: lifecycle)
            coordinator.defaults = defaults
            let shortcut = Task { try await coordinator.runShortcut() }
            for await _ in started {}
            await coordinator.startSync()
            #expect(coordinator.state == .idle)
            #expect(lifecycle.beginTransition())
            var drained = false
            let drain = Task {
                await lifecycle.drain()
                drained = true
            }
            for await _ in aborted {}
            #expect(!drained)
            finish.finish()
            await drain.value
            #expect(drained)
            await #expect(throws: CancellationError.self) { try await shortcut.value }
            await #expect(throws: SyncError.self) { try await coordinator.runShortcut() }
            #expect(coordinator.lastSuccessfulSync == nil)
            lifecycle.finishTransition()
        }
    }

    @Test func shortcutCompletesAtCollectionBoundaryWithoutPresentingSync() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try await withDependencies {
            $0.syncClient.sync = { SyncSummary(cardsPushed: 7) }
        } operation: {
            let coordinator = SyncCoordinator(lifecycle: CollectionLifecycle(profileID: { "test" }))
            coordinator.defaults = defaults
            let summary = try await coordinator.runShortcut()
            #expect(summary.cardsPushed == 7)
            #expect(coordinator.lastSuccessfulSync != nil)
            #expect(coordinator.state == .idle)
        }
    }

    @Test func cancellationPreservesMergeRecoveryLocation() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let (started, signal) = AsyncStream<Void>.makeStream()
        let (resume, finish) = AsyncStream<Void>.makeStream()
        await withDependencies {
            $0.syncClient.sync = { throw SyncError.fullSyncRequired }
            $0.syncClient.merge = { _ in
                signal.finish()
                for await _ in resume {}
                throw SyncError(message: "Interrupted", recoveryBackupPath: "/synthetic/backup.apkg")
            }
            $0.syncClient.abortSync = { finish.finish() }
        } operation: {
            let coordinator = SyncCoordinator(lifecycle: CollectionLifecycle(profileID: { "test" }))
            coordinator.defaults = defaults
            await coordinator.startSync()
            await coordinator.waitForSync()
            await coordinator.mergeFullSync()
            for await _ in started {}
            await #expect(throws: SyncError.self) { try await coordinator.runShortcut() }
            await coordinator.cancelAndWait()
            guard case .error(let message) = coordinator.state else {
                Issue.record("Lost recovery location")
                return
            }
            #expect(message.contains("/synthetic/backup.apkg"))
        }
    }
}
