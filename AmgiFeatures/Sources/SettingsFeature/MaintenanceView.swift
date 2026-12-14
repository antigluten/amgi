//
//  MaintenanceView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

import AppCore
import SwiftUI
import Theme

struct MaintenanceView: View {
    @State private var model = MaintenanceModel()
    @State private var showResetConfirm = false
    @State private var resetProfileID: String?

    @Environment(\.palette) private var palette

    var body: some View {
        SettingsPage {
            SettingsSectionHeader(title: L("Collection"))
            SettingsGroup {
                SettingsButtonRow(
                    title: L("Check Database"),
                    systemImage: "stethoscope",
                    tone: .info,
                    isBusy: model.isChecking
                ) {
                    Task { await model.checkDatabase() }
                }
                .disabled(model.isChecking || model.isResetting)
            }
            SettingsFootnote(L("Verifies the integrity of your local Anki collection."))

            SettingsSectionHeader(title: L("Danger Zone"))
            SettingsGroup {
                SettingsButtonRow(
                    title: L("Reset Everything…"),
                    systemImage: "trash",
                    tone: .danger,
                    isDestructive: true
                ) {
                    resetProfileID = AccountStore.shared.selectedID
                    showResetConfirm = true
                }
                .disabled(model.isChecking || model.isResetting)
            }
            SettingsFootnote(L("Deletes this profile's collection and credentials. You will need to sync or re-import after."))

            if !model.statusMessage.isEmpty {
                SettingsSectionHeader(title: L("Status"))
                SettingsGroup {
                    Text(model.statusMessage)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, AmgiSpacing.lg)
                        .padding(.vertical, AmgiSpacing.md)
                }
            }
        }
        .navigationTitle(L("Maintenance"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            L("Reset Everything?"),
            isPresented: $showResetConfirm,
            titleVisibility: .visible,
            presenting: resetProfileID
        ) { profileID in
            Button(L("Reset"), role: .destructive) { Task { await model.resetEverything(for: profileID) } }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("This deletes the active profile's collection database, media, and stored credentials. Other profiles are unaffected. The action cannot be undone.", bundle: .module)
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    NavigationStack {
        MaintenanceView()
    }
}
#endif
