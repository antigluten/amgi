//
//  MediaCheckResultView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 29.04.2026.
//

import SwiftUI
import Theme
import UI
import AnkiClients
import AnkiKit
import Dependencies

struct MediaCheckResultView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var model = MediaCheckModel()
    @State private var showEmptyTrashConfirm = false

    var body: some View {
        Group {
            if model.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.background)
            } else if let result = model.currentResult {
                contentList(result: result)
            } else {
                ContentUnavailableView {
                    Label(L("Media Check Unavailable"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text(model.actionMessage ?? L("Couldn't read the media database."))
                } actions: {
                    Button(L("Try Again")) { Task { await model.runMediaCheck() } }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.background)
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .navigationTitle(L("Media Check"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            Text(model.actionFailed ? "Couldn't update media" : "Media updated", bundle: .module),
            isPresented: $model.showActionAlert
        ) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.actionMessage ?? "")
        }
        .confirmationDialog(
            L("Empty trash?"),
            isPresented: $showEmptyTrashConfirm,
            titleVisibility: .visible
        ) {
            Button(L("Empty Trash"), role: .destructive) {
                Task { await model.emptyTrash() }
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("Permanently deletes the trashed media files. They can't be restored afterwards.", bundle: .module)
        }
        .task { await model.runMediaCheck() }
    }

}

private extension MediaCheckResultView {
    func contentList(result: MediaCheckResult) -> some View {
        List {
            summarySection(result: result)
            if !result.missing.isEmpty { missingSection(result: result) }
            if !result.unused.isEmpty { unusedSection(result: result) }
            if result.haveTrash || !result.unused.isEmpty { trashSection(result: result) }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
    }

    func summarySection(result: MediaCheckResult) -> some View {
        Section {
            Label(
                L("\(result.missing.count) missing files"),
                systemImage: "exclamationmark.triangle"
            )
            .amgiStatusText(result.missing.isEmpty ? .neutral : .danger)
            .listRowBackground(palette.surfaceElevated)

            Label(
                L("\(result.unused.count) unused files"),
                systemImage: "archivebox"
            )
            .amgiStatusText(result.unused.isEmpty ? .neutral : .warning)
            .listRowBackground(palette.surfaceElevated)

            if !result.report.isEmpty {
                DisclosureGroup(L("Full report")) {
                    Text(result.report)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .listRowBackground(palette.surfaceElevated)
            }
        } header: {
            SettingsListHeader(L("Summary"))
        }
    }

    func missingSection(result: MediaCheckResult) -> some View {
        Section {
            ForEach(result.missing.prefix(200), id: \.self) { file in
                Label(file, systemImage: "questionmark.circle")
                    .amgiStatusText(.danger, font: .caption)
                    .listRowBackground(palette.surfaceElevated)
            }
            if result.missing.count > 200 {
                Text("…and \(result.missing.count - 200) more", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .listRowBackground(palette.surfaceElevated)
            }
        } header: {
            SettingsListHeader(L("Missing files"))
        }
    }

    func unusedSection(result: MediaCheckResult) -> some View {
        Section {
            ForEach(result.unused.prefix(200), id: \.self) { file in
                Label(file, systemImage: "tray")
                    .amgiStatusText(.warning, font: .caption)
                    .listRowBackground(palette.surfaceElevated)
            }
            if result.unused.count > 200 {
                Text("…and \(result.unused.count - 200) more", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .listRowBackground(palette.surfaceElevated)
            }
        } header: {
            SettingsListHeader(L("Unused files"))
        }
    }

    func trashSection(result: MediaCheckResult) -> some View {
        Section {
            if !result.unused.isEmpty {
                Button {
                    Task { await model.trashUnused(filenames: result.unused) }
                } label: {
                    if model.isTrashingUnused {
                        HStack {
                            Text("Trash unused files", bundle: .module)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ProgressView()
                        }
                    } else {
                        Label(L("Trash unused files"), systemImage: "trash")
                    }
                }
                .disabled(model.isTrashingUnused)
                .listRowBackground(palette.surfaceElevated)
            }

            if result.haveTrash {
                Button(role: .destructive) {
                    showEmptyTrashConfirm = true
                } label: {
                    if model.isDeletingTrash {
                        HStack {
                            Text("Empty trash", bundle: .module)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ProgressView()
                        }
                    } else {
                        Label(L("Empty trash…"), systemImage: "trash.slash")
                    }
                }
                .disabled(model.isDeletingTrash)
                .listRowBackground(palette.surfaceElevated)

                Button {
                    Task { await model.restoreTrash() }
                } label: {
                    if model.isRestoringTrash {
                        HStack {
                            Text("Restore trash", bundle: .module)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ProgressView()
                        }
                    } else {
                        Label(L("Restore trash"), systemImage: "arrow.uturn.backward")
                    }
                }
                .disabled(model.isRestoringTrash)
                .listRowBackground(palette.surfaceElevated)
            }
        } header: {
            SettingsListHeader(L("Actions"))
        }
    }

}

// MARK: - Preview

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        $0.mediaClient.checkMedia = {
            MediaCheckResult(
                missing: ["audio_こんにちは.mp3", "diagram_42.png"],
                unused: ["old_cover.jpg", "unused_clip.mp3", "stale.png"],
                missingNoteIDs: [],
                report: "2 missing, 3 unused files found.",
                haveTrash: true
            )
        }
    }
    return NavigationStack {
        MediaCheckResultView()
    }
}
#endif
