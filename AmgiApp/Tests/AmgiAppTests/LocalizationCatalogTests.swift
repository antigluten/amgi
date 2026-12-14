//
//  LocalizationCatalogTests.swift
//  AmgiAppTests
//

import Testing
import Foundation

/// A key missing from a language, or a translation with the wrong format
/// specifiers, ships silently: the first shows English, the second garbage.
@Suite("String catalogs")
struct LocalizationCatalogTests {
    private static let languages = ["ja", "ko", "zh-Hans", "zh-Hant"]

    private static let catalogs: [URL] = {
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // AmgiAppTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // AmgiApp
            .deletingLastPathComponent()   // repo root
        return ["AmgiApp", "AmgiFeatures", "AmgiUI"].flatMap { dir -> [URL] in
            let walker = FileManager.default.enumerator(at: repo.appendingPathComponent(dir), includingPropertiesForKeys: nil)
            return (walker?.allObjects as? [URL] ?? []).filter {
                $0.pathExtension == "xcstrings" && !$0.path.contains("/Derived/")
            }
        }
    }()

    @Test func catalogsAreFound() {
        #expect(Self.catalogs.count >= 18, "Found \(Self.catalogs.map(\.lastPathComponent))")
    }

    @Test(arguments: catalogs)
    func everyKeyIsTranslatedWithMatchingSpecifiers(_ catalog: URL) throws {
        let json = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any]
        )
        let strings = try #require(json["strings"] as? [String: [String: Any]])
        let name = catalog.pathComponents.suffix(4).joined(separator: "/")

        for (key, entry) in strings {
            if entry["shouldTranslate"] as? Bool == false { continue }
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            let expected = Self.specifiers(in: key)

            for language in Self.languages {
                guard let localization = localizations[language] else {
                    Issue.record("\(name): \"\(key)\" has no \(language)")
                    continue
                }
                for (unit, isVariation) in Self.stringUnits(in: localization, isVariation: false) {
                    let state = unit["state"] as? String
                    let value = unit["value"] as? String ?? ""
                    #expect(state == "translated", "\(name): \"\(key)\" [\(language)] is \(state ?? "nil")")
                    let found = Self.specifiers(in: value)
                    // A plural leaf may leave out an argument ("one" → "that item"), but never retype one.
                    let matches = isVariation || value.contains("%#@")
                        ? found.allSatisfy { expected[$0.key] == $0.value }
                        : found == expected
                    #expect(matches, "\(name): \"\(key)\" [\(language)] \"\(value)\" has \(found), expected \(expected)")
                }
            }
        }
    }

    /// Conversion type per argument number, e.g. "%2$@ of %1$lld" → [1: "lld", 2: "@"].
    static func specifiers(in format: String) -> [Int: String] {
        var sequential = 0
        var result: [Int: String] = [:]
        for match in format.replacing("%%", with: "").matches(of: /%(?:(\d+)\$)?(l{0,2}[duxXfgeE@])/) {
            sequential += 1
            result[match.output.1.flatMap { Int($0) } ?? sequential] = String(match.output.2)
        }
        return result
    }

    private static func stringUnits(in node: Any, isVariation: Bool) -> [([String: Any], Bool)] {
        guard let dict = node as? [String: Any] else { return [] }
        var units: [([String: Any], Bool)] = []
        if let unit = dict["stringUnit"] as? [String: Any] {
            units.append((unit, isVariation))
        }
        for (key, child) in dict where key != "stringUnit" {
            units += stringUnits(in: child, isVariation: isVariation || key == "variations")
        }
        return units
    }

    @Test func specifierParsing() {
        #expect(Self.specifiers(in: "%lld of %lld items: %@") == [1: "lld", 2: "lld", 3: "@"])
        #expect(Self.specifiers(in: "%2$lld 件中 %1$lld 件: %3$@") == [1: "lld", 2: "lld", 3: "@"])
        #expect(Self.specifiers(in: "%2$@ then %1$lld") == [1: "lld", 2: "@"])
        #expect(Self.specifiers(in: "%lld%% ease") == [1: "lld"])
        #expect(Self.specifiers(in: "%@ then %@") != [1: "lld", 2: "@"])
    }
}
