//
//  Scheduler+Proto.swift
//  AnkiProtoBridge
//
//  Created by Vladimir Gusev on 12.05.2026.
//

package import AnkiKit
package import AnkiProto
import Foundation

// MARK: - Rating

package func protoRating(_ rating: Rating) -> Anki_Scheduler_CardAnswer.Rating {
    switch rating {
    case .again: .again
    case .hard:  .hard
    case .good:  .good
    case .easy:  .easy
    }
}

// MARK: - CardRecord

package extension CardRecord {
    init(_ proto: Anki_Cards_Card) {
        self.init(
            id: CardID(proto.id),
            nid: NoteID(proto.noteID),
            did: DeckID(proto.deckID),
            ord: Int32(proto.templateIdx),
            mod: proto.mtimeSecs,
            usn: proto.usn,
            type: Int16(proto.ctype),
            queue: Int16(proto.queue),
            due: proto.due,
            ivl: Int32(proto.interval),
            factor: Int32(proto.easeFactor),
            reps: Int32(proto.reps),
            lapses: Int32(proto.lapses),
            left: Int32(proto.remainingSteps),
            odue: proto.originalDue,
            odid: DeckID(proto.originalDeckID),
            flags: Int32(proto.flags),
            data: proto.customData
        )
    }
}

extension CardRecord: BridgeDecodable {
    package typealias Proto = Anki_Cards_Card
}

// MARK: - SchedulingState seconds

package func scheduledSecs(_ state: Anki_Scheduler_SchedulingState) -> UInt32 {
    switch state.kind {
    case .normal(let n):
        return normalScheduledSecs(n)
    case .filtered(let f):
        switch f.kind {
        case .rescheduling(let r): return normalScheduledSecs(r.originalState)
        case .preview(let p):      return p.scheduledSecs
        case .none:                return 0
        }
    case .none:
        return 0
    }
}

package func normalScheduledSecs(_ normal: Anki_Scheduler_SchedulingState.Normal) -> UInt32 {
    switch normal.kind {
    case .new: return 0
    case .learning(let s):  return s.scheduledSecs
    case .review(let s):    return s.scheduledDays * 86400
    case .relearning(let s): return s.learning.scheduledSecs
    case .none: return 0
    }
}

// MARK: - Interval formatting

/// Mirrors the engine's `answer_button_time` (rslib/src/scheduler/timespan.rs):
/// the largest unit the span reaches, with seconds, minutes and days rounded to
/// whole numbers and hours, months and years to one decimal ("1.5h", "1.1mo").
/// A month is a twelfth of a 365-day year. Only a fallback — the reviewer asks
/// the engine itself via `describeNextStates`.
package func formatInterval(_ secs: UInt32) -> String {
    let seconds = Double(secs)
    let minute = 60.0, hour = 60 * minute, day = 24 * hour
    let year = 365 * day, month = year / 12

    func whole(_ value: Double) -> String { String(Int(value.rounded())) }
    func oneDecimal(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }

    if seconds < minute { return whole(seconds) + "s" }
    if seconds < hour { return whole(seconds / minute) + "m" }
    if seconds < day { return oneDecimal(seconds / hour) + "h" }
    if seconds < month { return whole(seconds / day) + "d" }
    if seconds < year { return oneDecimal(seconds / month) + "mo" }
    return oneDecimal(seconds / year) + "y"
}
