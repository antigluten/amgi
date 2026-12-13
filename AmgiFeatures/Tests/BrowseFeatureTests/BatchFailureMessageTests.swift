import Foundation
import Testing
@testable import BrowseFeature

@Suite("Batch failure messages")
@MainActor
struct BatchFailureMessageTests {
    @Test func usesModuleTranslation() throws {
        let language = try #require(Bundle.module.preferredLocalizations.first)
        let messages = [
            "en": "Couldn't delete those 3 items: boom",
            "ja": "3 件の項目を削除できませんでした: boom",
            "ko": "항목 3개를 삭제할 수 없습니다: boom",
            "zh-Hans": "无法删除 3 个项目：boom",
            "zh-Hant": "無法刪除 3 個項目：boom",
        ]
        #expect(BrowseModel.batchFailureMessage(.delete, failures: 3, reason: "boom") == messages[language])
    }

    @Test(.enabled(if: Bundle.module.preferredLocalizations.first == "en"), arguments: [
        (BatchVerb.delete, 1, "Couldn't delete that item: boom"),
        (.delete, 3, "Couldn't delete those 3 items: boom"),
        (.suspend, 2, "Couldn't suspend those 2 items: boom"),
        (.flag, 1, "Couldn't flag that item: boom"),
    ])
    func allFailed(verb: BatchVerb, failures: Int, expected: String) {
        #expect(BrowseModel.batchFailureMessage(verb, failures: failures, reason: "boom") == expected)
    }

    @Test(.enabled(if: Bundle.module.preferredLocalizations.first == "en"), arguments: [
        (BatchVerb.delete, "2 of 5 items couldn't be deleted: boom"),
        (.suspend, "2 of 5 items couldn't be suspended: boom"),
        (.flag, "2 of 5 items couldn't be flagged: boom"),
    ])
    func someFailed(verb: BatchVerb, expected: String) {
        #expect(BrowseModel.partialBatchFailureMessage(verb, failures: 2, total: 5, reason: "boom") == expected)
    }
}
