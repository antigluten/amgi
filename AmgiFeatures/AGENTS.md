# AmgiFeatures

`AmgiFeatures/Project.swift` declares the screen modules and the shared modules that support them.
No module here depends on the app target. Shared modules must not depend on a `*Feature` module.

## Names

- Use `Anki*` for modules that derive from the upstream engine.
- Use a noun without a suffix for a shared module. Examples include `Theme`, `UI`, `Reader` and `ReviewCore`.
- Use the `Feature` suffix for screen modules, including the widget and watch modules. Example: `SyncFeature`.
- Keep the name `StatsCharts` distinct from Apple's `Charts` module.

## Shared modules

| Module | Responsibilities | Constraints |
|---|---|---|
| `AppCore` | Preferences, `AccountStore`, App Group keys, `WidgetSnapshotStore`, `StreakCalculator`, `CardFlag` | `AnkiKit`, `Theme` and `Sharing` are valid dependencies. Do not link `AnkiClients` or the Rust engine to the widget. |
| `AppShared` | `CollectionStore`, `CollectionLifecycle`, `CollectionTransition`, shared iOS views and widget updates | Do not add this module to watchOS targets. It imports UIKit and WidgetKit. |
| `ReviewCore` | `ReviewSession`, `TemplateRenderOverrides` | Support watchOS. SwiftUI is available. Do not import `AppShared` or `UI`. Guard UIKit with `#if canImport(UIKit)`. |
| `StatsCharts` | Charts and heatmaps that use `GraphsSnapshot` | The watch target compiles every file, including views that the watch does not display. |

## Collection access on iOS

For work that belongs to a profile:

1. Use `CollectionLifecycle.shared` as `lifecycle`.
2. Capture the token from `CollectionLifecycle.shared.current`. The token identifies the profile and generation.
3. If the token is `nil`, do not start the operation.
4. If a switch must wait for this operation, call `lifecycle.beginAccess(token)`. Stop if it returns `false`.
5. After successful admission, register `defer { lifecycle.endAccess() }` in the scope that covers the operation.
6. After each suspension, compare the token with `lifecycle.current` before publishing results. Discard stale results.

Use the injected `SyncCoordinator` for interactive sync and Shortcuts.
`SyncIntentRunner` calls `runShortcut()`. Both paths use `beginSync` and `endSync`.
A direct `syncClient.sync()` call from a screen or intent bypasses this control.
Cancellation does not stop an RPC immediately. Block new sync operations until the RPC and abort operation finish.

### Profile switches and resets

Use `CollectionTransition` for profile switches, resets and startup recovery.
Preserve this sequence:

1. Block new operations.
2. Revoke widget ownership. Stop if this fails.
3. Await `drain()` to cancel sync and wait for active operations.
4. Await `cancelAndWait()` on the sync coordinator when available.
5. Check that the original profile remains selected. Check that the target profile still exists. Stop if either condition fails.
6. Close the collection if it is open. Stop if the close fails.

For a switch, open the target before changing the selection.
If the target fails to open, reopen the previous collection.
If both attempts fail, keep the collection unavailable.
Use `presentationID` for the identity of `RootView` content, not the profile ID alone.

For a reset, use only the profile ID that the user approved.

1. Mark the collection unavailable before removing files.
2. Check the selected profile again after the close.
3. Remove only that profile’s collection files. If removal fails, preserve credentials and Spotlight data.
4. After successful removal, reset Spotlight for that profile.
5. Remove the profile’s credentials.

Report file or credential removal errors. Permit a retry without a second close.
Test these failures with `CollectionTransitionTests`.

### Profile data

- `CollectionStore`: Use the profile and generation for cached trees and pending fetches.
  Apply changes with `apply(_:)`. Invalidate the cache on transitions.
- `ReaderProgressCoordinator`: Scope progress and pending pushes by profile ID and creation time.
  Retry only for the original profile. An older successful push must not clear a newer pending save.
- `AppShared/WriteWidgetSnapshot.swift`: Use `WidgetSnapshotStore` for snapshot updates.
  Require the active owner UUID for reads, writes and removal, even when deck IDs match.
  Treat missing or stale ownership as an unavailable snapshot.
