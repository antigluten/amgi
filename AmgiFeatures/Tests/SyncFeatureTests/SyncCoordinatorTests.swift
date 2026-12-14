//
//  SyncCoordinatorTests.swift
//  SyncFeatureTests
//
//  Created by Vladimir Gusev on 02.05.2026.
//

import Testing
import Foundation
import Dependencies
import Sharing
import AnkiKit
import AnkiClients
import AppCore
import AppShared
@testable import SyncFeature

@Suite("SyncCoordinator state machine", .serialized)
@MainActor final class SyncCoordinatorTests {
    private let domain = "SyncCoordinatorTests.\(UUID().uuidString)"

    deinit {
        UserDefaults(suiteName: domain)?.removePersistentDomain(forName: domain)
    }

    private func makeCoordinator() throws -> SyncCoordinator {
        let defaults = try #require(UserDefaults(suiteName: domain))
        let coordinator = SyncCoordinator(mediaPollInterval: .zero, lifecycle: CollectionLifecycle(profileID: { "test" }))
        coordinator.defaults = defaults
        coordinator.clearCredentials = {}
        return coordinator
    }

    @Test @MainActor
    func startSyncWaitsForMediaCompletion() async throws {
        let summary = SyncSummary(cardsPushed: 5, cardsPulled: 3)
        let statuses = MediaStatusQueue(progress: MediaSyncProgress(
            checked: "Checked: 12",
            added: "Added: 7\u{2191} 0\u{2193}",
            removed: "Removed: 0\u{2191} 0\u{2193}"
        ))
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = { summary }
            $0.syncClient.mediaSyncStatus = { try await statuses.next() }
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await statuses.barrier.whilePaused(coordinator) {
                #expect(coordinator.state == .syncingMedia("Checked: 12 \u{00B7} Added: 7\u{2191} 0\u{2193}"))
            }
            guard case .success(let resultSummary) = coordinator.state else {
                Issue.record("expected .success, got \(coordinator.state)")
                return
            }
            #expect(resultSummary == summary)
            #expect(coordinator.lastSuccessfulSync != nil)
        }
    }

    @Test @MainActor
    func mediaSyncErrorSurfacesButKeepsTheCollectionSyncRecord() async throws {
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = { SyncSummary() }
            $0.syncClient.mediaSyncStatus = {
                throw SyncError(message: "Media checksum mismatch")
            }
        } operation: {
            let before = Date()
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await coordinator.waitForSync()
            guard case .error(let message) = coordinator.state else {
                Issue.record("expected .error, got \(coordinator.state)")
                return
            }
            #expect(message.contains("Media checksum mismatch"))
            #expect((coordinator.lastSuccessfulSync ?? .distantPast) >= before)
        }
    }

    @Test @MainActor
    func cancelDuringMediaSyncAbortsBackendTask() async throws {
        let abortRecorder = AsyncFlag()
        let statuses = MediaStatusQueue(progress: MediaSyncProgress(
            checked: "Checked: 4",
            added: "Added: 1\u{2191} 0\u{2193}",
            removed: "Removed: 0\u{2191} 0\u{2193}"
        ))
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = { SyncSummary() }
            $0.syncClient.mediaSyncStatus = { try await statuses.next() }
            $0.syncClient.abortMediaSync = { await abortRecorder.set() }
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await statuses.barrier.whilePaused(coordinator) {
                #expect(coordinator.state == .syncingMedia("Checked: 4 \u{00B7} Added: 1\u{2191} 0\u{2193}"))
                coordinator.cancel()
            }
            #expect(coordinator.state == .idle)
            #expect(await abortRecorder.value)
        }
    }

    @Test @MainActor
    func cancelAndWaitReturnsAfterThePollLoopAndAbortHaveUnwound() async throws {
        let abortRecorder = AsyncFlag()
        let statuses = MediaStatusQueue()
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = { SyncSummary() }
            $0.syncClient.mediaSyncStatus = { try await statuses.next() }
            $0.syncClient.abortMediaSync = { await abortRecorder.set() }
            $0.syncClient.abortSync = {}
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await statuses.barrier.whilePaused(coordinator) {
                #expect(coordinator.state == .syncingMedia(String(localized: "Syncing media…", bundle: .module)))
                await coordinator.cancelAndWait()
                #expect(coordinator.state == .idle)
                #expect(await abortRecorder.value)
            }
            // The gate is open again: a new sync may start at once.
            await coordinator.startSync()
            #expect(coordinator.state == .syncing(message: String(localized: "Connecting…", bundle: .module)))
            await coordinator.cancelAndWait()
        }
    }

    @Test @MainActor
    func startSyncErrorTransitions() async throws {
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = {
                throw SyncError(message: "Network unreachable")
            }
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await coordinator.waitForSync()
            guard case .error(let message) = coordinator.state else {
                Issue.record("expected .error, got \(coordinator.state)")
                return
            }
            #expect(message.contains("Network unreachable"))
            #expect(coordinator.logEntries.contains { $0.level == .error })
        }
    }

    @Test @MainActor
    func needsFullSyncRequiresUserChoice() async throws {
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = { throw SyncError.fullSyncRequired }
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await coordinator.waitForSync()
            guard case .needsFullSync = coordinator.state else {
                Issue.record("expected .needsFullSync, got \(coordinator.state)")
                return
            }
        }
    }

    @Test @MainActor
    func fullUploadRequiresUserChoiceAndUploadsNothing() async throws {
        let uploads = UploadRecorder()
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = { throw SyncError.fullUploadRequired }
            $0.syncClient.fullSync = { _ in await uploads.record() }
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await coordinator.waitForSync()
            guard case .needsFullSync(let requirement) = coordinator.state else {
                Issue.record("expected .needsFullSync, got \(coordinator.state)")
                return
            }
            #expect(requirement == .serverEmpty)
            #expect(await uploads.called == false)
        }
    }

    @Test @MainActor
    func confirmFullSyncUpload() async throws {
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = { throw SyncError.fullSyncRequired }
            $0.syncClient.fullSync = { _ in /* success */ }
            $0.syncClient.mediaSyncStatus = { MediaSyncStatus(active: false, progress: nil) }
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await coordinator.waitForSync()
            await coordinator.confirmFullSync(direction: .upload)
            await coordinator.waitForSync()
            guard case .success = coordinator.state else {
                Issue.record("expected .success after upload, got \(coordinator.state)")
                return
            }
        }
    }

    @Test @MainActor
    func mergeReportsMediaFailure() async throws {
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = { throw SyncError.fullSyncRequired }
            $0.syncClient.merge = { _ in }
            $0.syncClient.mediaSyncStatus = { throw SyncError(message: "disk full") }
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await coordinator.waitForSync()
            await coordinator.mergeFullSync()
            await coordinator.waitForSync()
            guard case .error(let message) = coordinator.state else {
                Issue.record("expected .error after media failure, got \(coordinator.state)")
                return
            }
            #expect(message.contains("disk full"))
        }
    }

    @Test @MainActor
    func mergeSuccessClearsFullSyncFlagAndStampsSyncTime() async throws {
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = { throw SyncError.fullSyncRequired }
            $0.syncClient.merge = { _ in }
            $0.syncClient.mediaSyncStatus = { MediaSyncStatus(active: false, progress: nil) }
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await coordinator.waitForSync()
            let key = SyncPreferences.Keys.needsFullSyncForCurrentUser()
            #expect(coordinator.defaults.bool(forKey: key))
            await coordinator.mergeFullSync()
            await coordinator.waitForSync()
            guard case .success = coordinator.state else {
                Issue.record("expected .success after merge, got \(coordinator.state)")
                return
            }
            #expect(!coordinator.defaults.bool(forKey: key))
            #expect(coordinator.lastSuccessfulSync != nil)
        }
    }

    @Test @MainActor
    func secondMergeWhileSyncingIsRefused() async throws {
        let merges = CallCounter()
        let barrier = SyncBarrier()
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = { throw SyncError.fullSyncRequired }
            $0.syncClient.merge = { _ in
                await merges.increment()
                try await barrier.pause()
            }
            $0.syncClient.mediaSyncStatus = { MediaSyncStatus(active: false, progress: nil) }
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await coordinator.waitForSync()
            await coordinator.mergeFullSync()
            await barrier.whilePaused(coordinator) {
                await coordinator.mergeFullSync()
            }
            #expect(await merges.count == 1)
        }
    }

    @Test @MainActor
    func logEntriesCappedAt100() throws {
        try withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
        } operation: {
            let coordinator = try makeCoordinator()
            for i in 0..<200 {
                coordinator.appendLog("entry \(i)")
            }
            #expect(coordinator.logEntries.count == 100)
            #expect(coordinator.logEntries.first?.message == "entry 100")
            #expect(coordinator.logEntries.last?.message == "entry 199")
        }
    }

    @Test @MainActor
    func signOutClearsStateAndCancelsActive() async throws {
        let barrier = SyncBarrier()
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = {
                try await barrier.pause()
                return SyncSummary()
            }
            $0.syncClient.abortSync = {}
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await barrier.whilePaused(coordinator) {
                await coordinator.signOut()
            }
            #expect(coordinator.state == .noServer)
            #expect(coordinator.requiresLogin == false)
        }
    }

    @Test @MainActor
    func cancelMidSync() async throws {
        let abortRecorder = AsyncFlag()
        let barrier = SyncBarrier()
        try await withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
            $0.syncClient.sync = {
                try await barrier.pause()
                return SyncSummary()
            }
            $0.syncClient.abortSync = { await abortRecorder.set() }
        } operation: {
            let coordinator = try makeCoordinator()
            await coordinator.startSync()
            await barrier.whilePaused(coordinator) {
                coordinator.cancel()
                #expect(coordinator.state == .syncing(message: String(localized: "Connecting…", bundle: .module)))
                #expect(coordinator.logEntries.contains { $0.message == String(localized: "Cancelling sync", bundle: .module) })
            }
            #expect(coordinator.state == .idle)
            #expect(coordinator.logEntries.contains { $0.message == String(localized: "Sync cancelled", bundle: .module) })
            #expect(await abortRecorder.value)
        }
    }

    @Test @MainActor
    func appendLogIncrementsAndOrders() throws {
        try withDependencies {
            $0.appStorageKeyFormatWarningEnabled = false
        } operation: {
            let coordinator = try makeCoordinator()
            coordinator.appendLog("first")
            coordinator.appendLog("second", level: .warning)
            coordinator.appendLog("third", level: .error)
            #expect(coordinator.logEntries.count == 3)
            #expect(coordinator.logEntries[0].message == "first")
            #expect(coordinator.logEntries[0].level == .info)
            #expect(coordinator.logEntries[2].level == .error)
        }
    }
}

