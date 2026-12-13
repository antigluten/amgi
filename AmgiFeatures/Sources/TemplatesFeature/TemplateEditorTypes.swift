//
//  TemplateEditorTypes.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import AnkiKit
import Foundation
import Theme

/// Sheet payload identifying which notetype/template the editor should open.
struct TemplateEditorTarget: Identifiable {
    let id: NotetypeID
    let initialTemplateIndex: Int
}

/// Where the editor was launched from. Affects toolbar copy and whether the
/// user can pick a different card template inside the editor.
package enum TemplateEditorMode {
    case manager
    case currentCard

    var title: String {
        L("Edit template")
    }

    var allowsTemplateSelection: Bool {
        switch self {
        case .manager:
            return true
        case .currentCard:
            return false
        }
    }
}

/// Segmented-picker selection inside `TemplateEditorView`.
enum TemplateEditorTab: CaseIterable {
    case front
    case back
    case css
    case preview

    var label: String {
        switch self {
        case .front:
            return L("Front template")
        case .back:
            return L("Back template")
        case .css:
            return "CSS"
        case .preview:
            return L("Preview")
        }
    }
}
