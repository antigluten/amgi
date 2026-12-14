import AnkiKit
import Observation

@Observable @MainActor
package final class CollectionLifecycle {
    package nonisolated static let shared = CollectionLifecycle()
    package private(set) var presentationID: UInt64 = 0

    package struct Token: Equatable, Sendable {
        package let profileID: String
        fileprivate let generation: UInt64
    }

    private let profileID: @MainActor () -> String
    private var transitioning = false
    private var unavailable = false
    private var accesses = 0
    private var cancelSync: (@MainActor () async -> Void)?
    private var waiters: [CheckedContinuation<Void, Never>] = []

    package nonisolated init(profileID: @escaping @MainActor @Sendable () -> String = ProfileScope.current) {
        self.profileID = profileID
    }

    package var current: Token? {
        guard !transitioning, !unavailable else { return nil }
        return Token(profileID: profileID(), generation: presentationID)
    }

    package func beginAccess(_ token: Token) -> Bool {
        guard current == token else { return false }
        accesses += 1
        return true
    }

    package func endAccess() {
        precondition(accesses > 0)
        accesses -= 1
        resumeIfDrained()
    }

    package func beginSync(cancel: @escaping @MainActor () async -> Void) -> Bool {
        guard current != nil, cancelSync == nil else { return false }
        cancelSync = cancel
        return true
    }

    package func endSync() {
        cancelSync = nil
        resumeIfDrained()
    }

    package func beginTransition() -> Bool {
        guard !transitioning else { return false }
        transitioning = true
        return true
    }

    package func drain() async {
        await cancelSync?()
        if accesses > 0 || cancelSync != nil {
            await withCheckedContinuation { waiters.append($0) }
        }
    }

    private func resumeIfDrained() {
        guard accesses == 0, cancelSync == nil else { return }
        for waiter in waiters { waiter.resume() }
        waiters.removeAll()
    }

    package func markUnavailable() { unavailable = true }

    package func finishTransition(collectionUnchanged: Bool = false) {
        transitioning = false
        if !unavailable && !collectionUnchanged { presentationID += 1 }
    }
}
