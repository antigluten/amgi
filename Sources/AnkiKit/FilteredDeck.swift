//
//  FilteredDeck.swift
//  AnkiKit
//
//  Settings for creating or editing a filtered deck — the Swift mirror of
//  the backend's `FilteredDeckForUpdate`.
//

public import Foundation

/// Card order for one filtered-deck search, matching Anki desktop's
/// "Order" menu. Raw values are the backend enum's wire values.
public enum FilteredDeckOrder: Int, Sendable, CaseIterable, Identifiable, Hashable {
    case oldestReviewedFirst = 0
    case random = 1
    case intervalsAscending = 2
    case intervalsDescending = 3
    case lapses = 4
    case added = 5
    case due = 6
    case reverseAdded = 7
    case retrievabilityAscending = 8
    case retrievabilityDescending = 9
    case relativeOverdueness = 10

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .oldestReviewedFirst: "Oldest seen first"
        case .random: "Random"
        case .intervalsAscending: "Increasing intervals"
        case .intervalsDescending: "Decreasing intervals"
        case .lapses: "Most lapses"
        case .added: "Order added"
        case .due: "Order due"
        case .reverseAdded: "Latest added first"
        case .retrievabilityAscending: "Retrievability ascending"
        case .retrievabilityDescending: "Retrievability descending"
        case .relativeOverdueness: "Relative overdueness"
        }
    }
}

/// One search term of a filtered deck (Anki allows two).
public struct FilteredDeckSearch: Sendable, Equatable, Hashable {
    public var search: String
    public var limit: Int
    public var order: FilteredDeckOrder

    public init(search: String, limit: Int = 100, order: FilteredDeckOrder = .random) {
        self.search = search
        self.limit = limit
        self.order = order
    }
}

/// Everything the create/edit screen shows. `raw` keeps the backend's
/// original message so fields the UI doesn't expose survive a round trip.
public struct FilteredDeckSettings: Sendable, Equatable {
    /// 0 for a deck that doesn't exist yet.
    public var id: DeckID
    public var name: String
    public var searches: [FilteredDeckSearch]
    public var reschedule: Bool
    public var previewAgainSecs: Int
    public var previewHardSecs: Int
    public var previewGoodSecs: Int
    package var raw: Data

    public var isNew: Bool { id.rawValue == 0 }

    public init(
        id: DeckID,
        name: String,
        searches: [FilteredDeckSearch],
        reschedule: Bool = true,
        previewAgainSecs: Int = 60,
        previewHardSecs: Int = 600,
        previewGoodSecs: Int = 0,
        raw: Data = Data()
    ) {
        self.id = id
        self.name = name
        self.searches = searches
        self.reschedule = reschedule
        self.previewAgainSecs = previewAgainSecs
        self.previewHardSecs = previewHardSecs
        self.previewGoodSecs = previewGoodSecs
        self.raw = raw
    }
}
