import AnkiBackend
import AnkiKit
import AnkiProtoBridge
import AnkiServices
import Dependencies
import Foundation
import Testing

@Suite struct SchedulerIntervalTests {
    @Test func queueHeadUsesSchedulerDescriptionsWithoutChangingAnswerStates() async throws {
        try await withScratchCollection("review-intervals") { backend, _ in
            let hour = Calendar.current.component(.hour, from: Date())
            try backend.setConfigJSONValue((hour + 4) % 24, for: "rollover")
            try backend.setConfigJSONValue(1_200, for: "collapseTime")
            let deck = DeckID(1)
            let configs = try await backend.invoke(.deckConfigsForUpdate(deckId: deck))
            var preset = try #require(configs.allConfig.first?.config)
            preset.config.learnSteps = [1.5, 90]
            try await backend.invoke(.updateDeckConfigs(
                UpdateDeckConfigsRequest(targetDeckID: deck, configs: [preset])
            ))
            let names = try await backend.invoke(.notetypeNames)
            let basic = try #require(names.first { $0.name == "Basic" })
            var note = try await backend.invoke(.newNote(notetypeId: basic.id))
            note.fields = ["Front", "Back"]
            try await backend.invoke(.addNote(template: note, deckId: deck))

            try withDependencies {
                $0.ankiBackend = backend
            } operation: {
                let scheduler = SchedulerService.liveValue
                let queue = try scheduler.getQueuedCards(200)
                let head = try #require(queue.cards.first)
                let labels = head.nextIntervals.mapValues { $0.filter { $0 != "\u{2068}" && $0 != "\u{2069}" } }
                #expect(labels[.again] == "<2m")
                #expect(labels[.good] == "1.5h")
                #expect(labels.count == 4)
                try scheduler.answerReviewCard(head.card.id, .good, 500, head.states)
            }
            let graphs = try await backend.invoke(.graphs(search: "deck:*", days: 1))
            #expect(graphs.today.answerCount == 1)
        }
    }
}
