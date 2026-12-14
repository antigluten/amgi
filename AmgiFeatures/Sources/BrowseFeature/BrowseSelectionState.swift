//
//  BrowseSelectionState.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 02.05.2026.
//

import AnkiKit
#if os(iOS)
import SwiftUI
#endif

struct BrowseSelectionState: Equatable, Sendable {
    var isSelectMode: Bool = false
    var selectedNoteIDs: Set<NoteID> = []

    var isEmpty: Bool { selectedNoteIDs.isEmpty }
    var count: Int { selectedNoteIDs.count }

    mutating func enterSelectMode(preselect: NoteID? = nil) {
        isSelectMode = true
        selectedNoteIDs = preselect.map { [$0] } ?? []
    }

    #if os(iOS)
    var listEditMode: EditMode {
        get { isSelectMode ? .active : .inactive }
        set {
            if newValue == .active {
                isSelectMode = true
            } else if newValue == .inactive {
                exitSelectMode()
            }
        }
    }

    var listSelection: Set<NoteID> {
        get { selectedNoteIDs }
        set {
            guard isSelectMode else { return }
            selectedNoteIDs = newValue
        }
    }
    #endif

    mutating func exitSelectMode() {
        isSelectMode = false
        selectedNoteIDs = []
    }

    mutating func toggle(_ id: NoteID) {
        if selectedNoteIDs.contains(id) {
            selectedNoteIDs.remove(id)
        } else {
            selectedNoteIDs.insert(id)
        }
    }

    func contains(_ id: NoteID) -> Bool {
        selectedNoteIDs.contains(id)
    }
}
