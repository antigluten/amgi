//
//  AppearanceSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

import SwiftUI
import AppCore
import Theme
import UI
import Sharing

struct AppearanceSettingsView: View {
    @Bindable var manager: ThemeManager
    @Shared(.appStorage(AppearancePreferences.Keys.appFont))
    private var appFontRaw: String = AppFont.system.rawValue

    var body: some View {
        SettingsPage {
            SettingsSectionHeader(title: L("Theme"))
            themePickerRow

            #if os(iOS)
            SettingsSectionHeader(title: L("App Icon"))
            AppIconPicker()
            #endif

            SettingsSectionHeader(title: L("Appearance"))
            SettingsGroup {
                Picker(L("Appearance"), selection: $manager.appearance) {
                    Text("System", bundle: .module).tag(Appearance.system)
                    Text("Light", bundle: .module).tag(Appearance.light)
                    Text("Dark", bundle: .module).tag(Appearance.dark)
                }
                .pickerStyle(.segmented)
                .padding(AmgiSpacing.md)
            }

            SettingsSectionHeader(title: L("App Font"))
            SettingsGroup {
                SettingsPickerRow(
                    title: L("Font"),
                    systemImage: "textformat",
                    tone: .accent,
                    selection: Binding($appFontRaw)
                ) {
                    Text("System", bundle: .module).tag(AppFont.system.rawValue)
                    Text("Serif", bundle: .module).tag(AppFont.serif.rawValue)
                }
            }
            SettingsFootnote(L("Changes the font used throughout the app. Card-template content and hero numbers stay in their own typeface."))

            SettingsSectionHeader(title: L("Preview"))
            PreviewCard()
                .padding(.horizontal, AmgiSpacing.lg)
        }
        .navigationTitle(L("Appearance"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Theme cards draw their own selected/unselected frame, so they sit
    /// directly on the page — nesting them in a `SettingsGroup` would put a
    /// second border around every card.
    @ViewBuilder
    private var themePickerRow: some View {
        let themes = ThemeRegistry.shared.allThemes()
        VStack(spacing: AmgiSpacing.md) {
            ForEach(themes, id: \.id) { data in
                let id = ThemeID(rawValue: data.id)
                ThemeCard(
                    themeID: id,
                    label: data.displayName,
                    isSelected: manager.themeID == id
                ) {
                    manager.themeID = id
                }
            }
        }
        .padding(.horizontal, AmgiSpacing.lg)
    }
}

private struct ThemeCard: View {
    let themeID: ThemeID
    let label: String
    let isSelected: Bool
    let onTap: () -> Void

    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let preview = ThemeRegistry.shared.palette(id: themeID, scheme: systemScheme)
        Button(action: onTap) {
            HStack(spacing: AmgiSpacing.md) {
                VStack(spacing: 4) {
                    bar(color: preview.background)
                    bar(color: preview.surface)
                    bar(color: preview.accent)
                }
                .padding(AmgiSpacing.sm)
                .background(preview.surface, in: RoundedRectangle(cornerRadius: AmgiRadius.small))
                .frame(width: 80)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                }
                Text(label).bold()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(AmgiSpacing.md)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: AmgiRadius.inset)
                    .stroke(isSelected ? preview.accent : preview.border, lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.pressScale)
    }
}

private extension ThemeCard {
    func bar(color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(color).frame(height: 10)
    }
}

private struct PreviewCard: View {
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text("Preview", bundle: .module)
                .amgiFont(.cardTitle)
                .foregroundStyle(palette.textPrimary)
            Text("Body text in the active palette.", bundle: .module)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)

            HStack(spacing: AmgiSpacing.sm) {
                badge(L("Positive"), color: palette.positive)
                badge(L("Warning"), color: palette.warning)
                badge(L("Danger"), color: palette.danger)
            }

            Button(L("Primary action")) {}
                .buttonStyle(AmgiPrimaryButtonStyle())
        }
        .padding(AmgiSpacing.lg)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: AmgiRadius.inset))
    }
}

private extension PreviewCard {
    func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .amgiFont(.captionBold)
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
    }
}

#if DEBUG

#Preview("Vivid Light") {
    NavigationStack { AppearanceSettingsView(manager: ThemeManager(defaults: UserDefaults(suiteName: "preview-vivid-light")!)) }
        .environment(\.palette, ThemeRegistry.shared.palette(id: .vivid, scheme: .light))
        .preferredColorScheme(.light)
}

#Preview("Muted Dark") {
    NavigationStack { AppearanceSettingsView(manager: ThemeManager(defaults: UserDefaults(suiteName: "preview-muted-dark")!)) }
        .environment(\.palette, ThemeRegistry.shared.palette(id: .muted, scheme: .dark))
        .preferredColorScheme(.dark)
}
#endif
