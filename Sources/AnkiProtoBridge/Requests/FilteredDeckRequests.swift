//
//  FilteredDeckRequests.swift
//  AnkiProtoBridge
//
//  Create / edit filtered decks — the engine side of Anki desktop's
//  "Tools → Create Filtered Deck" and a filtered deck's Options screen.
//

public import Foundation
public import AnkiBackend
public import AnkiKit
package import AnkiProto
import SwiftProtobuf

extension Request where Response == FilteredDeckSettings {
    /// Returns the settings of an existing filtered deck, or — with
    /// `deckId` 0 — defaults for a new one (name "Filtered Deck N",
    /// search prefilled from the current deck). Never writes anything.
    public static func filteredDeckForUpdate(deckId: DeckID) -> Self {
        Self(
            serviceId: ServiceID.decks,
            methodId: DecksMethod.getOrCreateFilteredDeck,
            encode: {
                var proto = Anki_Decks_DeckId()
                proto.did = deckId.rawValue
                return try proto.serializedData()
            },
            decode: { bytes in
                let proto = try Anki_Decks_FilteredDeckForUpdate(serializedBytes: bytes)
                return FilteredDeckSettings(proto, raw: bytes)
            }
        )
    }
}

extension Request where Response == DeckCreation {
    /// Saves a filtered deck (creating it when `settings.id` is 0) and
    /// rebuilds it, pulling matching cards out of their home decks.
    /// Fails with the backend's message when the search matches nothing
    /// and `allowEmpty` is false.
    public static func addOrUpdateFilteredDeck(_ settings: FilteredDeckSettings, allowEmpty: Bool = false) -> Self {
        Self(
            serviceId: ServiceID.decks,
            methodId: DecksMethod.addOrUpdateFilteredDeck,
            encode: {
                var proto = Anki_Decks_FilteredDeckForUpdate()
                if !settings.raw.isEmpty {
                    proto = try Anki_Decks_FilteredDeckForUpdate(serializedBytes: settings.raw)
                }
                proto.id = settings.id.rawValue
                proto.name = settings.name
                proto.allowEmpty = allowEmpty
                var config = proto.config
                config.reschedule = settings.reschedule
                config.previewAgainSecs = UInt32(clamping: max(0, settings.previewAgainSecs))
                config.previewHardSecs = UInt32(clamping: max(0, settings.previewHardSecs))
                config.previewGoodSecs = UInt32(clamping: max(0, settings.previewGoodSecs))
                config.searchTerms = settings.searches
                    .filter { !$0.search.trimmingCharacters(in: .whitespaces).isEmpty }
                    .map { term in
                        var t = Anki_Decks_Deck.Filtered.SearchTerm()
                        t.search = term.search
                        t.limit = UInt32(clamping: max(1, term.limit))
                        t.order = Anki_Decks_Deck.Filtered.SearchTerm.Order(rawValue: term.order.rawValue) ?? .random
                        return t
                    }
                proto.config = config
                return try proto.serializedData()
            },
            decode: { bytes in
                let resp = try Anki_Collection_OpChangesWithId(serializedBytes: bytes)
                return DeckCreation(id: DeckID(resp.id), changes: CollectionChanges(resp.changes))
            }
        )
    }
}

extension FilteredDeckSettings {
    package init(_ proto: Anki_Decks_FilteredDeckForUpdate, raw: Data) {
        let config = proto.config
        self.init(
            id: DeckID(proto.id),
            name: proto.name,
            searches: config.searchTerms.map {
                FilteredDeckSearch(
                    search: $0.search,
                    limit: Int($0.limit),
                    order: FilteredDeckOrder(rawValue: $0.order.rawValue) ?? .random
                )
            },
            reschedule: config.reschedule,
            previewAgainSecs: Int(config.previewAgainSecs),
            previewHardSecs: Int(config.previewHardSecs),
            previewGoodSecs: Int(config.previewGoodSecs),
            raw: raw
        )
    }
}
