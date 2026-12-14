import Testing
@testable import AppShared

@MainActor
@Suite struct CollectionLifecycleTests {
    @Test func transitionBlocksNewWorkAndDrainsExistingWork() async throws {
        let lifecycle = CollectionLifecycle(profileID: { "A" })
        let original = try #require(lifecycle.current)
        try #require(lifecycle.beginAccess(original))
        let (cancelled, signal) = AsyncStream<Void>.makeStream()
        let admitted = lifecycle.beginSync { signal.finish() }
        try #require(admitted)
        #expect(!lifecycle.beginSync {})
        try #require(lifecycle.beginTransition())
        #expect(!lifecycle.beginTransition())
        #expect(lifecycle.current == nil)
        #expect(!lifecycle.beginAccess(original))
        #expect(!lifecycle.beginSync {})
        var drained = false
        let drain = Task {
            await lifecycle.drain()
            drained = true
        }
        for await _ in cancelled {}
        lifecycle.endSync()
        #expect(!drained)
        lifecycle.endAccess()
        await drain.value
        #expect(drained)
        lifecycle.finishTransition()
        #expect(lifecycle.current?.profileID == "A")
        #expect(!lifecycle.beginAccess(original))
        let fresh = try #require(lifecycle.current)
        #expect(lifecycle.beginAccess(fresh))
        lifecycle.endAccess()
    }

    @Test func failedResetKeepsOriginalPresentationAndReaderUsable() throws {
        let lifecycle = CollectionLifecycle(profileID: { "A" })
        let original = try #require(lifecycle.current)
        let presentation = lifecycle.presentationID
        try #require(lifecycle.beginTransition())
        lifecycle.finishTransition(collectionUnchanged: true)
        #expect(lifecycle.presentationID == presentation)
        #expect(lifecycle.beginAccess(original))
        lifecycle.endAccess()
    }

    @Test func unavailableCollectionDoesNotReopenAdmissionOnCleanup() throws {
        let lifecycle = CollectionLifecycle(profileID: { "A" })
        let original = try #require(lifecycle.current)
        try #require(lifecycle.beginTransition())
        lifecycle.markUnavailable()
        lifecycle.finishTransition()
        #expect(lifecycle.current == nil)
        #expect(!lifecycle.beginAccess(original))
        #expect(!lifecycle.beginSync {})
    }
}
