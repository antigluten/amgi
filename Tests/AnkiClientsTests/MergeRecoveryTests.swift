@testable import AnkiClients
import AnkiKit
import Foundation
import Testing

@Suite("Merge recovery")
struct MergeRecoveryTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    enum Stage: Int, CaseIterable, Sendable {
        case export, download, mergeImport, upload
    }

    @Test(arguments: Stage.allCases, [false, true])
    func interruptedMergesInOneSecond(stage: Stage, cancel: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var backups: [URL] = []
        for payload in [Data([1]), Data([2])] {
            let task = Task { () async throws -> SyncError? in
                var calls: [Stage] = []
                func run(_ current: Stage) throws {
                    calls.append(current)
                    guard stage == current else { return }
                    if cancel {
                        withUnsafeCurrentTask { $0?.cancel() }
                    } else {
                        throw SyncError(message: "Interrupted")
                    }
                }
                defer { #expect(calls == Array(Stage.allCases.prefix(stage.rawValue + 1))) }
                do {
                    try await SyncClient.runMerge(
                        in: folder, now: now,
                        exportBackup: { path in
                            try payload.write(to: URL(fileURLWithPath: path))
                            try run(.export)
                        },
                        fullSync: { direction, _ in try run(direction == .download ? .download : .upload) },
                        importBackup: { _ in try run(.mergeImport) }
                    )
                    return nil
                } catch let error as SyncError {
                    return error
                }
            }
            let result = try await task.value
            let error = try #require(result)
            if stage == .export && !cancel {
                #expect(error.recoveryBackupPath == nil)
                #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
                continue
            }
            let path = try #require(error.recoveryBackupPath)
            let backup = URL(fileURLWithPath: path)
            try #require(backup.deletingLastPathComponent().path == folder.path)
            #expect(!backups.contains(backup))
            backups.append(backup)
            #expect(try Data(contentsOf: backup) == payload)
            #expect(try Data(contentsOf: backups[0]) == Data([1]))
        }
    }

    @Test
    func successRemovesOnlyItsOwnBackupAndExpiredMergeFiles() async throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let old = ["merge-backup-123.apkg", "merge-backup-456-ABCD1234-1234-1234-1234-ABCDEF123456.apkg"]
        let unrelated = ["notes.apkg", "merge-backup-personal.apkg", "merge-backup-123-copy.apkg", "merge-backup-789.txt"]
        let directory = folder.appendingPathComponent("merge-backup-999.apkg")
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        for name in old + unrelated {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        for name in old + unrelated + [directory.lastPathComponent] {
            try files.setAttributes(
                [.modificationDate: now.addingTimeInterval(-8 * 86_400)],
                ofItemAtPath: folder.appendingPathComponent(name).path
            )
        }
        let recent = "merge-backup-1699999999.apkg"
        let recentURL = folder.appendingPathComponent(recent)
        try Data().write(to: recentURL)
        try files.setAttributes([.modificationDate: now.addingTimeInterval(-6 * 86_400)], ofItemAtPath: recentURL.path)
        var calls: [Stage] = []
        let payload = Data([42])
        try await SyncClient.runMerge(
            in: folder, now: now,
            exportBackup: { path in
                calls.append(.export)
                try payload.write(to: URL(fileURLWithPath: path))
            },
            fullSync: { direction, media in
                calls.append(direction == .download ? .download : .upload)
                #expect(media == (direction == .upload))
            },
            importBackup: { path in
                calls.append(.mergeImport)
                let imported = try Data(contentsOf: URL(fileURLWithPath: path))
                #expect(imported == payload)
            }
        )
        #expect(calls == Stage.allCases)
        let remaining = try files.contentsOfDirectory(atPath: folder.path)
        #expect(remaining.sorted() == (unrelated + [directory.lastPathComponent, recent]).sorted())
    }
}
