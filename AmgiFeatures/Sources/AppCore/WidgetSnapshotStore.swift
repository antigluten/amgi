//
//  WidgetSnapshotStore.swift
//  AppCore
//
//  Created by Vladimir Gusev on 07.04.2026.
//

package import Foundation

public struct WidgetSnapshotStore: Sendable {
    public static let groupId = AppGroup.identifier

    package static var shared: Self? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId)
            .map { Self(directory: $0) }
    }

    private let directory: URL

    package init(directory: URL) {
        self.directory = directory
    }

    private struct Owner: Codable {
        let profileID: String
        let id: UUID
    }

    private struct File: Codable {
        let owner: UUID
        let snapshot: WidgetSnapshot
    }

    private var marker: URL { directory.appendingPathComponent("widget-owner.json") }

    private var activeOwner: Owner? {
        guard let data = try? Data(contentsOf: marker) else { return nil }
        return try? JSONDecoder().decode(Owner.self, from: data)
    }

    package func activate(profileID: String) throws -> UUID {
        if let owner = activeOwner, owner.profileID == profileID { return owner.id }
        try invalidate()
        let owner = Owner(profileID: profileID, id: UUID())
        try JSONEncoder().encode(owner).write(to: marker, options: .atomic)
        return owner.id
    }

    package func invalidate() throws {
        do { try removeFile(marker) }
        catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {}
        removeSnapshots(notIn: [])
    }

    private func removeFile(_ url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try FileManager.default.removeItem(at: url)
    }

    package func write(_ snapshot: WidgetSnapshot, owner: UUID) throws {
        guard activeOwner?.id == owner else { throw CancellationError() }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(File(owner: owner, snapshot: snapshot))
        try data.write(to: fileURL(deckId: snapshot.deckId), options: .atomic)
    }

    public static func read(deckId: Int64) -> WidgetSnapshot? {
        shared?.read(deckId: deckId)
    }

    package func read(deckId: Int64) -> WidgetSnapshot? {
        guard let file = read(from: fileURL(deckId: deckId)),
              file.snapshot.deckId == deckId, file.owner == activeOwner?.id else { return nil }
        return file.snapshot
    }

    private func read(from url: URL) -> File? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(File.self, from: data)
    }

    package func removeSnapshots(notIn keep: Set<Int64>, owner: UUID) {
        guard activeOwner?.id == owner else { return }
        removeSnapshots(notIn: keep)
    }

    private func removeSnapshots(notIn keep: Set<Int64>) {
        for (id, url) in files where !keep.contains(id) {
            try? removeFile(url)
        }
    }

    public static func allSnapshots() -> [WidgetSnapshot] {
        shared?.allSnapshots() ?? []
    }

    package func allSnapshots() -> [WidgetSnapshot] {
        guard let owner = activeOwner?.id else { return [] }
        let snapshots = files.compactMap { id, url -> WidgetSnapshot? in
            guard let file = read(from: url), file.owner == owner, file.snapshot.deckId == id else { return nil }
            return file.snapshot
        }
        guard activeOwner?.id == owner else { return [] }
        return snapshots.sorted { $0.deckName < $1.deckName }
    }

    private var files: [(Int64, URL)] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let prefix = "widget-snapshot-"
        return urls.compactMap { url in
            let stem = url.deletingPathExtension().lastPathComponent
            guard url.pathExtension == "json", stem.hasPrefix(prefix),
                  let id = Int64(stem.dropFirst(prefix.count)) else { return nil }
            return (id, url)
        }
    }

    private func fileURL(deckId: Int64) -> URL {
        directory.appendingPathComponent("widget-snapshot-\(deckId).json")
    }
}
