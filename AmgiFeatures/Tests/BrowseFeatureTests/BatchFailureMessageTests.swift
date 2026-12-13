import Testing
@testable import BrowseFeature

@Suite("Batch failure messages")
@MainActor
struct BatchFailureMessageTests {
    @Test(arguments: [
        (BatchVerb.delete, 1, "Couldn't delete that item: boom"),
        (.delete, 3, "Couldn't delete those 3 items: boom"),
        (.suspend, 2, "Couldn't suspend those 2 items: boom"),
        (.flag, 1, "Couldn't flag that item: boom"),
    ])
    func allFailed(verb: BatchVerb, failures: Int, expected: String) {
        #expect(BrowseModel.batchFailureMessage(verb, failures: failures, reason: "boom") == expected)
    }

    @Test(arguments: [
        (BatchVerb.delete, "2 of 5 items couldn't be deleted: boom"),
        (.suspend, "2 of 5 items couldn't be suspended: boom"),
        (.flag, "2 of 5 items couldn't be flagged: boom"),
    ])
    func someFailed(verb: BatchVerb, expected: String) {
        #expect(BrowseModel.partialBatchFailureMessage(verb, failures: 2, total: 5, reason: "boom") == expected)
    }
}
