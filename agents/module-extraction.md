# Extracting a module

Move dependencies before their consumers. For example, the phone and watch share `ReviewCore` types.
`ReviewCore` moved first. `ReviewFeature` moved before `DecksFeature` because `DecksFeature` presents `ReviewView`.

Use `package` for screen APIs within `AmgiFeatures`.
Use `public` for APIs that hosts call, including those in `IntentsFeature`.

## Checks for each move

1. Update `allowances` in `DesignConformanceTests` with the exact path, rule, count and reason.
   See `AmgiUI/AGENTS.md` for source roots and `UI/` keys.
2. Update catalog paths in `LocalizationCatalogTests`.
3. Check that the host still includes the resources.
4. For tests that use `@testable import AmgiApp` and reference moved types, add `@testable import <NewModule>`.
5. Import each module that defines a member the file uses.
   Libraries enable `MemberImportVisibility`. The app target does not.
   For example, a moved file may need `import SwiftUI` or `import UniformTypeIdentifiers`.
6. Search for free functions as well as types.
7. Pass actions from the composition root as callbacks. `RootFeature` uses this pattern for `switchProfile(to:)`.
8. Register new test targets in `AmgiApp/Workspace.swift`.
9. Run the local architecture check in `agents/build-and-verify.md`.
10. Regenerate the workspace.
11. Run `xcodebuild clean build` as the build guide specifies.
12. For changes to `WatchFeature` or shared watch code, run the separate watch build.

## Compiler settings and build time

Library targets use stricter compiler settings and support independent previews.
Keep the app’s C++ settings after a move. Xcode adds each package’s include directory to the app’s `-Xcc` arguments.
Clang scans `hoshidicts/include/module.modulemap` regardless of source imports.
Clean builds failed in both experiments:

- Removal of all C++ settings
- Removal of only the duplicate setting in `OTHER_SWIFT_FLAGS`

The following measurements apply to earlier changes, not to all module moves:

- Removing the `ReviewFeature → ReaderFeature` dependency reduced the cached clean build time from 110.0 to 80.5 seconds (26.9%).
  All three paired runs showed a reduction. The ranges did not overlap. Incremental build time did not change.
- The third `AmgiFeatures` split reduced incremental build time by 1.7 seconds (8.7%).
  Clean build time did not change. This result did not justify a separate schedule for the remaining moves.

Do not assume that a module move reduces build time.
For changes to C++ dependencies, compare paired runs with fresh DerivedData for each run.

## Extensions

Keep `@main` in the hosts for `WidgetFeature` and `WatchFeature`.
`WatchApp.init` also opens the watch collection.
The iOS target excludes `Sources/Widgets` and `Sources/Watch`. The iOS scheme skips `AmgiWatchApp`.

Moving `AmgiWidget`, its intent and its provider into a package prevented native WidgetKit previews.
Restoring those previews requires reversing the move. See `agents/build-and-verify.md` for the alternative.

## Reader boundaries

`ReaderBookDetailView.swift` selects between two readers with separate preferences:

- EPUB: `reader_typo_*`
- Anki notes: `reader_pref_*`

Combining these preferences requires a product decision, not a refactor.
`Theme` and `ReaderThemeColor` intentionally use separate hex conversion code.
Check the rule and count in `DesignConformanceTests` before changing either implementation.
