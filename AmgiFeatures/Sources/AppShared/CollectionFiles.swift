package import Foundation

package enum CollectionFiles {
    private static let databases = ["collection.anki2", "media.db"].flatMap { name in
        [name, name + "-wal", name + "-shm", name + "-journal"]
    }

    package static func directory(in root: URL, profileID: String) throws -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard !profileID.isEmpty, profileID.unicodeScalars.allSatisfy(allowed.contains) else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let profile = root.appendingPathComponent(profileID, isDirectory: true)
        try validate(root, type: .typeDirectory)
        try validate(profile, type: .typeDirectory)
        try validate(profile.appendingPathComponent("media"), type: .typeDirectory)
        for name in databases {
            try validate(profile.appendingPathComponent(name), type: .typeRegular)
        }
        return profile
    }

    static func remove(in root: URL, profileID: String) throws {
        let profile = try directory(in: root, profileID: profileID)
        for name in databases + ["media"] {
            do { try FileManager.default.removeItem(at: profile.appendingPathComponent(name)) }
            catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile { continue }
        }
    }

    private static func validate(_ url: URL, type: FileAttributeType) throws {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == type else {
                throw CocoaError(.fileReadInvalidFileName)
            }
        } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {}
    }
}
