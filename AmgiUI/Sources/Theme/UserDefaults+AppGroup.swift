//
//  UserDefaults+AppGroup.swift
//  Theme
//
//  Created by Vladimir Gusev on 28.04.2026.
//

public import Foundation

public extension UserDefaults {
    /// App Group store shared across the iOS app, widget extension, and watch app.
    /// Falls back to `.standard` if the App Group entitlement is missing
    /// (e.g. running unit tests outside the app sandbox), so callers can always
    /// read/write something. Tests should pass in their own `UserDefaults` instance.
    ///
    /// Marked `nonisolated(unsafe)` because `UserDefaults` is documented thread-safe
    /// but not `Sendable`-conforming on this SDK. Required so the widget extension
    /// and watch app (non-main contexts) can read the same store.
    nonisolated(unsafe) static let amgiAppGroup: UserDefaults = {
        // Must match AppCore.AppGroup.identifier (including its resolution
        // of a sideloader's renamed group from `ALTAppGroups`) and both
        // .entitlements files. Theme is dependency-free on purpose, so it
        // cannot import the canonical constant.
        let canonical = "group.com.amgiapp"
        let renamed = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        let groupId = renamed.first { $0.hasPrefix(canonical) } ?? canonical
        return UserDefaults(suiteName: groupId) ?? .standard
    }()
}
