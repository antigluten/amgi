//
//  BrowseView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

package import SwiftUI
import AppShared
import AnkiKit
import Theme
import SwiftUINavigation

enum BrowseSortOrder: String, CaseIterable, Sendable {
    case dateDesc = "Date (newest)"
    case titleAsc = "Title (A→Z)"
    case templateAsc = "Type (A→Z)"

    /// The order's display name; `rawValue` stays the stable identifier.
    var title: String {
        switch self {
        case .dateDesc: L("Date (newest)")
        case .titleAsc: L("Title (A→Z)")
        case .templateAsc: L("Type (A→Z)")
        }
    }
}

/// Browse container: owns navigation, sheets, selection, and the toolbar,
/// and drives a `BrowseModel` for load/search/paging + note mutations.
/// Rendering is delegated to `BrowseContent`; the model owns all I/O so the
/// View is thin presentation wiring with no direct engine access.
package struct BrowseView: View {
    @State private var model: BrowseModel
    @State private var selectionState = BrowseSelectionState()
    @State private var destination: BrowseDestination?
    @State private var pendingTool: BrowseTool?
    @FocusState private var searchFocused: Bool

    package init() {
        _model = State(initialValue: BrowseModel())
    }

    /// Seeded init for previews and tests — `BrowseModel` stays package-internal
    /// so the target's public surface is the four entry views, nothing more.
    init(model: BrowseModel) {
        _model = State(initialValue: model)
    }

    // The body is split into small layered computed views: a single chained
    // expression here blows past the Swift type-checker's time budget, so each
    // layer applies only a few modifiers.
    package var body: some View {
        @Bindable var model = model
        decoratedContent
            .searchable(text: $model.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: L("Search notes..."))
            .searchFocused($searchFocused)
            .task { await model.loadInitial() }
            // Keyed on the assembled query so text, deck, and tag changes all
            // restart one search — SwiftUI cancels the previous run, which is
            // what debounces the typing and keeps a stale result from landing.
            .task(id: model.searchQuery) { await model.performSearch() }
            .sensoryFeedback(trigger: selectionState.isSelectMode) { _, entered in
                entered ? .selection : nil
            }
    }

    private var decoratedContent: some View {
        dialogContent
            .navigationTitle(L("Browse"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .toolbarVisibility(selectionState.isSelectMode ? .hidden : .automatic, for: .tabBar)
            .navigationDestination(item: $pendingTool) { tool in
                switch tool {
                case .duplicates: DuplicatesView()
                }
            }
    }

    private var dialogContent: some View {
        sheetContent
            .confirmationDialog(
                L("Delete this note?"),
                isPresented: Binding($destination.deleteNote),
                presenting: pendingSwipeDelete
            ) { note in
                Button(L("Delete"), role: .destructive) {
                    Task { await model.delete(note.id) }
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: { _ in
                Text("This action cannot be undone.", bundle: .module)
            }
            .confirmationDialog(
                L("Delete \(selectionState.count) notes?"),
                isPresented: $destination.deleteSelected
            ) {
                Button(L("Delete"), role: .destructive) {
                    deleteSelected()
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text("This action cannot be undone.", bundle: .module)
            }
    }

    private var pendingSwipeDelete: NoteRecord? {
        if case .deleteNote(let note) = destination { return note }
        return nil
    }

    private var sheetContent: some View {
        BrowseContent(
            model: model,
            selectionState: $selectionState,
            onSwipeDelete: { destination = .deleteNote($0) }
        )
        .sheet(isPresented: $destination.addNote) {
            AddNoteView {
                Task { await model.performSearch() }
            }
        }
        #if canImport(UIKit)
        .sheet(isPresented: $destination.addImageOcclusion) {
            AddImageOcclusionNoteView { Task { await model.performSearch() } }
        }
        #endif
        .alert(
            L("Some changes didn't apply"),
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button(L("OK"), role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .sheet(isPresented: $destination.findReplaceSelected) {
            FindReplaceSheet(noteIDs: Array(selectionState.selectedNoteIDs)) {
                Task { await model.performSearch() }
            }
        }
        .sheet(isPresented: $destination.findReplaceAll) {
            FindReplaceSheet(noteIDs: []) {
                Task { await model.performSearch() }
            }
        }
        .sheet(isPresented: $destination.batchTag) {
            BatchTagSheet(noteIDs: selectionState.selectedNoteIDs) {
                Task {
                    selectionState.exitSelectMode()
                    await model.performSearch()
                }
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if selectionState.isSelectMode {
            ToolbarItem(placement: .confirmationAction) {
                Button(L("Done")) {
                    selectionState.exitSelectMode()
                }
            }
            selectionToolbar
        } else {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button(L("Add Note"), systemImage: "square.and.pencil") {
                        destination = .addNote
                    }
                    .keyboardShortcut("n", modifiers: .command)
                    Button(L("Add Image Occlusion"), systemImage: "rectangle.on.rectangle") {
                        destination = .addImageOcclusion
                    }
                } label: {
                    Label(L("Add"), systemImage: "plus")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if !model.notes.isEmpty {
                        Section {
                            Button(L("Select"), systemImage: "checkmark.circle") {
                                selectionState.enterSelectMode()
                            }
                        }
                        Section {
                            Picker(L("Sort By"), selection: $model.sortOrder) {
                                ForEach(BrowseSortOrder.allCases, id: \.self) { order in
                                    Text(order.title).tag(order)
                                }
                            }
                            .pickerStyle(.inline)
                        }
                    }
                    Section {
                        Button(L("Find"), systemImage: "magnifyingglass") {
                            searchFocused = true
                        }
                        .keyboardShortcut("f", modifiers: .command)
                        Button(L("Find Duplicates"), systemImage: "doc.on.doc") {
                            pendingTool = .duplicates
                        }
                        Button(L("Find & Replace"), systemImage: "text.magnifyingglass") {
                            destination = .findReplaceAll
                        }
                    }
                } label: {
                    Label(L("More"), systemImage: "ellipsis")
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var selectionToolbar: some ToolbarContent {
        ToolbarItem(placement: .bottomBar) {
            Button {
                suspendSelected()
            } label: {
                Label(L("Suspend"), systemImage: "pause.circle")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Menu {
                Button { applyFlag(1) } label: { Label(L("Red flag"),       systemImage: "flag.fill") }
                Button { applyFlag(2) } label: { Label(L("Orange flag"),    systemImage: "flag.fill") }
                Button { applyFlag(3) } label: { Label(L("Green flag"),     systemImage: "flag.fill") }
                Button { applyFlag(4) } label: { Label(L("Blue flag"),      systemImage: "flag.fill") }
                Button { applyFlag(5) } label: { Label(L("Pink flag"),      systemImage: "flag.fill") }
                Button { applyFlag(6) } label: { Label(L("Turquoise flag"), systemImage: "flag.fill") }
                Button { applyFlag(7) } label: { Label(L("Purple flag"),    systemImage: "flag.fill") }
                Divider()
                Button { applyFlag(0) } label: { Label(L("Clear flag"),     systemImage: "flag.slash") }
            } label: {
                Label(L("Flag"), systemImage: "flag")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Button {
                destination = .batchTag
            } label: {
                Label(L("Tags"), systemImage: "tag")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Button {
                destination = .findReplaceSelected
            } label: {
                Label(L("Find & Replace"), systemImage: "text.magnifyingglass")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Button(role: .destructive) {
                destination = .deleteSelected
            } label: {
                Label(L("Delete"), systemImage: "trash")
            }
            .disabled(selectionState.isEmpty)
        }
    }

    // MARK: - Selection actions

    /// Capture the current selection, drop out of select mode for snappy
    /// feedback, then run the batch mutation on the model.
    private func suspendSelected() {
        let ids = selectionState.selectedNoteIDs
        selectionState.exitSelectMode()
        Task { await model.suspendSelected(ids) }
    }

    private func applyFlag(_ value: UInt32) {
        let ids = selectionState.selectedNoteIDs
        selectionState.exitSelectMode()
        Task { await model.flagSelected(ids, value: value) }
    }

    private func deleteSelected() {
        let ids = selectionState.selectedNoteIDs
        selectionState.exitSelectMode()
        Task { await model.deleteSelected(ids) }
    }
}

// MARK: - BrowseContent

/// Pure rendering for the Browse screen: the note list (with select-mode,
/// swipe-to-delete, and paging hooks) plus the deck/tag filter bar. Reads
/// state from the model and drives mutations through it, but owns no I/O of
/// its own — so it renders in a `#Preview` from a seeded model.
struct BrowseContent: View {
    @Environment(\.palette) private var palette
    @Bindable var model: BrowseModel
    @Binding var selectionState: BrowseSelectionState
    let onSwipeDelete: (NoteRecord) -> Void

    var body: some View {
        statefulContent
            .safeAreaInset(edge: .top) {
                if !model.allDecks.isEmpty || !model.allTags.isEmpty {
                    filterBar
                }
            }
    }

    @ViewBuilder
    private var statefulContent: some View {
        if model.notes.isEmpty && !model.isLoading && model.searchText.isEmpty
            && model.activeDeck == nil && model.activeTag == nil {
            ContentUnavailableView(
                L("Browse Notes"),
                systemImage: "magnifyingglass",
                description: Text("Search by content, tags, or filter by deck.", bundle: .module)
            )
        } else if model.notes.isEmpty && !model.isLoading && model.searchFailed {
            ContentUnavailableView {
                Label(L("Search Failed"), systemImage: "exclamationmark.triangle")
            } description: {
                Text("The collection couldn't be searched.", bundle: .module)
            } actions: {
                Button(L("Try Again")) {
                    Task { await model.performSearch(debounce: .zero) }
                }
            }
        } else if model.notes.isEmpty && !model.isLoading {
            ContentUnavailableView.search(text: model.searchText)
        } else {
            noteList
        }
    }

    // MARK: - Note List

    private var noteList: some View {
        List(selection: listSelection) {
            ForEach(model.sortedNotes, id: \.id) { note in
                noteRow(note)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            onSwipeDelete(note)
                        } label: {
                            Label(L("Delete"), systemImage: "trash")
                        }
                    }
            }

            if model.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        #if os(iOS)
        .environment(\.editMode, editMode)
        #endif
    }

    /// The system list selection, so select mode gets the platform's own
    /// checkmarks, tap-to-toggle, VoiceOver traits and two-finger drag to
    /// select a run of notes. iOS only: on macOS a selectable list would
    /// change what a click on a note row does.
    ///
    /// Writes outside select mode are dropped: tapping a row's
    /// `NavigationLink` also selects that row, and keeping it would leave a
    /// selection behind on the way back. Select mode itself only turns on
    /// through edit mode — the menu, the long press, or the two-finger drag,
    /// which switches editing on before it selects.
    private var listSelection: Binding<Set<NoteID>>? {
        #if os(iOS)
        Binding(
            get: { selectionState.selectedNoteIDs },
            set: { ids in
                guard selectionState.isSelectMode else { return }
                selectionState.selectedNoteIDs = ids
            }
        )
        #else
        nil
        #endif
    }

    #if os(iOS)
    /// Select mode and the list's edit mode are one state. The Select menu
    /// item and the long press turn it on from our side; a two-finger drag
    /// turns it on from the list's side.
    private var editMode: Binding<EditMode> {
        Binding(
            get: { selectionState.isSelectMode ? .active : .inactive },
            set: { mode in
                if mode.isEditing {
                    selectionState.beginSelecting()
                } else {
                    selectionState.exitSelectMode()
                }
            }
        )
    }
    #endif

    @ViewBuilder
    private func noteRow(_ note: NoteRecord) -> some View {
        HStack {
            if selectionState.isSelectMode {
                // The list draws the checkmark and owns tap-to-toggle and the
                // selected trait, so the row is just the note.
                NoteRowView(note: note, notetypeName: model.notetypeNames[note.mid])
                    .onAppear { onRowAppear(note) }
            } else {
                HStack {
                    NavigationLink {
                        NoteEditingDestinationView(note: model.resolved(note)) {
                            Task { await model.performSearch() }
                        }
                    } label: {
                        NoteRowView(note: note, notetypeName: model.notetypeNames[note.mid])
                            .onAppear { onRowAppear(note) }
                    }
                    NoteContextMenuButton(model: model, noteId: note.id) {
                        Task { await model.performSearch() }
                    }
                }
                .contentShape(Rectangle())
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                        selectionState.enterSelectMode(preselect: note.id)
                    }
                )
                // The long press is the only way into select mode, and it's
                // not a gesture VoiceOver can perform — expose it as a named
                // action in the rotor as well.
                .accessibilityAction(named: L("Select")) {
                    selectionState.enterSelectMode(preselect: note.id)
                }
            }
        }
    }

    /// Lazy-load stub notes when they scroll on screen, and page in the next
    /// batch as the last row appears.
    private func onRowAppear(_ note: NoteRecord) {
        if note.sfld == "Loading..." {
            Task { await model.fetchNoteDetails(id: note.id) }
        }
        if note.id == model.notes.last?.id {
            Task { await model.loadNextPage() }
        }
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        VStack(spacing: 0) {
            if !model.allDecks.isEmpty {
                deckFilterBar
            }
            if !model.allTags.isEmpty {
                tagChipRow
            }
        }
        .background(.bar)
    }

    private var tagChipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                chipButton(label: L("All"), isSelected: model.activeTag == nil) {
                    model.activeTag = nil
                }
                ForEach(model.allTags, id: \.self) { tag in
                    chipButton(label: tag, isSelected: model.activeTag == tag) {
                        model.activeTag = (model.activeTag == tag) ? nil : tag
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var deckFilterBar: some View {
        VStack(spacing: 0) {
            // Top-level deck chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chipButton(label: L("All"), isSelected: model.activeDeck == nil) {
                        model.parentDeck = nil
                        model.activeDeck = nil
                    }
                    ForEach(model.topLevelDecks) { deck in
                        chipButton(
                            label: deck.name,
                            isSelected: model.parentDeck?.id == deck.id && model.activeDeck?.id == deck.id
                        ) {
                            model.parentDeck = deck
                            model.activeDeck = deck
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }

            // Subdeck row — stays visible as long as a parent with children is selected
            if !model.childDecks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // "All" chip = parent deck (includes subdecks)
                        chipButton(
                            label: L("All"),
                            isSelected: model.activeDeck?.id == model.parentDeck?.id,
                            small: true
                        ) {
                            model.activeDeck = model.parentDeck
                        }
                        ForEach(model.childDecks) { child in
                            chipButton(
                                label: shortName(child.name),
                                isSelected: model.activeDeck?.id == child.id,
                                small: true
                            ) {
                                model.activeDeck = child
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                }
            }
        }
    }
}

private extension BrowseContent {
    func chipButton(
        label: String,
        isSelected: Bool,
        small: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(label)
                .amgiFont(small ? .caption : .body)
                .padding(.horizontal, small ? 10 : 12)
                .padding(.vertical, small ? 4 : 6)
                .background(isSelected ? palette.accent : palette.surface)
                .foregroundStyle(isSelected ? .white : palette.textPrimary)
                .clipShape(Capsule())
        }
        .buttonStyle(.pressScale)
    }

    func shortName(_ fullName: String) -> String {
        String(fullName.split(separator: "::").last ?? Substring(fullName))
    }
}

// MARK: - NoteContextMenuButton

/// Resolves the first cardId for a note lazily on first appear, then shows
/// CardContextMenu.
///
/// The resolved ID is held in local `@State` while the model keeps the shared
/// cache behind `firstCardID(for:)` — so scrolling a row out and back still
/// doesn't re-issue the backend lookup, but one row resolving no longer
/// invalidates every other row's menu button.
@MainActor
struct NoteContextMenuButton: View {
    let model: BrowseModel
    let noteId: NoteID
    var onSuccess: (() -> Void)?

    @State private var cardId: CardID?

    var body: some View {
        Group {
            if let cardId {
                CardContextMenu(
                    cardId: cardId,
                    noteId: noteId,
                    onSuccess: onSuccess
                )
            } else {
                Image(systemName: "ellipsis.circle")
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(.tertiary)
            }
        }
        .task(id: noteId) {
            cardId = await model.firstCardID(for: noteId)
        }
    }
}

// MARK: - NoteRowView

struct NoteRowView: View {
    @Environment(\.palette) private var palette
    let note: NoteRecord
    let notetypeName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note.sfld)
                .amgiFont(.body)
                .lineLimit(1)
            if let subtitle = composeNoteSubtitle(notetypeName: notetypeName, tags: note.tags) {
                Text(subtitle)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    // Seed the model directly: BrowseContent has no `.task`, so the sample
    // notes aren't overwritten by a load, and no live backend is touched.
    let model = BrowseModel()
    model.notes = [
        NoteRecord(id: NoteID(1), guid: "g1", mid: NotetypeID(1), mod: 1_700_000_300,
                   tags: "vocab", flds: "", sfld: "안녕하세요 — hello", csum: 0),
        NoteRecord(id: NoteID(2), guid: "g2", mid: NotetypeID(1), mod: 1_700_000_200,
                   tags: "marked grammar", flds: "", sfld: "Bonjour le monde", csum: 0),
        NoteRecord(id: NoteID(3), guid: "g3", mid: NotetypeID(2), mod: 1_700_000_100,
                   flds: "", sfld: "The quick brown fox jumps over the lazy dog", csum: 0),
    ]
    model.allNotes = model.notes
    model.hasMorePages = false
    model.notetypeNames = [NotetypeID(1): "Basic", NotetypeID(2): "Cloze"]
    model.allTags = ["vocab", "grammar", "marked"]
    return NavigationStack {
        BrowseContent(
            model: model,
            selectionState: .constant(BrowseSelectionState()),
            onSwipeDelete: { _ in }
        )
        .navigationTitle("Browse")
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