private actor CallCounter {
    private(set) var count = 0

    func increment() {
        count += 1
    }
}

private actor UploadRecorder {
    private(set) var called = false

    func record() {
        called = true
    }
}

private struct SyncBarrier: Sendable {
    private let entered = AsyncStream<Void>.makeStream()
    private let release = AsyncStream<Void>.makeStream()

    func pause() async throws {
        entered.continuation.yield(())
        for await _ in release.stream {}
        try Task.checkCancellation()
    }

    @MainActor
    func whilePaused(_ coordinator: SyncCoordinator, check: @MainActor () async -> Void) async {
        let completion = Task {
            await coordinator.waitForSync()
            entered.continuation.finish()
        }
        var events = entered.stream.makeAsyncIterator()
        if await events.next() != nil {
            await check()
        } else {
            Issue.record("Sync finished before reaching the barrier: \(coordinator.state)")
        }
        release.continuation.finish()
        await completion.value
    }
}

private actor MediaStatusQueue {
    let barrier = SyncBarrier()
    private var first: MediaSyncStatus?

    init(progress: MediaSyncProgress? = nil) {
        first = MediaSyncStatus(active: true, progress: progress)
    }

    func next() async throws -> MediaSyncStatus {
        if let first {
            self.first = nil
            return first
        }
        try await barrier.pause()
        return MediaSyncStatus(active: false, progress: nil)
    }
}

private actor AsyncFlag {
    private(set) var value = false

    func set() {
        value = true
    }
}
