import AppCore
import SwiftUI
import Testing

@Suite struct NoteMarkTests {
    @Test func onlyWholeTagsMatchIgnoringCase() {
        #expect(NoteMark.isMarked(tags: " vocab  MaRkEd grammar "))
        #expect(!NoteMark.isMarked(tags: "unmarked marked::child parent::marked"))
        #expect(!NoteMark.isMarked(tags: ""))
    }

    @Test func selectionTakesPriorityOverMarkTint() throws {
        let light = try #require(NoteMark.rowBackground(tags: "marked", isSelected: false, scheme: .light))
        let dark = try #require(NoteMark.rowBackground(tags: "marked", isSelected: false, scheme: .dark))
        #expect(light != dark)
        #expect(NoteMark.rowBackground(tags: "marked", isSelected: true, scheme: .dark) == nil)
        #expect(NoteMark.rowBackground(tags: "vocab", isSelected: false, scheme: .light) == nil)
    }
}
