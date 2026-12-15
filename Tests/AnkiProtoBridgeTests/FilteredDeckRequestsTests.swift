//
//  FilteredDeckRequestsTests.swift
//  AnkiProtoBridgeTests
//

import Testing
import Foundation
import AnkiKit
@testable import AnkiProtoBridge
@testable import AnkiBackend
import AnkiProto
private import SwiftProtobuf

@Suite struct FilteredDeckRequestsTests {
    @Test func filteredDeckForUpdate_encodes_deck_id() throws {
        let envelope: Request<FilteredDeckSettings> = .filteredDeckForUpdate(deckId: DeckID(42))
        let proto = try Anki_Decks_DeckId(serializedBytes: envelope.body)
        #expect(proto.did == 42)
        #expect(envelope.serviceId == ServiceID.decks)
        #expect(envelope.methodId == DecksMethod.getOrCreateFilteredDeck)
    }

    @Test func settings_round_trip_keeps_unexposed_fields() throws {
        var source = Anki_Decks_FilteredDeckForUpdate()
        source.id = 0
        source.name = "Filtered Deck 1"
        var config = Anki_Decks_Deck.Filtered()
        config.reschedule = true
        config.delays = [1.5, 2.5]          // not exposed in the UI
        config.previewDelay = 10            // not exposed in the UI
        var term = Anki_Decks_Deck.Filtered.SearchTerm()
        term.search = "deck:current"
        term.limit = 100
        term.order = .due
        config.searchTerms = [term]
        source.config = config
        let raw = try source.serializedData()

        let decoded = try Request<FilteredDeckSettings>.filteredDeckForUpdate(deckId: DeckID(0)).decode(raw)
        #expect(decoded.isNew)
        #expect(decoded.searches == [FilteredDeckSearch(search: "deck:current", limit: 100, order: .due)])

        var edited = decoded
        edited.name = "PYQ Endocrinology"
        edited.reschedule = false
        edited.searches = [
            FilteredDeckSearch(search: "tag:PYQ::* tag:Marrow_ED8::Medicine::Endocrinology::*", limit: 200, order: .random),
            FilteredDeckSearch(search: "   ", limit: 5, order: .added),   // blank: dropped
        ]
        let envelope: Request<DeckCreation> = .addOrUpdateFilteredDeck(edited)
        #expect(envelope.methodId == DecksMethod.addOrUpdateFilteredDeck)
        let sent = try Anki_Decks_FilteredDeckForUpdate(serializedBytes: envelope.body)
        #expect(sent.name == "PYQ Endocrinology")
        #expect(sent.allowEmpty == false)
        #expect(sent.config.reschedule == false)
        #expect(sent.config.searchTerms.count == 1)
        #expect(sent.config.searchTerms[0].limit == 200)
        #expect(sent.config.searchTerms[0].order == .random)
        #expect(sent.config.delays == [1.5, 2.5])
        #expect(sent.config.previewDelay == 10)
    }

    @Test func order_raw_values_match_backend_enum() {
        for order in FilteredDeckOrder.allCases {
            let proto = Anki_Decks_Deck.Filtered.SearchTerm.Order(rawValue: order.rawValue)
            #expect(proto != nil)
            #expect(proto?.rawValue == order.rawValue)
        }
    }
}
