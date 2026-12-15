//
//  SearchPicker.swift
//  DecksFeature
//
//  Builds a filtered-deck search by tapping through the collection's tag
//  and deck hierarchies instead of typing names like
//  `Marrow_ED8::Medicine::Endocrinology::18_Thyrotoxicosis_and_thyroiditis`.
//

import SwiftUI
import AnkiKit
import AnkiClients
import Dependencies

// MARK: - Model (pure, testable)

/// One row of the tag or deck tree. `path` is the exact name Anki stores;
/// `title` is what the row shows.
struct SearchPickerNode: Identifiable, Hashable {
    enum Kind: Hashable { case tag, deck }

    let kind: Kind
    let path: String
    let title: String
    var children: [SearchPickerNode]?

    var id: String { "\(kind)|\(path)" }

    // Identity is the path; children don't take part, so a node found by
    // search equals the same node reached through the tree.
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// `tag:x` matches x and every tag nested under it; `deck:"x"` matches
    /// x and its subdecks — so picking a parent selects its whole branch.
    var searchTerm: String {
        switch kind {
        case .tag: SearchPicker.tagTerm(path)
        case .deck: DeckSearch.term(path)
        }
    }
}

enum SearchPickerMode: Hashable {
    case include
    case exclude

    var next: SearchPickerMode? {
        switch self {
        case .include: .exclude
        case .exclude: nil
        }
    }
}

enum SearchPicker {
    /// Readable label for one `::` segment: `18_Thyrotoxicosis_and_thyroiditis`
    /// → `18 Thyrotoxicosis and thyroiditis`.
    static func title(for segment: String) -> String {
        segment.replacingOccurrences(of: "_", with: " ")
    }

    /// Folds flat `A::B::C` tag names into a tree, keeping every level
    /// selectable. Sorted case-insensitively at each level.
    static func tagTree(_ tags: [String]) -> [SearchPickerNode] {
        final class Box {
            var children: [String: Box] = [:]
            var order: [String] = []
            func child(_ key: String) -> Box {
                if let existing = children[key] { return existing }
                let made = Box()
                children[key] = made
                order.append(key)
                return made
            }
        }
        let root = Box()
        for tag in tags {
            var box = root
            for segment in tag.split(separator: "::", omittingEmptySubsequences: true) {
                box = box.child(String(segment))
            }
        }
        func build(_ box: Box, prefix: String) -> [SearchPickerNode] {
            box.order
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                .map { key in
                    let path = prefix.isEmpty ? key : "\(prefix)::\(key)"
                    let kids = build(box.children[key]!, prefix: path)
                    return SearchPickerNode(
                        kind: .tag,
                        path: path,
                        title: title(for: key),
                        children: kids.isEmpty ? nil : kids
                    )
                }
        }
        return build(root, prefix: "")
    }

    /// Normal decks only — filtered decks can't feed another filtered deck.
    static func deckTree(_ nodes: [DeckTreeNode]) -> [SearchPickerNode] {
        nodes
            .filter { !$0.isFiltered }
            .map { node in
                let kids = deckTree(node.children)
                return SearchPickerNode(
                    kind: .deck,
                    path: node.fullName,
                    title: node.name,
                    children: kids.isEmpty ? nil : kids
                )
            }
    }

    static func tagTerm(_ tag: String) -> String {
        let needsQuotes = tag.contains { " ()\"".contains($0) }
        guard needsQuotes else { return "tag:\(tag)" }
        let escaped = tag
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"tag:\(escaped)\""
    }

    /// Included items are OR-ed together; excluded items are each negated.
    /// The result is AND-ed onto whatever the search already holds.
    static func query(_ selection: [SearchPickerNode: SearchPickerMode]) -> String {
        let ordered = selection.sorted { $0.key.id < $1.key.id }
        let includes = ordered.filter { $0.value == .include }.map(\.key.searchTerm)
        let excludes = ordered.filter { $0.value == .exclude }.map { "-\($0.key.searchTerm)" }
        var parts: [String] = []
        switch includes.count {
        case 0: break
        case 1: parts.append(includes[0])
        default: parts.append("(" + includes.joined(separator: " OR ") + ")")
        }
        parts.append(contentsOf: excludes)
        return parts.joined(separator: " ")
    }

