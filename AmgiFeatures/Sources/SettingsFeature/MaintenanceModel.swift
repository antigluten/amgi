//
//  MaintenanceModel.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 26.06.2026.
//

import AppShared
import AnkiBackend
import AnkiServices
import AnkiSync
import Dependencies
import Foundation
import SyncFeature
import Theme

/// Collection-maintenance I/O for the settings screen. Owns the backend and
/// collection-service dependencies plus the status message so the view
/// carries no `@Dependency`; the reset confirmation-dialog flag stays on the
/// view.
@Observable
@MainActor
final class MaintenanceModel {
    var statusMessage: String = ""

    @ObservationIgnored @Dependency(\.ankiBackend) private var backend
    @ObservationIgnored @Dependency(\.collectionService) private var collectionService
    @ObservationIgnored @Dependency(\.syncCoordinator) private var syncCoordinator

    private(set) var isChecking = false
    private(set) var isResetting = false

    func checkDatabase() async {
        guard !isChecking, !isResetting, CollectionLifecycle.shared.current != nil else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            // A full-collection integrity check is one of the longest
            // blocking calls the engine has; running it on the main actor
            // froze Settings outright and risked a watchdog kill.
            let service = collectionService
            let problems = try await backendOffload { try service.checkDatabase() }
            statusMessage = problems.isEmpty
                ? L("Database check passed")
                : L("Database check completed:\n\(problems.joined(separator: "\n"))")
        } catch {
            statusMessage = L("Database check error: \(error.localizedDescription)")
        }
    }

    /// Deletes the **active profile's** collection and credentials.
    ///
    /// Scoped to one profile deliberately. The keychain helpers are
    /// per-profile, so the old whole-`AnkiCollection` delete destroyed every
    /// profile's data while leaving the other profiles' logins and registry
    /// entries intact — the app would restart listing profiles whose data
    /// was gone but whose sync credentials still worked, and the next sync
    /// could push an empty collection up.
    func resetEverything(for profileID: String) async {
        guard !isChecking, !isResetting else { return }
        isResetting = true
        defer { isResetting = false }
        do {
            try await CollectionTransition.live.reset(
                profileID: profileID,
                cancelSync: { await self.syncCoordinator.cancelAndWait() },
                close: {
                    let backend = self.backend
                    try await backendOffload { try backend.closeCollection() }
                },
                clearCredentials: KeychainHelper.removeAll(forProfile:)
            )
            statusMessage = L("Reset complete. Please restart the app.")
        } catch {
            statusMessage = L("Reset failed: \(error.localizedDescription)")
        }
    }
}
