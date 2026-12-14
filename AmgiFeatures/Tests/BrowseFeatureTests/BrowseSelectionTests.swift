//
//  BrowseSelectionTests.swift
//  BrowseFeatureTests
//
//  Created by Vladimir Gusev on 02.05.2026.
//

import AnkiKit
import SwiftUI
import Testing
@testable import BrowseFeature

@Suite("Browse multi-select state")
struct BrowseSelectionTests {

    @Test func initialStateIsInactive() {
        let s = BrowseSelectionState()
        #expect(s.isSelectMode == false)
        #expect(s.isEmpty)
        #expect(s.count == 0)
    }

    @Test func enterSelectModePreselectsRow() {
        var s = BrowseSelectionState()
        s.enterSelectMode(preselect: NoteID(42))
        #expect(s.isSelectMode)
        #expect(s.contains(NoteID(42)))
        #expect(s.count == 1)
    }

    @Test func enterSelectModeWithoutPreselectIsEmpty() {
        var s = BrowseSelectionState()
        s.enterSelectMode()
        #expect(s.isSelectMode)
        #expect(s.isEmpty)
    }

    #if os(iOS)
    @Test func navigationAndSwipeDoNotStartSelection() {
        var s = BrowseSelectionState()
        s.listSelection = [NoteID(1)]
        #expect(!s.isSelectMode)
        #expect(s.isEmpty)

        s.listEditMode = .transient
        s.listSelection = [NoteID(2)]
        #expect(!s.isSelectMode)
        #expect(s.isEmpty)
    }

    @Test func nativeEditingKeepsDragSelectionUntilExit() {
        var s = BrowseSelectionState()
        s.listEditMode = .active
        s.listSelection = [NoteID(1), NoteID(2)]
        s.listEditMode = .active
        #expect(s.isSelectMode)
        #expect(s.selectedNoteIDs == [NoteID(1), NoteID(2)])

        s.listEditMode = .inactive
        #expect(!s.isSelectMode)
        #expect(s.isEmpty)
    }
    #endif

    @Test func toggleAddsThenRemoves() {
        var s = BrowseSelectionState()
        s.enterSelectMode()
        s.toggle(NoteID(7))
        #expect(s.contains(NoteID(7)))
        s.toggle(NoteID(7))
        #expect(!s.contains(NoteID(7)))
    }

    @Test func exitClearsEverything() {
        var s = BrowseSelectionState()
        s.enterSelectMode(preselect: NoteID(1))
        s.toggle(NoteID(2))
        s.toggle(NoteID(3))
        s.exitSelectMode()
        #expect(!s.isSelectMode)
        #expect(s.isEmpty)
    }
}
