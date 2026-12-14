import Foundation
import Testing
@testable import AppShared

@MainActor
@Suite struct CollectionTransitionTests {
    private enum Failure: Error { case close, remove, credentials, open }

    @MainActor private final class Session {
        var events: [String] = []
        var selected = "old"
        var openID: String? = "old"
        var available = true
        var admitted = true
        var registered = true
        var failClose = false
        var failRemoval = false
        var failCredentials = false
        var failedOpens = Set<String>()
        var removeDuringCancel = false

        var transition: CollectionTransition {
            CollectionTransition(
                available: { self.available },
                begin: { _ in self.events.append("begin"); return self.admitted },
                revokeSnapshots: {},
                drain: { self.events.append("drain") },
                finish: { _ in self.events.append("finish") },
                markUnavailable: { self.available = false; self.events.append("unavailable") },
                selectedID: { self.selected },
                contains: { $0 == "old" || self.registered },
                removeFiles: { id in
                    self.events.append("remove \(id)")
                    if self.failRemoval { throw Failure.remove }
                },
                resetSpotlight: { self.events.append("spotlight \($0)") }
            )
        }

        func cancel() async {
            events.append("cancel")
            if removeDuringCancel { registered = false }
        }

        func close() throws {
            events.append("close")
            if failClose { throw Failure.close }
            openID = nil
        }

        func reset(startup: Bool = false) async throws {
            func clearCredentials(_ id: String) throws {
                events.append("credentials \(id)")
                if failCredentials { throw Failure.credentials }
            }
            if startup {
                try await transition.recoverAtStartup(profileID: "old", clearCredentials: clearCredentials)
            } else {
                try await transition.reset(profileID: "old", cancelSync: cancel, close: close, clearCredentials: clearCredentials)
            }
        }

        func switchProfile() async throws -> Bool {
            try await transition.switchProfile(
                from: "old", to: "new", cancelSync: cancel, close: close,
                open: { id in
                    self.events.append("open \(id)")
                    if self.failedOpens.contains(id) { throw Failure.open }
                    self.openID = id
                },
                commit: { self.selected = "new"; self.events.append("commit") }
            )
        }
    }

    @Test func staleConfirmationCannotResetAnotherProfile() async {
        let s = Session()
        s.selected = "new"
        await #expect(throws: CancellationError.self) { try await s.reset() }
        #expect(s.events.isEmpty)
    }

    @Test func failedSnapshotRevocationLeavesCollectionOpen() async {
        let session = Session()
        var transition = session.transition
        transition.revokeSnapshots = { throw Failure.remove }
        await #expect(throws: Failure.remove) {
            _ = try await transition.switchProfile(
                from: "old", to: "new", cancelSync: session.cancel, close: session.close,
                open: { _ in Issue.record("Unexpected open") }, commit: { Issue.record("Unexpected commit") }
            )
        }
        #expect(session.openID == "old" && session.events.last == "finish")
    }

    @Test func failedCloseAbortsReset() async {
        let s = Session()
        s.failClose = true
        await #expect(throws: Failure.close) { try await s.reset() }
        #expect(s.events == ["begin", "drain", "cancel", "close", "finish"])
        #expect(s.available)
    }

    @Test func failedRemovalBlocksActivityAndAllowsRecoveryWithoutClosingTwice() async throws {
        let s = Session()
        s.failRemoval = true
        await #expect(throws: Failure.remove) { try await s.reset() }
        #expect(!s.available)
        #expect(s.events == ["begin", "drain", "cancel", "close", "unavailable", "remove old", "finish"])
        #expect(try await s.switchProfile() == false)
        s.failRemoval = false
        s.events.removeAll()
        try await s.reset()
        #expect(s.events == ["begin", "drain", "cancel", "unavailable", "remove old", "spotlight old", "credentials old", "finish"])
    }

    @Test func startupRecoveryPropagatesRemovalAndCredentialErrors() async {
        let s = Session()
        s.openID = nil
        s.failRemoval = true
        await #expect(throws: Failure.remove) { try await s.reset(startup: true) }
        #expect(s.events == ["begin", "drain", "unavailable", "remove old", "finish"])
        s.failRemoval = false
        s.failCredentials = true
        await #expect(throws: Failure.credentials) { try await s.reset(startup: true) }
        #expect(Array(s.events.suffix(2)) == ["credentials old", "finish"])
    }

    @Test func rejectedTransitionDoesNotFinishAnotherOwnersGate() async throws {
        let s = Session()
        s.admitted = false
        #expect(try await s.switchProfile() == false)
        await #expect(throws: CancellationError.self) { try await s.reset() }
        #expect(s.events == ["begin", "begin"])
    }

    @Test func failedCloseOrDisappearingTargetNeverChangesIdentity() async throws {
        let s = Session()
        s.failClose = true
        await #expect(throws: Failure.close) { _ = try await s.switchProfile() }
        #expect(s.events == ["begin", "drain", "cancel", "close", "finish"])
        s.events.removeAll()
        s.removeDuringCancel = true
        #expect(try await s.switchProfile() == false)
        #expect(s.events == ["begin", "drain", "cancel", "finish"])
        #expect(s.openID == "old" && s.selected == "old")
    }

    @Test func targetFailureActuallyReopensPreviousCollection() async {
        let s = Session()
        s.failedOpens = ["new"]
        await #expect(throws: Failure.open) { _ = try await s.switchProfile() }
        #expect(s.events == ["begin", "drain", "cancel", "close", "open new", "open old", "finish"])
        #expect(s.openID == "old" && s.selected == "old" && s.available)
    }

    @Test func doubleFailurePreservesSelectionAndMarksUnavailable() async {
        let s = Session()
        s.failedOpens = ["old", "new"]
        await #expect(throws: CollectionTransition.Failure.rollback) { _ = try await s.switchProfile() }
        #expect(s.events == ["begin", "drain", "cancel", "close", "open new", "open old", "unavailable", "finish"])
        #expect(s.openID == nil && s.selected == "old" && !s.available)
    }

    @Test func switchCommitsOnlyAfterSuccessfulOpen() async throws {
        let s = Session()
        #expect(try await s.switchProfile())
        #expect(s.events == ["begin", "drain", "cancel", "close", "open new", "commit", "finish"])
        #expect(s.openID == "new" && s.selected == "new")
    }
}
