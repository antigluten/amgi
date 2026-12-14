//
//  ProfileSwitching.swift
//  RootFeature
//
//  Created by Vladimir Gusev on 29.08.2026.
//

import AppCore
import AppShared
import AnkiBackend
import Dependencies
import Foundation
import Theme
import SyncFeature

/// Creates the profile's directory layout if needed and opens its collection
/// on `backend`. Shared by the bootstrap and in-app profile switching.
@MainActor
func openCollection(for profileID: String, backend: AnkiBackend) throws {
    try AppSignpost.measure("OpenCollection") {
        let ankiDir = try CollectionFiles.directory(in: AccountStore.collectionRoot, profileID: profileID)
        try FileManager.default.createDirectory(at: ankiDir, withIntermediateDirectories: true)
        let mediaPath = ankiDir.appendingPathComponent("media").path
        try FileManager.default.createDirectory(atPath: mediaPath, withIntermediateDirectories: true)
        try backend.openCollection(
            collectionPath: ankiDir.appendingPathComponent("collection.anki2").path,
            mediaFolderPath: mediaPath,
            mediaDbPath: ankiDir.appendingPathComponent("media.db").path
        )
    }
}

/// In-app profile switch: cancels any running sync, swaps the open collection
/// on the shared backend, flips the scoping anchor (sync prefs + keychain
/// identity), resets sync state, and refreshes widgets.
@MainActor
func switchProfile(to account: AmgiAccount) async {
    let store = AccountStore.shared
    @Dependency(\.ankiBackend) var backend
    @Dependency(\.syncCoordinator) var syncCoordinator

    do {
        _ = try await CollectionTransition.live.switchProfile(
            from: store.selectedID, to: account.id,
            cancelSync: { await syncCoordinator.cancelAndWait() },
            close: { try backend.closeCollection() },
            open: { try openCollection(for: $0, backend: backend) },
            commit: {
                store.select(account)
                store.switchFailure = nil
                syncCoordinator.resetForProfileSwitch()
            }
        )
    } catch CollectionTransition.Failure.rollback {
        store.switchFailure = L("""
            Couldn't open either profile's collection. Quit and reopen \
            Amgi. If that doesn't help, reset the collection from \
            Settings > Maintenance.
            """)
    } catch {
        store.switchFailure = error.localizedDescription
    }
    if CollectionLifecycle.shared.current != nil { await writeWidgetSnapshot() }
}
