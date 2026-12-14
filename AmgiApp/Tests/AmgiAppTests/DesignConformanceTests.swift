//
//  DesignConformanceTests.swift
//  AmgiAppTests
//
//  Created by Vladimir Gusev on 16.07.2026.
//

import Testing
import Foundation

@Suite("Design-language conformance")
struct DesignConformanceTests {
    private enum Rule: String, CaseIterable {
        case accent = #"Color\.accentColor|\.accentColor\b"#
        case semantic = #"Color\(\.(system|secondarySystem|tertiarySystem)"#
        case uiColor = #"UIColor\(red:"#
        case role = #"\.(foregroundStyle|foregroundColor|tint|fill)\(\s*\.(red|green|orange|blue|purple|cyan|yellow|gray|secondary|primary)\s*\)"#
        case color = #"\bColor\.(red|green|orange|blue|purple|cyan|yellow|gray|grey|secondary|primary|white|black)\b"#
        case argument = #"\b(color|tint|fill):\s*\.(red|green|orange|blue|purple|cyan|yellow|gray|grey|pink|mint|teal|indigo|brown|primary|secondary)\b"#
        case radius = #"cornerRadius:\s*\d"#
        case shadow = #"\.shadow\("#
        case font = #"\.font\(\s*\.(largeTitle|title|title2|title3|headline|subheadline|body|callout|footnote|caption|caption2)\b"#
        case fixedText = #"Text\([^\n]*\n\s*\.font\(\s*\.system\(size:\s*\d"#
        case curve = #"(withAnimation|\.animation)\(\s*\.(easeInOut|easeIn|easeOut|linear|default|spring|smooth|snappy|bouncy|interactiveSpring)\b"#
        case implicitAnimation = #"withAnimation\s*\{"#
        case material = #"\.(ultraThin|thin|regular|thick|ultraThick)Material\b"#
        case glass = #"\.glassEffect\("#
    }

    private static let watch = "Compact watchOS styling outside the iOS theme pipeline"
    private static let allowances: [String: (reason: String, counts: [Rule: Int])] = [
        "Watch/WatchApp.swift": (watch, [.font: 1]),
        "WatchFeature/WatchDeckDetailView.swift": (watch, [.role: 1, .font: 2]),
        "WatchFeature/WatchDeckListView.swift": (watch, [.font: 2]),
        "WatchFeature/WatchLoginView.swift": (watch, [.role: 1, .font: 2]),
        "WatchFeature/WatchReviewView.swift": (watch, [.role: 2, .color: 1, .argument: 3, .font: 4]),
        "BrowseFeature/ImageOcclusionMaskSummaryCard.swift": ("Mask thumbnail clip", [.radius: 1]),
        "BrowseFeature/OcclusionCanvasUIView+Drawing.swift": ("Canvas drawing geometry", [.radius: 1]),
        "BrowseFeature/OcclusionCanvasUIView+Geometry.swift": ("Handle fill", [.uiColor: 1]),
        "BrowseFeature/OcclusionCanvasUIView.swift": ("Mask and handle fills", [.uiColor: 6]),
        "BrowseFeature/ZoomableOcclusionCanvasView.swift": ("UIKit canvas backing", [.uiColor: 1]),
        "ReaderFeature/Reader/ChapterReaderView.swift": ("Reader overlay", [.radius: 1]),
        "ReviewFeature/CardHTMLBuilder.swift": ("Template CSS parsing", [.uiColor: 1]),
        "SettingsFeature/AppearanceSettingsView.swift": ("Theme swatch", [.radius: 1]),
        "StatsCharts/HeatmapChartOptimized.swift": ("Grid cells and axis labels", [.radius: 2, .fixedText: 2]),
        "TemplatesFeature/TemplateEditorView.swift": ("Editor panels and matching borders", [.radius: 6]),
        "UI/DeckDetail/DeckCustomStudyCard.swift": ("Icon tile", [.radius: 1]),
        "UI/DeckDetail/DeckDetailScreen.swift": ("Preview heatmap stub", [.role: 1, .font: 1]),
        "UI/DeckDetail/DeckDetailTile.swift": ("Preview backgrounds", [.color: 4]),
        "UI/DeckDetail/DeckHero.swift": ("Hero caption", [.font: 1]),
        "UI/DeckDetail/DeckHeroTile.swift": ("Tile border and elevation", [.color: 2, .shadow: 1]),
        "UI/DeckDetail/DeckStudyButton.swift": ("Button label and elevation", [.font: 1, .shadow: 1]),
        "UI/DeckDetail/DeckSubdeckRow.swift": ("Icon tile", [.radius: 1]),
        "UI/DeckDetail/InsightsCard.swift": ("Preview background", [.color: 1]),
        "UI/Heatmap/ActivityHeatmapCard.swift": ("Grid cells, labels and previews", [.color: 5, .radius: 2, .fixedText: 2]),
        "UI/Hero/LibraryHeroCard.swift": ("Chart geometry and previews", [.color: 3, .radius: 1]),
        "UI/Library/DeckListRowView.swift": ("Deck badge and preview", [.role: 1, .fixedText: 1]),
        "UI/Modifiers/AmgiModifiers.swift": ("Shared shadow implementation", [.shadow: 1]),
        "UI/ReaderLibrary/BookCoverPalette.swift": ("Book artwork", [.color: 2]),
        "UI/ReaderLibrary/BookCoverPlaceholder.swift": ("Book cover caption", [.font: 1]),
        "UI/Study/StudyDeckRow.swift": ("Deck badge", [.fixedText: 1]),
        "UI/Study/StudyDueRing.swift": ("Preview background", [.color: 1]),
        "UI/Study/StudyReadingRec.swift": ("Book cover text and preview", [.color: 1, .shadow: 2, .fixedText: 1]),
    ]

