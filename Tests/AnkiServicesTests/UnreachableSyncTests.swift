// A sync to a server that is out of reach leads with
// SyncError.unreachableHint and keeps the engine's own text as details.
// Real engine, scratch collection, a closed local port (nothing leaves the machine).
import AnkiKit
import AnkiServices
import Dependencies
import Foundation
import Testing

@Suite(.timeLimit(.minutes(1)))
struct UnreachableSyncTests {
    @Test("sync to a closed port throws the unreachable hint with the engine details")
    func closedPortIsUnreachable() async throws {
        try await withScratchCollection("unreachable-sync") { backend, _ in
            try await withDependencies {
                $0.ankiBackend = backend
            } operation: {
                do {
                    _ = try await SyncService.liveValue.sync("http://127.0.0.1:9/", "fixture-key")
                    Issue.record("a sync to a closed port must fail")
                } catch let error as SyncError {
                    #expect(error.message.hasPrefix(SyncError.unreachableHint + "\n\nDetails: "), "got: \(error.message)")
                    #expect(error.message.count > SyncError.unreachableHint.count + 12, "engine details kept")
                }
            }
        }
    }
}