    /// A deck name built from what was included, e.g. "Endocrinology + 2022".
    static func suggestedName(_ selection: [SearchPickerNode: SearchPickerMode]) -> String? {
        let titles = selection
            .filter { $0.value == .include }
            .keys
            .sorted { $0.id < $1.id }
            .map { node in
                // Drop a leading "NN " chapter/system number for the name.
                node.title.replacingOccurrences(of: #"^\d+\s+"#, with: "", options: .regularExpression)
            }
        guard !titles.isEmpty else { return nil }
        let joined = titles.prefix(3).joined(separator: " + ")
        return titles.count > 3 ? joined + " + …" : joined
    }

    /// Every node whose title or path contains `text`, flattened.
    static func matches(_ text: String, in nodes: [SearchPickerNode]) -> [SearchPickerNode] {
        var out: [SearchPickerNode] = []
        func walk(_ list: [SearchPickerNode]) {
            for node in list {
                if node.title.localizedCaseInsensitiveContains(text)
                    || node.path.localizedCaseInsensitiveContains(text) {
                    out.append(node)
                }
                walk(node.children ?? [])
            }
        }
        walk(nodes)
        return out
    }
}

// MARK: - Sheet

struct SearchPickerSheet: View {
    /// Receives the search clause and an optional suggested deck name.
    let onDone: (_ clause: String, _ suggestedName: String?) -> Void

    @Dependency(\.tagClient) private var tagClient
    @Dependency(\.deckClient) private var deckClient
    @Environment(\.dismiss) private var dismiss

    private enum Source: String, CaseIterable, Identifiable {
        case tags = "Tags"
        case decks = "Decks"
        var id: String { rawValue }
    }

    @State private var source: Source = .tags
    @State private var tagNodes: [SearchPickerNode] = []
    @State private var deckNodes: [SearchPickerNode] = []
    @State private var selection: [SearchPickerNode: SearchPickerMode] = [:]
    @State private var filter = ""
    @State private var loading = true
    @State private var loadError: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Source", selection: $source) {
                    ForEach(Source.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                list

                if !selection.isEmpty {
                    preview
                }
            }
            .searchable(text: $filter, prompt: "Find a chapter, system or tag")
            .navigationTitle("Choose Cards")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        onDone(SearchPicker.query(selection), SearchPicker.suggestedName(selection))
                        dismiss()
                    }
                    .disabled(selection.isEmpty)
                }
            }
            .task { await load() }
        }
    }

    private var currentNodes: [SearchPickerNode] {
        source == .tags ? tagNodes : deckNodes
    }

    @ViewBuilder
    private var list: some View {
        if loading {
            Spacer()
            ProgressView()
            Spacer()
        } else if let loadError {
            ContentUnavailableView("Couldn't load", systemImage: "exclamationmark.triangle", description: Text(loadError))
        } else if currentNodes.isEmpty {
            ContentUnavailableView(
                source == .tags ? "No tags" : "No decks",
                systemImage: "tag",
                description: Text("Nothing to choose from yet.")
            )
        } else {
            List {
                Section {
                    if filter.trimmingCharacters(in: .whitespaces).isEmpty {
                        OutlineGroup(currentNodes, children: \.children) { node in
                            row(node, showPath: false)
                        }
                    } else {
                        ForEach(SearchPicker.matches(filter, in: currentNodes)) { node in
                            row(node, showPath: true)
                        }
                    }
                } footer: {
                    Text("Tap once to include (✓), again to exclude (⊖), again to clear. Picking a parent includes everything under it.")
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    private func row(_ node: SearchPickerNode, showPath: Bool) -> some View {
        let mode = selection[node]
        return Button {
            if let mode {
                selection[node] = mode.next
            } else {
                selection[node] = .include
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.title)
                        .foregroundStyle(.primary)
                    if showPath {
                        Text(node.path.replacingOccurrences(of: "::", with: " › ").replacingOccurrences(of: "_", with: " "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                switch mode {
                case .include:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .exclude:
                    Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                case nil:
                    Image(systemName: "circle").foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(node.title))
        .accessibilityValue(Text(mode == .include ? "Included" : mode == .exclude ? "Excluded" : "Not selected"))
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Adds to search").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { selection.removeAll() }
                    .font(.caption)
            }
            Text(SearchPicker.query(selection))
                .font(.caption.monospaced())
                .lineLimit(3)
                .textSelection(.enabled)
        }
        .padding()
        .background(.bar)
    }

    private func load() async {
        defer { loading = false }
        do {
            async let tags = tagClient.getAllTags()
            async let decks = deckClient.fetchTree()
            tagNodes = SearchPicker.tagTree(try await tags)
            deckNodes = SearchPicker.deckTree(try await decks)
        } catch {
            loadError = error.localizedDescription
        }
    }
}
