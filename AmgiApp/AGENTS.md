# AmgiApp

Edit Tuist inputs, not the generated `.pbxproj` or schemes. `AmgiApp/Project.swift`
declares hosts, hosted tests and the watch scheme. `AmgiApp/Workspace.swift`
owns the cross-project `AmgiApp` scheme. Add each test target to the owning
`Project.swift` **and** the matching `testGroups` entry in `Workspace.swift`.
Keep `AmgiAppUITests`, `AppSharedTests` and `SettingsFeatureTests` nonparallel. See
`agents/build-and-verify.md` for generation and test discovery.

## Targets

- **AmgiApp** (iOS) — links `RootFeature` and `IntentsFeature`, the WidgetKit
  SDK and the embedded `AmgiWidget`. Keep `AmgiRoot.bootstrap()` in the app
  initializer, before `RootView` resolves dependencies.
- **AmgiWidget** — `WidgetFeature`, WidgetKit and SwiftUI. Read deck snapshots
  via `WidgetSnapshotStore` and Word Spotlight schedules via `WordSpotlightStore`.
  Keep app-group entitlements aligned; the widget does not open the collection.
- **AmgiWatchApp** — `WatchApp.init` opens a separate default-scope collection
  before `WatchFeature` resolves dependencies. Build it separately after changes
  to `Sources/Watch`, `WatchFeature`, shared watch products or target wiring.

Keep `Sources/Watch` and `Sources/Widgets` excluded from the iOS app source glob.

## Rules

- **Use directory source globs under `Sources/`.** Put shared code in a module
  like `ReviewCore`. Compiling one file into two hosts creates distinct types.
- **`AppShortcutsProvider` belongs to the app target.** Moving `AmgiShortcuts.swift`
  into `IntentsFeature` left `autoShortcuts` empty despite successful intent
  extraction. Keep the launch-time shortcut parameter refresh in `AmgiAppApp.swift`.
- **Resolve intent dependencies inside a runner.** `SyncIntentRunner` calls
  the injected `SyncCoordinator.runShortcut()` so headless and interactive
  sync share the lifecycle gate. See `AmgiFeatures/AGENTS.md`.
- **Keep catalogs with their host.** Intent titles and dialogs, Siri phrases
  and Info.plist strings belong in `AmgiApp/Resources`. Widget configuration
  strings and watch host strings belong in their respective bundles. In
  `AppShortcuts.xcstrings`, preserve placeholders such as `${applicationName}`
  in every translated `stringSet` phrase. Run `LocalizationCatalogTests`.
- **`LM_SKIP_METADATA_EXTRACTION` stays off.** Setting it stops Xcode scheduling
  `ExtractAppIntentsMetadata` at all, so the app ships no `Metadata.appintents`
  and nothing in `IntentsFeature` reaches Shortcuts. The price of leaving it off
  is a launch-time "Failed to instantiate type …" line for the widget intent the
  app does not link.
- **Preserve linker and C++ settings.** The app and watch force-load
  `AnkiClients` for live dependency conformances. Keep `cxxSettings` on the app
  and `AmgiAppTests`, including the Swift scanner flag for `CHoshiDicts`.
