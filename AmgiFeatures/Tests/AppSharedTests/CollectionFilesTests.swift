import Foundation
import Testing
@testable import AppShared

@Suite struct CollectionFilesTests {
    @Test func resetOnlyRemovesCollectionArtifactsAndAllowsRetry() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let profile = root.appendingPathComponent("alpha")
        try fm.createDirectory(at: profile.appendingPathComponent("media"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        for name in ["collection.anki2", "collection.anki2-wal", "media.db", "media.db-shm", "media/test", "backup.apkg"] {
            try Data([1]).write(to: profile.appendingPathComponent(name))
        }
        try Data([2]).write(to: root.appendingPathComponent("sibling"))
        try CollectionFiles.remove(in: root, profileID: "alpha")
        try CollectionFiles.remove(in: root, profileID: "alpha")
        try CollectionFiles.remove(in: root, profileID: "absent")
        #expect(try fm.contentsOfDirectory(atPath: profile.path) == ["backup.apkg"])
        #expect(try Data(contentsOf: root.appendingPathComponent("sibling")) == Data([2]))
    }

    @Test func invalidProfilesAndLinksCannotDeleteAnotherCollection() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let profile = root.appendingPathComponent("beta")
        try fm.createDirectory(at: profile, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let db = profile.appendingPathComponent("collection.anki2")
        try Data([7]).write(to: db)
        try fm.createSymbolicLink(at: root.appendingPathComponent("alias"), withDestinationURL: profile)
        for id in ["", ".", "..", "alpha/../beta", "alias"] {
            #expect(throws: (any Error).self) { try CollectionFiles.remove(in: root, profileID: id) }
        }
        #expect(try Data(contentsOf: db) == Data([7]))
    }
}