    private static func relativePath(_ file: URL, under root: URL) throws -> String {
        let base = root.resolvingSymlinksInPath().pathComponents
        let path = file.resolvingSymlinksInPath().pathComponents
        guard path.starts(with: base), path.count > base.count else { throw CocoaError(.fileReadInvalidFileName) }
        return path.dropFirst(base.count).joined(separator: "/")
    }

    @Test func aliasesResolveToTheSamePathAndSiblingsAreRejected() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: dir) }
        let root = dir.appendingPathComponent("src")
        let alias = dir.appendingPathComponent("alias")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: alias, withDestinationURL: root)
        let file = root.appendingPathComponent("View.swift")
        try Data().write(to: file)
        #expect(try Self.relativePath(file, under: alias) == "View.swift")
        #expect(try Self.relativePath(alias.appendingPathComponent("View.swift"), under: root) == "View.swift")
        #expect(throws: CocoaError.self) {
            try Self.relativePath(dir.appendingPathComponent("src-copy/View.swift"), under: root)
        }
    }

    @Test func noNewViolations() throws {
        let rules = try Rule.allCases.map { ($0, try NSRegularExpression(pattern: $0.rawValue)) }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        var unused = Set(Self.allowances.keys)
        var problems: [String] = []
        for folder in ["AmgiApp/Sources", "AmgiFeatures/Sources", "AmgiUI/Sources/UI"] {
            let root = repo.appendingPathComponent(folder).resolvingSymlinksInPath()
            let walker = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) { url, error in
                Issue.record("Cannot enumerate \(url): \(error)")
                return false
            })
            var count = 0
            for case let url as URL in walker where url.pathExtension == "swift" {
                count += 1
                let relative = try Self.relativePath(url, under: root)
                let path = folder.hasPrefix("AmgiUI/") ? "UI/" + relative : relative
                unused.remove(path)
                let allowance = Self.allowances[path]
                let text = try String(contentsOf: url, encoding: .utf8)
                    .replacing(/(?m)^[ \t]*\/\/[^\n]*/, with: "")
                let range = NSRange(text.startIndex..., in: text)
                for (rule, regex) in rules {
                    let matches = regex.matches(in: text, range: range)
                    let expected = allowance?.counts[rule] ?? 0
                    guard matches.count != expected else { continue }
                    let lines = matches.compactMap { Range($0.range, in: text) }.map {
                        text[..<$0.lowerBound].filter(\.isNewline).count + 1
                    }
                    problems.append("\(path): \(rule) at lines \(lines), expected \(expected) (\(allowance?.reason ?? "no exception"))")
                }
            }
            #expect(count > 0, "No Swift sources in \(folder)")
        }
        #expect(unused.isEmpty, "Remove stale design exceptions: \(unused.sorted())")
        #expect(problems.isEmpty, "\(problems.sorted().joined(separator: "\n"))")
    }
}
