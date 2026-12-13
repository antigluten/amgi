//
//  SyncSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

import SwiftUI
import Theme
import AppCore
import AnkiSync
import Sharing
import SyncFeature

struct SyncSettingsView: View {
    @Shared(.syncMode) private var syncMode
    @State private var endpoint: String?
    @State private var username: String?
    @State private var isLoggedIn = false
    @State private var showServerSetup = false
    @State private var showLogin = false
    @State private var showDisableConfirm = false
    @State private var showLogoutConfirm = false

    @Environment(\.palette) private var palette

    var body: some View {
        SettingsPage {
            if let endpoint {
                configuredSections(endpoint: endpoint)
            } else {
                disabledSection
            }
        }
        .navigationTitle(L("Sync Server"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showServerSetup) {
            ServerSetupView(onSave: refreshAccount)
        }
        .syncLoginSheet(isPresented: $showLogin, onSuccess: refreshAccount)
        .onAppear(perform: refreshAccount)
        .confirmationDialog(
            L("Disable Sync?"),
            isPresented: $showDisableConfirm,
            titleVisibility: .visible
        ) {
            Button(L("Disable"), role: .destructive) { disableSync() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("Removes the server, credentials, and switches the app to local-only mode.", bundle: .module)
        }
    }

    // MARK: - Configured

    @ViewBuilder
    private func configuredSections(endpoint: String) -> some View {
        SettingsSectionHeader(title: L("Server"))
        SettingsGroup {
            SettingsValueRow(
                title: "URL",
                value: endpoint,
                systemImage: "link",
                tone: .info,
                truncation: .middle
            )
        }

        SettingsSectionHeader(title: L("Account"))
        SettingsGroup {
            if isLoggedIn {
                if let username, !username.isEmpty {
                    SettingsValueRow(
                        title: L("Username"),
                        value: username,
                        systemImage: "person.crop.circle",
                        tone: .accent
                    )
                    SettingsSeparator()
                }
                SettingsValueRow(
                    title: L("Credentials"),
                    value: L("Stored"),
                    systemImage: "key",
                    tone: .neutral
                )
            } else {
                SettingsButtonRow(
                    title: L("Sign In"),
                    systemImage: "person.crop.circle",
                    tone: .accent
                ) {
                    showLogin = true
                }
            }
        }

        SettingsSectionHeader(title: L("Actions"))
        SettingsGroup {
            SettingsButtonRow(
                title: L("Change Server…"),
                systemImage: "arrow.triangle.2.circlepath",
                tone: .info
            ) {
                showServerSetup = true
            }
            if isLoggedIn {
                SettingsSeparator()
                SettingsButtonRow(
                    title: L("Log Out…"),
                    systemImage: "rectangle.portrait.and.arrow.right",
                    tone: .danger,
                    isDestructive: true
                ) {
                    showLogoutConfirm = true
                }
                .confirmationDialog(
                    L("Log out?"),
                    isPresented: $showLogoutConfirm,
                    titleVisibility: .visible
                ) {
                    Button(L("Log Out"), role: .destructive) { logout() }
                    Button(L("Cancel"), role: .cancel) {}
                } message: {
                    Text("Removes the stored credentials for this server. Your local collection is unaffected; you can sign in again at any time.", bundle: .module)
                }
            }
        }

        SettingsGroup {
            SettingsButtonRow(
                title: L("Disable Sync (Local Only)…"),
                systemImage: "iphone.slash",
                tone: .danger,
                isDestructive: true
            ) {
                showDisableConfirm = true
            }
        }
        .padding(.top, AmgiSpacing.lg)
        SettingsFootnote(L("Stops syncing. Your local collection is unaffected."))
    }

    // MARK: - Not configured

    @ViewBuilder
    private var disabledSection: some View {
        SettingsGroup {
            SettingsValueRow(
                title: L("Sync"),
                value: L("Disabled"),
                systemImage: "iphone",
                tone: .neutral
            )
            SettingsSeparator()
            SettingsButtonRow(
                title: L("Set Up Server…"),
                systemImage: "arrow.triangle.2.circlepath",
                tone: .accent
            ) {
                showServerSetup = true
            }
        }
        .padding(.top, AmgiSpacing.lg)
        SettingsFootnote(KeychainHelper.migrationNotice ?? L("Amgi works offline. To sync across devices, add a compatible server you’re authorized to use."))
    }
}

private extension SyncSettingsView {
    func refreshAccount() {
        endpoint = KeychainHelper.loadEndpoint()
        username = KeychainHelper.loadUsername()
        isLoggedIn = KeychainHelper.loadHostKey()?.isEmpty == false
    }

    func logout() {
        KeychainHelper.deleteHostKey()
        KeychainHelper.deleteUsername()
        KeychainHelper.deleteCurrentEndpoint()
        refreshAccount()
    }

    func disableSync() {
        KeychainHelper.deleteEndpoint()
        logout()
        $syncMode.withLock { $0 = .local }
    }
}

private struct ServerSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Shared(.syncMode) private var syncMode
    @State private var url: String = KeychainHelper.loadEndpoint() ?? ""
    @State private var endpointError: String?
    let onSave: () -> Void

    var body: some View {
        NavigationStack {
            SettingsPage {
                SettingsSectionHeader(title: L("Sync Server URL"))
                SettingsGroup {
                    TextField(
                        L("Sync server URL"),
                        text: $url,
                        // Explicit prompt: the default placeholder picks up
                        // the tint and renders accent-blue inside the group.
                        prompt: Text("https://sync.example.com", bundle: .module)
                            .foregroundStyle(palette.textTertiary)
                    )
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                        .labelsHidden()
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .padding(.horizontal, AmgiSpacing.lg)
                        .padding(.vertical, AmgiSpacing.md)
                        .frame(minHeight: 44)
                }
                SettingsFootnote(endpointError ?? L("Enter the URL of your Anki-compatible sync server."))

                SettingsGroup {
                    SettingsButtonRow(
                        title: L("Save"),
                        systemImage: "checkmark",
                        tone: .accent,
                        action: save
                    )
                    .disabled(trimmed.isEmpty)
                }
                .padding(.top, AmgiSpacing.lg)
            }
            .navigationTitle(L("Sync Server"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
            }
        }
    }

    private var trimmed: String {
        url.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension ServerSetupView {
    func save() {
        do {
            let normalized = try SyncEndpoint.normalized(trimmed)
            try KeychainHelper.saveEndpoint(normalized)
            endpointError = nil
            $syncMode.withLock { $0 = .custom }
            onSave()
            dismiss()
        } catch {
            endpointError = error.localizedDescription
        }
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    NavigationStack { SyncSettingsView() }
}
#endif
