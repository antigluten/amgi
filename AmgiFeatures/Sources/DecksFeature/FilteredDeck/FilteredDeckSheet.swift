//
//  FilteredDeckSheet.swift
//  DecksFeature
//
//  Create a filtered deck from any Anki search, or edit an existing
//  filtered deck's searches — the mobile equivalent of Anki desktop's
//  "Tools → Create Filtered Deck" dialog.
//

import SwiftUI
import AppShared
import Theme
import AnkiKit
import AnkiClients
import Dependencies

struct FilteredDeckSheet: View {
    /// Deck to edit; nil creates a new filtered deck.
    let editing: DeckID?
    /// Search to start a new deck with (e.g. the deck it was opened from).
    let initialSearch: String?
    /// Called after a successful save with the deck's id and name.
    let onSaved: (DeckID, String) -> Void

    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.collectionStore) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var settings: FilteredDeckSettings?
    @State private var primary = FilteredDeckSearch(search: "")
    @State private var secondary = FilteredDeckSearch(search: "", limit: 20, order: .due)
    @State private var useSecondFilter = false
    @State private var limitText = "100"
    @State private var secondLimitText = "20"
    @State private var isSaving = false
    @State private var loadError: String?
    @State private var errorMessage: String?
    @State private var pickerTarget: PickerTarget?
    /// Once the user types a name, picks stop renaming the deck.
    @State private var nameEdited = false
    /// The backend's prefilled search for a new deck (the current deck);
    /// replaced, not extended, by the first pick.
    @State private var seededSearch: String?

    private enum PickerTarget: Int, Identifiable {
        case primary, secondary
        var id: Int { rawValue }
    }

    init(
        editing: DeckID? = nil,
        initialSearch: String? = nil,
        onSaved: @escaping (DeckID, String) -> Void
    ) {
        self.editing = editing
        self.initialSearch = initialSearch
        self.onSaved = onSaved
    }

    private var isNew: Bool { editing == nil }

    var body: some View {
        NavigationStack {
            Group {
                if let settings {
                    form(settings)
                } else if let loadError {
                    ContentUnavailableView(
                        "Couldn't load filtered deck",
                        systemImage: "exclamationmark.triangle",
                        description: Text(loadError)
                    )
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(isNew ? "New Filtered Deck" : "Filter Options")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Build" : "Rebuild") {
                        Task { await save() }
                    }
                    .disabled(!canSave || isSaving)
                }
            }
            .alert(
                isNew ? "Couldn't build deck" : "Couldn't rebuild deck",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
                presenting: errorMessage
            ) { _ in
                Button("OK") {}
            } message: { message in
                Text(message)
            }
            .task { await load() }
            .sheet(item: $pickerTarget) { target in
                SearchPickerSheet { clause, suggestion in
                    apply(clause, suggestion: suggestion, to: target)
                }
            }
        }
    }

    private func apply(_ clause: String, suggestion: String?, to target: PickerTarget) {
        guard !clause.isEmpty else { return }
        switch target {
        case .primary:
            let base = primary.search == seededSearch ? "" : primary.search
            primary.search = Self.appending(clause, to: base)
            seededSearch = nil
        case .secondary:
            secondary.search = Self.appending(clause, to: secondary.search)
        }
        if isNew, !nameEdited, target == .primary, let suggestion {
            settings?.name = suggestion
        }
    }

    private var canSave: Bool {
        guard let settings else { return false }
        return !settings.name.trimmingCharacters(in: .whitespaces).isEmpty
            && !primary.search.trimmingCharacters(in: .whitespaces).isEmpty
            && Self.parseLimit(limitText) != nil
            && (!useSecondFilter || Self.parseLimit(secondLimitText) != nil)
    }

    // MARK: - Form

    @ViewBuilder
    private func form(_ current: FilteredDeckSettings) -> some View {
        Form {
            Section("Name") {
                TextField("Deck name", text: Binding(
                    get: { settings?.name ?? "" },
                    set: { settings?.name = $0; nameEdited = true }
                ))
                .autocorrectionDisabled()
            }

            searchSection(
                title: "Filter",
                term: $primary,
                limitText: $limitText,
                target: .primary
            )

            Section {
                Toggle("Second filter", isOn: $useSecondFilter.animation())
            } footer: {
                Text("Pulls in extra cards with a different search, limit and order.")
            }
            if useSecondFilter {
                searchSection(
                    title: "Filter 2",
                    term: $secondary,
                    limitText: $secondLimitText,
                    target: .secondary
                )
            }

            Section {
                Toggle("Reschedule cards based on my answers", isOn: Binding(
                    get: { settings?.reschedule ?? true },
                    set: { settings?.reschedule = $0 }
                ))
            } footer: {
                Text(current.reschedule
                     ? "Your answers count as normal reviews."
                     : "Preview mode: answers don't change scheduling. Cards return home when you answer Easy or the delay is 0.")
            }

            if !(settings?.reschedule ?? true) {
                Section("Preview delays (seconds)") {
                    delayField("Again", keyPath: \.previewAgainSecs)
                    delayField("Hard", keyPath: \.previewHardSecs)
                    delayField("Good", keyPath: \.previewGoodSecs)
                }
            }

            Section("Search examples") {
                ForEach(Self.examples, id: \.search) { example in
                    Button {
                        primary.search = Self.appending(example.search, to: primary.search)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(example.title)
                            Text(example.search)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func searchSection(
        title: String,
        term: Binding<FilteredDeckSearch>,
        limitText: Binding<String>,
        target: PickerTarget
    ) -> some View {
        Section {
            Button {
                pickerTarget = target
            } label: {
                Label("Choose tags or decks…", systemImage: "list.bullet.indent")
            }
            TextField("Search — or use Choose tags or decks", text: term.search, axis: .vertical)
                .lineLimit(1...4)
                .font(.body.monospaced())
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            HStack {
                Text("Limit to")
                Spacer()
                TextField("100", text: limitText)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                Text("cards").foregroundStyle(.secondary)
            }
            Picker("Order", selection: term.order) {
                ForEach(FilteredDeckOrder.allCases) { order in
                    Text(order.label).tag(order)
                }
            }
        } header: {
            Text(title)
        } footer: {
            Text("Uses the same search syntax as Browse. Suspended and buried cards, and cards already in another filtered deck, are skipped.")
        }
    }

    private func delayField(_ label: String, keyPath: WritableKeyPath<FilteredDeckSettings, Int>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", text: Binding(
                get: { settings.map { String($0[keyPath: keyPath]) } ?? "" },
                set: { if let v = Int($0.filter(\.isNumber)) { settings?[keyPath: keyPath] = v } }
            ))
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 90)
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
        }
    }
}

