//
//  SyncCoordinator.swift
//  SyncFeature
//
//  Created by Vladimir Gusev on 02.05.2026.
//

import Foundation
import SwiftUI
import Theme
#if canImport(UIKit)
import UIKit
#endif
import AppCore
package import AppShared
import AnkiClients
package import AnkiKit
import AnkiSync
package import Dependencies

@Observable @MainActor
package final class SyncCoordinator {
    enum SyncState: Sendable, Equatable {
        case idle
        case syncing(message: String)
        case syncingMedia(String)
        case success(SyncSummary)
        case error(String)
        case needsFullSync(SyncFullSyncRequirement)
        case noServer
    }

    private(set) var state: SyncState = .idle
    private(set) var logEntries: [SyncLogEntry] = []
    private(set) var requiresLogin: Bool = false

    var lastSuccessfulSync: Date? {
        lastSyncedAtUnix > 0 ? Date(timeIntervalSince1970: lastSyncedAtUnix) : nil
    }

    @ObservationIgnored @Dependency(\.syncClient) var syncClient
    @ObservationIgnored private var activeTask: Task<Void, Never>?
    @ObservationIgnored private var shortcutTask: Task<SyncSummary, Error>?
    @ObservationIgnored var defaults = UserDefaults.standard
    @ObservationIgnored var clearCredentials: @MainActor () -> Void = {
        KeychainHelper.deleteEndpoint()
        KeychainHelper.deleteHostKey()
        KeychainHelper.deleteUsername()
    }
    let lifecycle: CollectionLifecycle
    /// Set by `cancel()`. Distinct from `activeTask` because cancellation is
    /// advisory — the in-flight FFI call still runs to completion, so the
    /// task handle has to stay put to keep the re-entry gate shut.
    @ObservationIgnored private var isCancelling = false
    @ObservationIgnored private var mediaAbortTask: Task<Void, Never>?
    #if canImport(UIKit)
    @ObservationIgnored private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    #endif
    @ObservationIgnored private var lifecycleObservers: [any NSObjectProtocol] = []
    @ObservationIgnored private let mediaPollInterval: Duration

    // Profile-scoped persisted state. Computed per access — the key embeds
    // the active profile id, and this coordinator is a singleton that
    // outlives in-app profile switches, so the key must never be captured.
    private var lastSyncedAtUnix: Double {
        get { defaults.double(forKey: SyncPreferences.Keys.lastCollectionSyncedAtForCurrentUser()) }
        set { defaults.set(newValue, forKey: SyncPreferences.Keys.lastCollectionSyncedAtForCurrentUser()) }
    }

    private var needsFullSyncFlag: Bool {
        get { defaults.bool(forKey: SyncPreferences.Keys.needsFullSyncForCurrentUser()) }
        set { defaults.set(newValue, forKey: SyncPreferences.Keys.needsFullSyncForCurrentUser()) }
    }

    private static let logCap = 100

    /// Nonisolated so `SyncCoordinatorKey`'s lazy statics can be initialized
    /// from any thread — a `static let` is initialized by whichever thread
    /// touches it first, so the old `MainActor.assumeIsolated` would abort
    /// the process on first resolution from a detached task or background
    /// test. Observer registration is main-actor work, so it hops.
    package nonisolated init(mediaPollInterval: Duration = .milliseconds(250), lifecycle: CollectionLifecycle = .shared) {
        self.lifecycle = lifecycle
        self.mediaPollInterval = mediaPollInterval
        Task { @MainActor [self] in registerLifecycleObservers() }
    }

    /// `isolated deinit` so the observer tokens can be plain main-actor state
    /// instead of `nonisolated(unsafe)` — a nonisolated `deinit` was the only
    /// thing reading them from off the actor, and it is the only reason the
    /// array carried an unchecked escape hatch.
    ///
    /// Tokens from addObserver(forName:object:queue:) were previously
    /// discarded, so the observers outlived any non-singleton instance
    /// and kept calling into a dead coordinator.
    isolated deinit {
        for token in lifecycleObservers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    /// Consumes a pending cancellation: resets state to idle and returns
    /// true if `cancel()` was called while this operation was in flight.
    private func finishCancellationIfNeeded() -> Bool {
        guard isCancelling else { return false }
        isCancelling = false
        appendLog("Sync cancelled", level: .warning)
        // Not over `.noServer`: `signOut()` cancels the in-flight sync and
        // *then* sets `.noServer`, so this completion lands afterwards and
        // would otherwise report a signed-out coordinator as merely idle —
        // i.e. as still having a server configured.
        if case .noServer = state {} else { state = .idle }
        return true
    }

    private func admit() -> Bool {
        lifecycle.beginSync { [weak self] in await self?.cancelAndWait() }
    }

    package func runShortcut() async throws -> SyncSummary {
        try Task.checkCancellation()
        guard admit() else { throw SyncError(message: L("Sync already in progress")) }
        let task = Task {
            try Task.checkCancellation()
            let summary = try await syncClient.sync()
            try Task.checkCancellation()
            lastSyncedAtUnix = Date().timeIntervalSince1970
            needsFullSyncFlag = false
            await writeWidgetSnapshot()
            return summary
        }
        shortcutTask = task
        let result = await withTaskCancellationHandler {
            await task.result
        } onCancel: {
            task.cancel()
        }
        await mediaAbortTask?.value
        mediaAbortTask = nil
        shortcutTask = nil
        lifecycle.endSync()
        return try result.get()
    }

    private func launch(_ operation: @escaping @MainActor () async -> Void) {
        activeTask = Task {
            if !finishCancellationIfNeeded() { await operation() }
            await mediaAbortTask?.value
            mediaAbortTask = nil
            activeTask = nil
            isCancelling = false
            lifecycle.endSync()
        }
    }

    func startSync() async {
        guard admit() else {
            appendLog("Sync already in progress", level: .warning)
            return
        }

        clearLog()
        state = .syncing(message: L("Connecting…"))
        appendLog("Starting sync")

        launch { [self] in
            let client = self.syncClient
            do {
                let summary = try await client.sync()
                let mediaFailure = try await self.awaitMediaCompletion(using: client)
                self.lastSyncedAtUnix = Date().timeIntervalSince1970
                self.needsFullSyncFlag = false
                self.report(mediaFailure: mediaFailure, otherwise: summary)
                // Sync can change counts without any review — refresh widgets
                // or they keep showing the pre-sync collection.
                await writeWidgetSnapshot()
            } catch let error as SyncError where error == .fullSyncRequired || error == .fullUploadRequired {
                guard !self.finishCancellationIfNeeded() else { return }
                let needsUpload = error == .fullUploadRequired
                if needsUpload {
                    self.appendLog("Server requires a full upload", level: .warning)
                } else {
                    self.appendLog("Server requires a full sync", level: .warning)
                }
                self.state = .needsFullSync(needsUpload ? .serverEmpty : .diverged)
                self.needsFullSyncFlag = true
            } catch let error as SyncError where error == .authFailed {
                guard !self.finishCancellationIfNeeded() else { return }
                self.appendLog("Authentication failed", level: .error)
                self.requiresLogin = true
                self.state = .error(L("Authentication failed — please sign in again"))
            } catch {
                guard !self.finishCancellationIfNeeded() else { return }
                self.appendLog("Sync failed: \(error.localizedDescription)", level: .error)
                self.state = .error(error.localizedDescription)
            }
        }
    }

    func confirmFullSync(direction: SyncDirection) async {
        guard case .needsFullSync = state else {
            appendLog("Cannot confirm full sync — not in needsFullSync state", level: .warning)
            return
        }

        guard admit() else { return }
        let label = direction == .upload ? L("Uploading collection") : L("Downloading collection")
        state = .syncing(message: label)
        if direction == .upload {
            appendLog("Full sync started: upload")
        } else {
            appendLog("Full sync started: download")
        }

        launch { [self] in
            let client = self.syncClient
            do {
                try await client.fullSync(direction)
                let mediaFailure = try await self.awaitMediaCompletion(using: client)
                self.lastSyncedAtUnix = Date().timeIntervalSince1970
                self.needsFullSyncFlag = false
                self.report(mediaFailure: mediaFailure, otherwise: SyncSummary())
                // A full download replaces the whole collection — widgets are
                // guaranteed stale without a rewrite.
                await writeWidgetSnapshot()
            } catch {
                guard !self.finishCancellationIfNeeded() else { return }
                self.appendLog("Full sync failed: \(error.localizedDescription)", level: .error)
                self.state = .error(error.localizedDescription)
            }
        }
    }

    func mergeFullSync() async {
        guard case .needsFullSync = state else {
            appendLog("Cannot merge — not in needsFullSync state", level: .warning)
            return
        }

        guard admit() else { return }
        state = .syncing(message: L("Preparing merge..."))
        appendLog("Merge started")

        launch { [self] in
            let client = self.syncClient
            do {
                try await client.merge { message in
                    Task { @MainActor in
                        guard case .syncing = self.state else { return }
                        self.state = .syncing(message: message)
                    }
                }
                let mediaFailure = try await self.awaitMediaCompletion(using: client)
                self.lastSyncedAtUnix = Date().timeIntervalSince1970
                self.needsFullSyncFlag = false
                self.report(mediaFailure: mediaFailure, otherwise: SyncSummary())
                await writeWidgetSnapshot()
            } catch {
                let backup = (error as? SyncError)?.recoveryBackupPath
                guard backup != nil || !self.finishCancellationIfNeeded() else { return }
                var message = error.localizedDescription
                if let backup, !message.contains(backup) { message += "\n\(backup)" }
                self.appendLog("Merge failed: \(message)", level: .error)
                self.state = .error(message)
            }
        }
    }

    func signOut() async {
        cancel()
        clearCredentials()
        appendLog("Signed out")
        state = .noServer
        requiresLogin = false
    }

    /// Called after an in-app profile switch, once the scoping anchor has
    /// flipped: drop the old profile's transient state and re-derive from
    /// the new profile's persisted flags.
    package func resetForProfileSwitch() {
        cancel()
        clearLog()
        requiresLogin = false
        if needsFullSyncFlag {
            state = .needsFullSync(SyncFullSyncRequirement(
                reason: L("A full sync was requested previously and not yet completed"),
                localIsEmpty: false
            ))
        } else {
            state = .idle
        }
    }

    /// Requests cancellation.
    ///
    /// The engine is asked to abort its network step, but the RPC still
    /// returns in its own time. What matters is that
    /// `activeTask` is *not* cleared here: doing so re-opened the re-entry
    /// gate in `startSync`, letting a second sync start while the first was
    /// still mutating the collection. Both then serialized behind the
    /// backend lock and a stale full-download could land after a newer
    /// operation — collection-level data loss. The task clears itself when
    /// the in-flight work actually finishes.
    package func cancel() {
        if let shortcutTask {
            guard mediaAbortTask == nil else { return }
            shortcutTask.cancel()
            mediaAbortTask = Task { try? await syncClient.abortSync() }
            return
        }
        guard activeTask != nil, !isCancelling else { return }
        isCancelling = true
        activeTask?.cancel()
        let abort: @Sendable () async throws -> Void
        if case .syncing = state {
            appendLog("Cancelling sync", level: .warning)
            abort = syncClient.abortSync
        } else if case .syncingMedia = state {
            appendLog("Media sync cancelled", level: .warning)
            abort = syncClient.abortMediaSync
        } else {
            return
        }
        mediaAbortTask = Task { [weak self] in
            do {
                try await abort()
            } catch {
                self?.appendLog(
                    "Failed to abort sync: \(error.localizedDescription)",
                    level: .error
                )
            }
        }
    }

    package func cancelAndWait() async {
        cancel()
        await waitForSync()
    }

    func waitForSync() async {
        if let shortcutTask {
            _ = await shortcutTask.result
            await mediaAbortTask?.value
        } else {
            await activeTask?.value
        }
    }

    // MARK: - Log helpers (used by all behaviors)

    func appendLog(_ message: String.LocalizationValue, level: SyncLogEntry.Level = .info) {
        let entry = SyncLogEntry(message: L(message), level: level)
        logEntries.append(entry)
        if logEntries.count > Self.logCap {
            logEntries.removeFirst(logEntries.count - Self.logCap)
        }
    }

    func clearLog() {
        logEntries.removeAll()
    }
}

private extension SyncCoordinator {
    func awaitMediaCompletion(using client: SyncClient) async throws -> String? {
        do {
            try await waitForMediaCompletion(using: client)
            return nil
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            return error.localizedDescription
        }
    }

    func report(mediaFailure: String?, otherwise summary: SyncSummary) {
        guard let mediaFailure else {
            appendLog("Sync complete: \(summary.cardsPushed) pushed, \(summary.cardsPulled) pulled")
            state = .success(summary)
            return
        }
        appendLog("Collection synced; media sync failed: \(mediaFailure)", level: .error)
        state = .error(L("Collection synced, but media failed: \(mediaFailure)"))
    }

    static func mediaProgressMessage(_ progress: MediaSyncProgress?) -> String {
        guard let progress else { return L("Syncing media\u{2026}") }
        return "\(progress.checked) \u{00B7} \(progress.added)"
    }

    func waitForMediaCompletion(using client: SyncClient) async throws {
        while true {
            try Task.checkCancellation()
            let status = try await client.mediaSyncStatus()
            try Task.checkCancellation()
            guard status.active else { return }

            state = .syncingMedia(Self.mediaProgressMessage(status.progress))
            try await Task.sleep(for: mediaPollInterval)
        }
    }

    func registerLifecycleObservers() {
        #if canImport(UIKit)
        let center = NotificationCenter.default
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.beginBackgroundExecutionIfNeeded()
            }
        })
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.endBackgroundExecutionIfNeeded()
            }
        })
        #endif

        if needsFullSyncFlag {
            state = .needsFullSync(SyncFullSyncRequirement(
                reason: L("A full sync was requested previously and not yet completed"),
                localIsEmpty: false
            ))
        }
    }

    func beginBackgroundExecutionIfNeeded() {
        #if canImport(UIKit)
        let isSyncing: Bool
        switch state {
        case .syncing, .syncingMedia: isSyncing = true
        default: isSyncing = false
        }
        guard isSyncing, backgroundTaskID == .invalid else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "AmgiSync") { [weak self] in
            // System forced expiration — end task and let cancel() handle state.
            Task { @MainActor in
                self?.endBackgroundExecutionIfNeeded()
                self?.cancel()
            }
        }
        appendLog("Backgrounded mid-sync — extending execution window")
        #endif
    }

    func endBackgroundExecutionIfNeeded() {
        #if canImport(UIKit)
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
        appendLog("Foreground resumed — released BG task")
        #endif
    }
}

private enum SyncCoordinatorKey: DependencyKey {
    static let liveValue = SyncCoordinator()
    static let testValue = SyncCoordinator(lifecycle: CollectionLifecycle())
}

extension DependencyValues {
    package var syncCoordinator: SyncCoordinator {
        get { self[SyncCoordinatorKey.self] }
        set { self[SyncCoordinatorKey.self] = newValue }
    }
}
