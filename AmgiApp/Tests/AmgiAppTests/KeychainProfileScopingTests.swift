//
//  KeychainProfileScopingTests.swift
//  AmgiAppTests
//
//  Created by Vladimir Gusev on 29.07.2026.
//

import Foundation
import Security
import Testing
import AnkiSync
import AnkiClients
import AnkiServices
import Dependencies
@testable import AmgiApp

/// Sync identity must be invisible across profiles — the shared-login bug
/// was exactly this. Serialized: the tests flip the process-wide
/// `amgi.selectedUser` anchor.
@Suite(.serialized) struct KeychainProfileScopingTests {
    private static let anchor = "amgi.selectedUser"

    private func withProfile<T>(_ id: String, _ body: () throws -> T) rethrows -> T {
        let defaults = UserDefaults.standard
        let original = defaults.string(forKey: Self.anchor)
        defaults.set(id, forKey: Self.anchor)
        defer {
            if let original {
                defaults.set(original, forKey: Self.anchor)
            } else {
                defaults.removeObject(forKey: Self.anchor)
            }
        }
        return try body()
    }

    @Test(arguments: [false, true])
    func lateLoginCannotSaveIntoAnotherAccount(changeProfile: Bool) async throws {
        let original = UserDefaults.standard.string(forKey: Self.anchor)
        let first = UUID().uuidString
        let second = UUID().uuidString
        defer {
            UserDefaults.standard.set(original, forKey: Self.anchor)
            KeychainHelper.deleteAll(forProfile: first)
            KeychainHelper.deleteAll(forProfile: second)
        }
        UserDefaults.standard.set(first, forKey: Self.anchor)
        try KeychainHelper.saveEndpoint("https://one.invalid")
        await withDependencies {
            $0.syncService.login = { endpoint, _, _ in
                if changeProfile {
                    UserDefaults.standard.set(second, forKey: Self.anchor)
                    try KeychainHelper.saveEndpoint(endpoint)
                } else {
                    try KeychainHelper.saveEndpoint("https://two.invalid")
                }
                return "fixture-key"
            }
        } operation: {
            await #expect(throws: CancellationError.self) {
                _ = try await SyncClient.login(username: "fixture-user", password: "fixture-password")
            }
            #expect(KeychainHelper.loadHostKey() == nil)
            #expect(KeychainHelper.loadUsername() == nil)
        }
    }

    @Test func credentialsSavedInOneProfileAreInvisibleInAnother() throws {
        try withProfile("scoping-test-a") {
            try KeychainHelper.saveHostKey("hostkey-a")
        }
        withProfile("scoping-test-b") {
            #expect(KeychainHelper.loadHostKey() == nil)
        }
        withProfile("scoping-test-a") {
            #expect(KeychainHelper.loadHostKey() == "hostkey-a")
            KeychainHelper.deleteHostKey()
            #expect(KeychainHelper.loadHostKey() == nil)
        }
    }

    private func seedOldEndpoint(_ value: String, account: String, profile: String) throws {
        let entry: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.ankiapp.sync",
            kSecAttrAccount as String: "\(account)__\(profile)",
            kSecValueData as String: Data(value.utf8),
        ]
        let status = SecItemAdd(entry as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.saveFailed(status) }
    }

    @Test(arguments: ["  ", "https://sync.ankiweb.net"])
    func missingOrUnsupportedBaseCannotSyncThroughACachedShard(_ base: String) throws {
        let profile = UUID().uuidString
        try withProfile(profile) {
            defer { KeychainHelper.deleteAll(forProfile: profile) }
            try KeychainHelper.saveCurrentEndpoint("https://shard.example")
            #expect(throws: SyncEndpoint.ValidationError.empty) { try KeychainHelper.syncEndpoint() }
            try seedOldEndpoint(base, account: "sync-endpoint", profile: profile)
            #expect(KeychainHelper.loadEndpoint() == nil)
            let expected: SyncEndpoint.ValidationError = base == "  " ? .empty : .unsupportedServer
            #expect(throws: expected) { try KeychainHelper.syncEndpoint() }
            #expect((KeychainHelper.migrationNotice != nil) == (expected == .unsupportedServer))
            try KeychainHelper.saveEndpoint("https://replacement.example")
            #expect(KeychainHelper.migrationNotice == nil)
        }
    }

    @Test(arguments: ["http://public.example", "https://sync5.ankiweb.net"])
    func cachedRedirectMustStillPassValidation(_ redirect: String) throws {
        let profile = UUID().uuidString
        try withProfile(profile) {
            defer { KeychainHelper.deleteAll(forProfile: profile) }
            try KeychainHelper.saveEndpoint("https://my-server.example")
            try seedOldEndpoint(redirect, account: "sync-current-endpoint", profile: profile)
            #expect(throws: SyncEndpoint.ValidationError.self) { try KeychainHelper.syncEndpoint() }
            try KeychainHelper.saveEndpoint("https://my-server.example")
            #expect(try KeychainHelper.syncEndpoint() == "https://my-server.example")
        }
    }

    @Test func resavingTheSameServerOrRejectingAnEditKeepsTheSession() throws {
        let profile = UUID().uuidString
        try withProfile(profile) {
            defer { KeychainHelper.deleteAll(forProfile: profile) }
            try KeychainHelper.saveEndpoint("https://first.example")
            try KeychainHelper.saveHostKey("test-session")
            try KeychainHelper.saveUsername("test-account")
            try KeychainHelper.saveCurrentEndpoint("https://shard.first.example")
            try KeychainHelper.saveEndpoint(" first.example ")
            #expect(throws: SyncEndpoint.ValidationError.unsupportedServer) {
                try KeychainHelper.saveEndpoint("sync.ankiweb.net")
            }
            #expect(KeychainHelper.loadHostKey() == "test-session")
            #expect(KeychainHelper.loadUsername() == "test-account")
            #expect(try KeychainHelper.syncEndpoint() == "https://shard.first.example")
        }
    }

    @Test func changingServerDoesNotReuseCredentialsOrThePreviousShard() throws {
        try withProfile("server-change-test") {
            defer { KeychainHelper.deleteAll(forProfile: "server-change-test") }
            try KeychainHelper.saveEndpoint("https://first.example")
            try KeychainHelper.saveHostKey("test-session")
            try KeychainHelper.saveUsername("test-account")
            try KeychainHelper.saveCurrentEndpoint("https://shard.first.example")
            try KeychainHelper.saveEndpoint("https://second.example")
            #expect(KeychainHelper.loadHostKey() == nil)
            #expect(KeychainHelper.loadUsername() == nil)
            #expect(KeychainHelper.loadCurrentEndpoint() == nil)
            #expect(KeychainHelper.loadEndpoint() == "https://second.example")
        }
    }

    @Test func deleteOnlyRemovesTheActiveProfilesItem() throws {
        try withProfile("scoping-test-a") {
            try KeychainHelper.saveEndpoint("https://a.example")
        }
        try withProfile("scoping-test-b") {
            try KeychainHelper.saveEndpoint("https://b.example")
            KeychainHelper.deleteEndpoint()
            #expect(KeychainHelper.loadEndpoint() == nil)
        }
        withProfile("scoping-test-a") {
            #expect(KeychainHelper.loadEndpoint() == "https://a.example")
            KeychainHelper.deleteEndpoint()
        }
    }
}
