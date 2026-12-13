//
//  AppIconOption.swift
//  SettingsFeature
//

#if os(iOS)
import Foundation
import Theme

enum AppIconOption: CaseIterable, Identifiable {
    case standard, handwritten, deepTeal, midnight, celadon, persimmon

    var id: Self { self }

    var alternateName: String? {
        self == .standard ? nil : previewName
    }

    var previewName: String {
        switch self {
        case .standard: "Dojang"
        case .handwritten: "Handwritten"
        case .deepTeal: "DeepTeal"
        case .midnight: "Midnight"
        case .celadon: "Celadon"
        case .persimmon: "Persimmon"
        }
    }

    var displayName: String {
        switch self {
        case .standard: L("Dojang")
        case .handwritten: L("Handwritten")
        case .deepTeal: L("Deep Teal")
        case .midnight: L("Midnight")
        case .celadon: L("Celadon")
        case .persimmon: L("Persimmon")
        }
    }

    init(alternateName: String?) {
        self = Self.allCases.first { $0.alternateName == alternateName } ?? .standard
    }
}
#endif
