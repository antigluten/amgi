//
//  KeychainHelper.swift
//  AnkiSync
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import Foundation
import AnkiKit
import Security

/// Sync identity (endpoint, host key, username, shard) is **per-profile**:
/// every item is stored under `<base>__<profileID>`, where the profile id is
/// the same `amgi.selectedUser` anchor that scopes sync prefs. Processes
/// without a profile registry (the watch app) resolve to "default".
public enum KeychainHelper: Sendable {
    private static let service = "com.ankiapp.sync"
    private static let hostKeyAccount = "sync-host-key"
    private static let usernameAccount = "sync-username"
    private static let endpointAccount = "sync-endpoint"
    private static let currentEndpointAccount = "sync-current-endpoint"
    private static let defaultProfileID = ProfileScope.defaultID

    private static func currentProfileID() -> String {
        ProfileScope.current()
    }

    /// Deletes every sync item belonging to `profileID`.
    ///
    /// Takes the id explicitly rather than reading the current anchor,
    /// because the caller that needs this — removing a profile — is by
    /// definition not operating on the selected profile.
    public static func deleteAll(forProfile profileID: String) {
        try? removeAll(forProfile: profileID)
    }

    public static func removeAll(forProfile profileID: String) throws {
        try removeAll(forProfile: profileID, removing: removeRaw(account:))
    }

    static func removeAll(forProfile profileID: String, removing: (String) throws -> Void) throws {
        var firstFailure: (any Error)?
        for base in [hostKeyAccount, usernameAccount, endpointAccount, currentEndpointAccount] {
            for key in removalKeys(base, profile: profileID) {
                do { try removing(key) }
                catch { firstFailure = firstFailure ?? error }
            }
        }
        if let firstFailure { throw firstFailure }
    }

    private static func scoped(_ base: String) -> String {
        "\(base)__\(currentProfileID())"
    }

    // MARK: - Host Key

    public static func saveHostKey(_ key: String) throws {
        try save(account: hostKeyAccount, value: key)
    }

    public static func loadHostKey() -> String? {
        load(account: hostKeyAccount)
    }

    public static func deleteHostKey() {
        delete(account: hostKeyAccount)
    }

    // MARK: - Username

    public static func saveUsername(_ username: String) throws {
        try save(account: usernameAccount, value: username)
    }

    public static func loadUsername() -> String? {
        load(account: usernameAccount)
    }

    public static func deleteUsername() {
        delete(account: usernameAccount)
    }

    // MARK: - Endpoint

    public static func saveEndpoint(_ url: String) throws {
        let endpoint = try SyncEndpoint.normalized(url)
        if endpoint == loadEndpoint() {
            if let shard = loadCurrentEndpoint(), (try? SyncEndpoint.normalized(shard)) == nil {
                try remove(account: currentEndpointAccount)
            }
            return
        }

        let profile = currentProfileID()
        var removed: [(String, String)] = []
        do {
            for account in [hostKeyAccount, usernameAccount, currentEndpointAccount] {
                for key in removalKeys(account, profile: profile) {
                    if let value = loadRaw(account: key) {
                        removed.append((key, value))
                    }
                    try removeRaw(account: key)
                }
            }
            try saveRaw(account: "\(endpointAccount)__\(profile)", value: endpoint)
        } catch {
            for (key, value) in removed.reversed() {
                try? saveRaw(account: key, value: value)
            }
            throw error
        }
    }

    public static func loadEndpoint() -> String? {
        try? configuredEndpoint()
    }

    public static var migrationNotice: String? {
        do {
            _ = try configuredEndpoint()
        } catch SyncEndpoint.ValidationError.unsupportedServer {
            return SyncEndpoint.ValidationError.unsupportedServer.errorDescription
        } catch {}
        return nil
    }

    private static func configuredEndpoint() throws -> String {
        guard let saved = load(account: endpointAccount) else { throw SyncEndpoint.ValidationError.empty }
        return try SyncEndpoint.normalized(saved)
    }

    public static func syncEndpoint() throws -> String {
        let configured = try configuredEndpoint()
        guard let redirected = loadCurrentEndpoint() else { return configured }
        return try SyncEndpoint.normalized(redirected)
    }

    public static func deleteEndpoint() {
        delete(account: endpointAccount)
    }

    // MARK: - Current Endpoint

    public static func saveCurrentEndpoint(_ url: String) throws {
        try save(account: currentEndpointAccount, value: SyncEndpoint.normalized(url))
    }

    public static func loadCurrentEndpoint() -> String? {
        load(account: currentEndpointAccount)
    }

    public static func deleteCurrentEndpoint() {
        delete(account: currentEndpointAccount)
    }

    // MARK: - Internal

    private static func save(account: String, value: String) throws {
        try saveRaw(account: scoped(account), value: value)
    }

    private static func load(account: String) -> String? {
        if let value = loadRaw(account: scoped(account)) { return value }
        // Legacy migration: pre-profile items were stored unscoped and belong
        // to the original "default" profile. Move on first read from default;
        // other profiles must not inherit them — that was the shared-login bug.
        guard currentProfileID() == defaultProfileID,
              let legacy = loadRaw(account: account) else { return nil }
        // Only retire the legacy item once the scoped copy is confirmed
        // written — deleting it unconditionally destroyed a working login
        // whenever the save failed.
        do {
            try saveRaw(account: scoped(account), value: legacy)
            deleteRaw(account: account)
        } catch {
            // Keep the legacy item; migration retries on the next read.
        }
        return legacy
    }

    private static func delete(account: String) {
        try? remove(account: account)
    }

    private static func removalKeys(_ account: String, profile: String) -> [String] {
        let key = "\(account)__\(profile)"
        return profile == defaultProfileID ? [account, key] : [key]
    }

    private static func remove(account: String) throws {
        for key in removalKeys(account, profile: currentProfileID()) {
            try removeRaw(account: key)
        }
    }

    private static func removeRaw(account: String) throws {
        let status = deleteRaw(account: account)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }

    private static func saveRaw(account: String, value: String) throws {
        let data = Data(value.utf8)
        let identity: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        // Update in place when the item exists. The previous
        // delete-then-add lost the old value outright if SecItemAdd then
        // failed, and every caller discards the error — so a failed write
        // silently wiped the endpoint or host key and sync fell through to
        // an empty endpoint string.
        let updateStatus = SecItemUpdate(
            identity as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw KeychainError.saveFailed(updateStatus)
        }

        var insert = identity
        insert[kSecValueData as String] = data
        // ThisDeviceOnly: the sync host key is re-obtainable by logging in
        // again, so there is no reason to let it ride an encrypted backup
        // onto a different device.
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(insert as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.saveFailed(status)
        }
    }

    private static func loadRaw(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    private static func deleteRaw(account: String) -> OSStatus {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        return SecItemDelete(query as CFDictionary)
    }
}

public enum KeychainError: Error, Sendable {
    case saveFailed(OSStatus)
    case deleteFailed(OSStatus)
}
