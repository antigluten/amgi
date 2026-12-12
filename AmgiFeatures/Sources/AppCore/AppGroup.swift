//
//  AppGroup.swift
//  AppCore
//
//  Created by Vladimir Gusev on 20.08.2026.
//

public import Foundation

/// The App Group container shared by the app, the widget extension, and the
/// watch.
///
/// Canonical for everything that can see `AppCore`. Two copies of the
/// identifier live outside that reach and must be kept in sync by hand:
/// `Theme/UserDefaults+AppGroup.swift` (Theme is deliberately
/// dependency-free, so it cannot import this) and the two `.entitlements`
/// files. A mismatch silently splits the container in two, and the symptom —
/// the widget reading an empty store — looks nothing like a typo.
public enum AppGroup: Sendable {
    /// The identifier this repository signs with.
    public static let canonicalIdentifier = "group.com.amgiapp"

    /// The identifier this install is actually entitled to.
    ///
    /// Sideloading tools (AltStore, SideStore) re-sign the app under the
    /// installer's team and rename every App Group, appending the team ID. A
    /// hard-coded identifier then names a container the app has no access to,
    /// and the widget reads an empty store forever (#23). Those tools write the
    /// renamed groups into each bundle's `ALTAppGroups` Info.plist array, so
    /// the app and the widget each resolve the same renamed group at launch.
    public static let identifier: String = resolve(infoDictionary: Bundle.main.infoDictionary)

    /// The first `ALTAppGroups` entry derived from the canonical group, or the
    /// canonical group itself when the bundle was not re-signed.
    public static func resolve(infoDictionary: [String: Any]?) -> String {
        let groups = infoDictionary?["ALTAppGroups"] as? [String] ?? []
        return groups.first { $0.hasPrefix(canonicalIdentifier) } ?? canonicalIdentifier
    }

    /// Shared defaults, falling back to `.standard` when the entitlement is
    /// missing, which is the case in previews and unit tests.
    public static var defaults: UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }
}