- `WordSpotlightController`: Keep the separate switch and reset hooks for schedules and reminders.

## Feature dependencies

Put reusable operations in shared modules. Check direct dependencies in `Project.swift`, not only imports.
The following list omits the `Feature` suffix:

- `Decks → Browse, Review`
- `Review → Browse, Templates`
- `Reader → Browse`
- `Settings → Browse, Review, Sync, Templates`
- `Intents → Sync`
- `Root → Decks, Reader, Review, Settings, Stats, Sync`

`RootFeature` supplies reader views through `AppShared` environment keys.
Use `lookupPopup` for Review. Use `dictionarySettings` for Settings.
`ReviewFeature` depends on the Swift module `Reader`, not `ReaderFeature`.

## C++ dependencies

The production path is `AmgiApp → RootFeature → ReaderFeature → ReaderDictionary → CHoshiDicts`.
Keep `cxx: true` on both feature targets in this path.
Prefer dependency injection to new C++ dependencies.
Otherwise, Clang can report “module 'CHoshiDicts' requires feature 'cplusplus'”.
Check graph changes with a clean build.

## Visibility

Use `package` for APIs that modules share within `AmgiFeatures`.
Use `public` for APIs that hosts call:

- App: `RootFeature` and `IntentsFeature`
- Widget: `WidgetFeature`
- Watch: `WatchFeature` and shared modules that the watch host uses

## Localization

Put feature text in `Resources/Localizable.xcstrings`.
See `AmgiApp/AGENTS.md` for App Intents, Siri phrases and host resources.

- Use `L("…")` from `Theme` for a `String`. Use `Text("…", bundle: .module)` for a view.
- `L` uses `#bundle` to find the caller’s catalog.
  `AmgiModule.target` sets `SWIFT_MODULE_RESOURCE_BUNDLE_AVAILABLE` and `SWIFT_EMIT_LOC_STRINGS` for each target with resources.
- Let the compiler generate keys from literals. Do not create keys manually.
  `"\(int)"` produces `%lld`. `"\(string)"` produces `%@`. A literal without interpolation retains a bare `%`.
- Pass a literal instead of a `String` variable. The compiler extracts only literals.
  `Text(someString)` does not search the catalog.
- Use one key per sentence. Never join translated fragments.
- Supply English source text and translations for `zh-Hans`, `zh-Hant`, `ja` and `ko`.
  Preserve format specifiers. Preserve shortcut placeholders in every `stringSet` phrase.
- `LocalizationCatalogTests` requires 20 specific catalog paths. Update the expected paths when you move a catalog.

## Module responsibilities

- `ReaderFeature` contains the readers, the Study landing screen and the lookup interface.
  `ReaderBookDetailView.swift` selects the reader. Keep EPUB preferences (`reader_typo_*`) separate from Anki-note preferences (`reader_pref_*`).
- `BrowseFeature` contains browsing, note editing, batch tagging, tag management and the image occlusion editor.
- `WidgetFeature` depends only on `AppCore` and `Theme`. Read data from the App Group, not the engine.
- `WatchFeature` and its shared dependencies must support watchOS.
  Build `AmgiWatchApp` separately after changes. See `agents/build-and-verify.md`.
- `IntentsFeature` contains `StudyDeckIntent`, `SyncCollectionIntent`, `DueCountIntent` and their entities.
  Keep `AppShortcutsProvider` in the app target. See `AmgiApp/AGENTS.md`.
- `RootFeature` contains `RootView`, the tab bar, `AmgiRoot.bootstrap()`, `openCollection` and `switchProfile`.
  The composition root supplies `onSwitchProfile` to `DeckListView.init` and `SettingsView.init`.

## AnkiBackend

An import for `backendOffload` does not permit raw RPC dispatch. Use a client or service.
`RootFeature` initializes the backend. Maintenance supplies the close operation to `CollectionTransition`.
`WatchReviewView` reads the watch media folder from its own backend.
