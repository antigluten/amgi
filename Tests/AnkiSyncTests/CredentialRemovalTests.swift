import Testing
@testable import AnkiSync

@Suite struct CredentialRemovalTests {
    @Test func defaultRemovesLegacyAndScopedKeysOnly() throws {
        let bases = ["sync-host-key", "sync-username", "sync-endpoint", "sync-current-endpoint"]
        var keys = Set(bases + bases.map { $0 + "__default" } + ["sync-host-key__other"])
        try KeychainHelper.removeAll(forProfile: "default") { keys.remove($0) }
        #expect(keys == ["sync-host-key__other"])
    }

    @Test func otherProfileKeepsLegacyKeysAndSurfacesFailures() {
        enum Failure: Error { case denied }
        var attempts: [String] = []
        #expect(throws: Failure.denied) {
            try KeychainHelper.removeAll(forProfile: "other") { key in
                attempts.append(key)
                if key == "sync-host-key__other" { throw Failure.denied }
            }
        }
        #expect(Set(attempts) == ["sync-host-key__other", "sync-username__other", "sync-endpoint__other", "sync-current-endpoint__other"])
    }
}