// MARK: - Load / save

private extension FilteredDeckSheet {
    func load() async {
        guard settings == nil else { return }
        do {
            var loaded = try await deckClient.filteredDeckSettings(editing ?? DeckID(0))
            if isNew, let initialSearch, !initialSearch.isEmpty {
                if loaded.searches.isEmpty { loaded.searches = [FilteredDeckSearch(search: initialSearch)] }
                else { loaded.searches[0].search = initialSearch }
            }
            if isNew, initialSearch == nil { seededSearch = loaded.searches.first?.search }
            if let first = loaded.searches.first {
                primary = first
                limitText = String(first.limit)
            }
            if loaded.searches.count > 1 {
                secondary = loaded.searches[1]
                secondLimitText = String(loaded.searches[1].limit)
                useSecondFilter = true
            }
            settings = loaded
        } catch {
            loadError = error.localizedDescription
        }
    }

    func save() async {
        guard var toSave = settings,
              let limit = Self.parseLimit(limitText) else { return }
        isSaving = true
        defer { isSaving = false }
        toSave.name = toSave.name.trimmingCharacters(in: .whitespaces)
        var first = primary
        first.search = first.search.trimmingCharacters(in: .whitespacesAndNewlines)
        first.limit = limit
        var searches = [first]
        if useSecondFilter, let limit2 = Self.parseLimit(secondLimitText),
           !secondary.search.trimmingCharacters(in: .whitespaces).isEmpty {
            var second = secondary
            second.search = second.search.trimmingCharacters(in: .whitespacesAndNewlines)
            second.limit = limit2
            searches.append(second)
        }
        toSave.searches = searches
        do {
            let result = try await deckClient.saveFilteredDeck(toSave)
            store.apply(CollectionChanges(card: true, deck: true, studyQueues: true).union(result.changes))
            onSaved(result.id, toSave.name)
            dismiss()
        } catch {
            errorMessage = Self.friendly(error)
        }
    }

    static func parseLimit(_ text: String) -> Int? {
        guard let v = Int(text.trimmingCharacters(in: .whitespaces)), v > 0, v <= 99_999 else { return nil }
        return v
    }

    static func appending(_ term: String, to search: String) -> String {
        let trimmed = search.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? term : "\(trimmed) \(term)"
    }

    static func friendly(_ error: any Error) -> String {
        let text = error.localizedDescription
        if text.localizedCaseInsensitiveContains("no cards") || text.localizedCaseInsensitiveContains("matched") {
            return "No cards matched this search. Suspended and buried cards, and cards already in another filtered deck, can't be pulled in."
        }
        return text
    }

    struct Example { let title: String; let search: String }

    static let examples: [Example] = [
        Example(title: "Due today", search: "is:due"),
        Example(title: "New cards only", search: "is:new"),
        Example(title: "Failed today", search: "rated:1:1"),
        Example(title: "Answered in the last 7 days", search: "rated:7"),
        Example(title: "Has a tag (and its children)", search: "tag:PYQ::*"),
        Example(title: "Exclude a tag", search: "-tag:PYQ::not_in_notes"),
        Example(title: "Flagged red", search: "flag:1"),
        Example(title: "Hardest cards (FSRS)", search: "prop:d>0.7"),
    ]
}
