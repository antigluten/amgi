# AmgiFeatures

Every screen the app renders, plus the sinks they share. Nothing here depends on
the app target; the sinks never depend on a `*Feature`.

Targets are declared in `AmgiFeatures/Project.swift`.

## Naming

- `Anki*` — derived from the upstream engine.
- Bare noun — app-owned and reusable, so another module may depend on it
  (`UI`, `Theme`, `Reader`, `StatsCharts`, `AppCore`, `AppShared`, `ReviewCore`).
- `*Feature` — screen-level, suffix not prefix (`SyncFeature` reads "the Sync
  feature"). App extensions and the watch app count as screen-level.

`StatsCharts` avoids the bare name `Charts` because it imports Apple's. A new
feature takes the `*Feature` suffix rather than a bare noun, which keeps the
screen layer visually distinct from the sinks.

## The sinks

| Module | Holds | Hard rule |
|---|---|---|
| `AppCore` | Preferences, `AccountStore`, app-group keys, `WidgetSnapshotStore`, `StreakCalculator`, `CardFlag` | `AnkiKit`, `Theme` and `Sharing` are fine. Keep `AnkiClients` and the Rust engine out of the widget. |
| `AppShared` | `CollectionStore`, `CollectionLifecycle`, `CollectionTransition`, shared iOS UI and widget writing | Keep out of watchOS targets; it imports UIKit and WidgetKit. |
| `ReviewCore` | `ReviewSession`, `TemplateRenderOverrides` | watchOS-clean. SwiftUI is fine; keep out `AppShared` and the `UI` target. Guard UIKit with `#if canImport(UIKit)`. |
| `StatsCharts` | Chart and heatmap views over `GraphsSnapshot` | Compiled for watchOS in its entirety — every file, not only the ones the watch renders. |

## Collection lifecycle (iOS)

- Capture `CollectionLifecycle.shared.current` (profile and generation) for
  profile-bound work. A nil token means admission is closed. For work a switch
  must wait for, guard `beginAccess(token)` and `defer { lifecycle.endAccess() }`.
  Recheck the token after suspension before publishing results.
- Use the injected `SyncCoordinator` for interactive sync and Shortcuts
  (`SyncIntentRunner` → `runShortcut()`). Both share `beginSync`/`endSync`.
  Cancellation is advisory: keep the gate closed until the RPC and abort work
  finish. Calling `syncClient.sync()` directly from a screen or intent bypasses it.
- Route switches, reset and startup recovery through `CollectionTransition`.
  Block new work, revoke widget ownership, drain accesses and sync, then
  await `cancelAndWait()` and revalidate identity before closing. Abort on
  revocation or close failure.
  Commit selection only after the target opens. Reopen the previous collection
  on failure; if rollback also fails, keep the collection unavailable. Keep
  `RootView` keyed to `presentationID`, not just the selected profile ID.
- Reset only the confirmed profile. Mark the collection unavailable before file
  removal; propagate deletion and credential failures. Keep recovery possible
  without closing twice. Exercise failures with `CollectionTransitionTests`.
- Keep `CollectionStore` cached and in-flight trees keyed by profile **and**
  generation. Apply mutation changes with `apply(_:)`; invalidate on transitions.
- `ReaderProgressCoordinator` scopes local progress and pending pushes by profile
  ID and creation time. Retry with the originating scope; a successful older push
  must not clear a newer pending save.
- `AppShared/WriteWidgetSnapshot.swift` writes through `WidgetSnapshotStore`.
  Match the active owner UUID for reads, writes and pruning, even when deck IDs
  repeat. Missing or stale ownership means no snapshot. Keep the separate
  `WordSpotlightController` switch and reset hooks for schedules and reminders.

## Feature dependencies

Route reusable work into a sink. Check direct target edges in `Project.swift`,
not just imports. With the `Feature` suffix omitted:

- `Decks → Browse, Review`; `Review → Browse, Templates`; `Reader → Browse`.
- `Settings → Browse, Review, Sync, Templates`; `Intents → Sync`.
- `Root → Decks, Reader, Review, Settings, Stats, Sync` for composition.

Keep the reader UI injected by `RootFeature` via `AppShared` environment keys:
`lookupPopup` for Review and `dictionarySettings` for Settings. `ReviewFeature`
depends on the Swift `Reader` module, not `ReaderFeature`.

## The Cxx chain

`AmgiApp → RootFeature → ReaderFeature → ReaderDictionary → CHoshiDicts` is the
production dependency path. Keep `cxx: true` on both feature targets. Prefer
injection to spreading C++ interop: Clang dependency scans can otherwise fail
with “module 'CHoshiDicts' requires feature 'cplusplus'”. Verify graph changes
with a clean build.

## Visibility

Use `package` for APIs shared within `AmgiFeatures`. Expose host-facing APIs
as `public`: `RootFeature` and `IntentsFeature` for the app, `WidgetFeature`
for the widget, `WatchFeature` and the relevant shared modules for the watch.

## Localization

Put feature UI text in `Resources/Localizable.xcstrings`. For App Intents,
Siri phrases and host resources see `AmgiApp/AGENTS.md`.

- `L("…")` (from `Theme`) for a `String`; `Text("…", bundle: .module)` for a
  view. `L` finds the caller's catalog through `#bundle`, which needs
  `SWIFT_MODULE_RESOURCE_BUNDLE_AVAILABLE`; `AmgiModule.target` sets it, and
  `SWIFT_EMIT_LOC_STRINGS`, for every target with resources.
- The compiler writes the key: `"\(int)"` is `%lld`, `"\(string)"` is `%@`, and
  a literal with no interpolation keeps a bare `%`. Let a build add keys; don't
  hand-write them.
- Pass a literal, not a `String` variable: only literals are extracted, and
  `Text(someString)` is never looked up.
- One key per sentence. Never join translated fragments.
- Supply English source plus zh-Hans, zh-Hant, ja and ko translations. Preserve
  format specifiers. `LocalizationCatalogTests` requires all 20 specific catalog
  paths, not just a count. Update its expected paths on a move. Preserve shortcut
  placeholders in every `stringSet` phrase; see `AmgiApp/AGENTS.md`.

## Module notes

- `ReaderFeature` — both readers live here (EPUB via `reader_typo_*`, Anki-note
  via `reader_pref_*`, branched at `ReaderBookDetailView.swift`), plus the Study
  landing screen and the lookup UI. Keep the two preference namespaces separate.
- `BrowseFeature` — browse, note authoring, batch tagging, tag management and
  the image-occlusion editor.
- `WidgetFeature` — `AppCore` + `Theme` only. Read the app group, not the engine.
- `WatchFeature` — keep it and every shared watch dependency watchOS-clean.
  Build `AmgiWatchApp` separately after changes; see `agents/build-and-verify.md`.
- `IntentsFeature` — `StudyDeckIntent`, `SyncCollectionIntent`, `DueCountIntent`
  and their entities. The `AppShortcutsProvider` cannot live here; see
  `AmgiApp/AGENTS.md`.
- `RootFeature` — `RootView`, the tab bar, `AmgiRoot.bootstrap()`,
  `openCollection`, `switchProfile`. `DeckListView.init` and `SettingsView.init`
  take `onSwitchProfile` because profile switching is composition-root work.

## Importing AnkiBackend

An import for `backendOffload` is not permission to dispatch raw RPCs. Use the
client or service layer. `RootFeature` bootstraps the backend; maintenance passes
close work into `CollectionTransition`. `WatchReviewView` reads the watch media
folder from its own backend.
