//
//  TypedAnswerLiveTests.swift
//  AnkiProtoBridgeTests
//
//  Created by Vladimir Gusev on 26.07.2026.
//

import Foundation
import Testing
import AnkiKit
@testable import AnkiProtoBridge
@testable import AnkiBackend

@Suite struct TypedAnswerLiveTests {
    @Test func basicTypeInAnswer_rendersPlaceholder_and_diffsTypedAnswer() throws {
        try withScratchCollection("typed-answer") { backend, _ in
            let names = try backend.invoke(.notetypeNames)
            let typeIn = try #require(
                names.first { $0.name == "Basic (type in the answer)" },
                "fresh collection should contain the stock type-in notetype"
            )

            var template = try backend.invoke(.newNote(notetypeId: typeIn.id))
            try #require(template.fields.count >= 2)
            template.fields[0] = "What is the capital of France?"
            template.fields[1] = "Paris"
            try backend.invoke(.addNote(template: template, deckId: DeckID(1)))

            let queued: QueuedCardsResult = try backend.invoke(.getQueuedCards(fetchLimit: 1))
            let card = try #require(queued.cards.first?.card)
            let rendered = try backend.invoke(.renderExistingCard(cardId: card.id))

            #expect(rendered.frontHTML.contains("[[type:Back]]"))
            #expect(rendered.backHTML.contains("[[type:Back]]"))

            let correct: String = try backend.invoke(
                .compareAnswer(expected: "Paris", provided: "Paris", combining: true)
            )
            #expect(correct.contains("typeGood"))

            let wrong: String = try backend.invoke(
                .compareAnswer(expected: "Paris", provided: "Pariz", combining: true)
            )
            #expect(wrong.contains("typeBad"))
        }
    }
}
