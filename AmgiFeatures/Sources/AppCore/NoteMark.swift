import Foundation
public import SwiftUI

public enum NoteMark {
    public static let tag = "marked"

    public static func isMarked(tags: String) -> Bool {
        tags.split(separator: " ").contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    public static func rowBackground(tags: String, isSelected: Bool, scheme: ColorScheme) -> Color? {
        guard !isSelected, isMarked(tags: tags) else { return nil }
        return rgb(scheme == .dark ? 0xA855F7 : 0x6366F1).opacity(0.16)
    }

    private static func rgb(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
