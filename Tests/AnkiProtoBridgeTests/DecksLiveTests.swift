//
//  DecksLiveTests.swift
//  AnkiProtoBridgeTests
//
//  Created by Vladimir Gusev on 13.09.2026.
//

import Foundation
import Testing
import AnkiKit
@testable import AnkiProtoBridge
@testable import AnkiBackend

@Suite struct DecksLiveTests {
    @Test func deckLifecycle_create_rename_remove() throws {
        try withScratchCollection("decks") { backend, _ in
            let initial = try backend.invoke(.deckNames)
            #expect(initial.contains { $0.id == DeckID(1) })

            let template = try backend.invoke(.newDeck)
            let created = try backend.invoke(.addDeck(template: template, name: "Probe"))
            #expect(created.id != DeckID(1))
            #expect(created.changes.deck, "addDeck must report the deck facet dirty")

            let afterAdd = try backend.invoke(.deckNames)
            #expect(afterAdd.count == initial.count + 1)
            #expect(afterAdd.contains { $0.id == created.id && $0.name == "Probe" })

            let renamed = try backend.invoke(.renameDeck(deckId: created.id, newName: "Probed"))
            #expect(renamed.deck)
            #expect(try backend.invoke(.deckNames).contains { $0.id == created.id && $0.name == "Probed" })

            let removed = try backend.invoke(.removeDecks(deckIds: [created.id]))
            #expect(removed.deck)
            #expect(try backend.invoke(.deckNames).count == initial.count)
        }
    }

    @Test func currentDeck_roundTrips() throws {
        try withScratchCollection("decks-current") { backend, _ in
            let template = try backend.invoke(.newDeck)
            let created = try backend.invoke(.addDeck(template: template, name: "Current"))

            try backend.invoke(.setCurrentDeck(deckId: created.id))
            #expect(try backend.invoke(.getCurrentDeck).id == created.id)

            try backend.invoke(.setCurrentDeck(deckId: DeckID(1)))
            #expect(try backend.invoke(.getCurrentDeck).id == DeckID(1))
        }
    }

    @Test func deckTree_andCounts_seeTheAddedCard() throws {
        try withScratchCollection("decks-tree") { backend, _ in
            let skeleton = try backend.invoke(.deckTree(at: Date(timeIntervalSince1970: 0)))
            #expect(skeleton.find(DeckID(1)) != nil, "Default deck must be in the tree")

            let names = try backend.invoke(.notetypeNames)
            let basic = try #require(names.first { $0.name == "Basic" })
            var note = try backend.invoke(.newNote(notetypeId: basic.id))
            note.fields[0] = "front"
            note.fields[1] = "back"
            try backend.invoke(.addNote(template: note, deckId: DeckID(1)))

            let tree = try backend.invoke(.deckTree(at: Date()))
            let root = try #require(tree.find(DeckID(1)))
            #expect(root.counts.newCount == 1)

            let counts = try #require(try backend.invoke(.deckCounts(for: DeckID(1))))
            #expect(counts.newCount == 1)
            #expect(counts.total == 1)
        }
    }

    @Test func filteredDeck_create_edit_and_reject_empty_search() throws {
        try withScratchCollection("decks-filtered") { backend, _ in
            let names = try backend.invoke(.notetypeNames)
            let basic = try #require(names.first { $0.name == "Basic" })
            var note = try backend.invoke(.newNote(notetypeId: basic.id))
            note.fields[0] = "front"
            note.fields[1] = "back"
            try backend.invoke(.addNote(template: note, deckId: DeckID(1)))

            // Defaults for a new deck: id 0, a name, one search term.
            var settings = try backend.invoke(.filteredDeckForUpdate(deckId: DeckID(0)))
            #expect(settings.isNew)
            #expect(!settings.name.isEmpty)
            #expect(!settings.searches.isEmpty)

            settings.name = "Cram"
            settings.searches = [FilteredDeckSearch(search: "deck:Default", limit: 50, order: .random)]
            let created = try backend.invoke(.addOrUpdateFilteredDeck(settings))
            #expect(created.id != DeckID(0))
            #expect(created.changes.deck, "saving a filtered deck must report the deck facet dirty")

            let tree = try backend.invoke(.deckTree(at: Date()))
            let node = try #require(tree.find(created.id))
            #expect(node.isFiltered)
            #expect(node.counts.newCount == 1, "the card must have moved into the filtered deck")

            // Reading it back returns what was saved.
            var stored = try backend.invoke(.filteredDeckForUpdate(deckId: created.id))
            #expect(stored.name == "Cram")
            #expect(stored.searches.first?.search == "deck:Default")
            #expect(stored.searches.first?.limit == 50)
            #expect(stored.searches.first?.order == .random)

            // Editing in place keeps the id.
            stored.reschedule = false
            stored.searches[0].limit = 10
            let updated = try backend.invoke(.addOrUpdateFilteredDeck(stored))
            #expect(updated.id == created.id)
            let reread = try backend.invoke(.filteredDeckForUpdate(deckId: created.id))
            #expect(reread.reschedule == false)
            #expect(reread.searches.first?.limit == 10)

            // A search that matches nothing is refused rather than saved empty.
            var empty = try backend.invoke(.filteredDeckForUpdate(deckId: DeckID(0)))
            empty.name = "Nothing"
            empty.searches = [FilteredDeckSearch(search: "tag:does_not_exist")]
            #expect(throws: (any Error).self) {
                try backend.invoke(.addOrUpdateFilteredDeck(empty))
            }
        }
    }
}
