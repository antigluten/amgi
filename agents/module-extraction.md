# Extracting a module

Extract dependencies before consumers. `DecksFeature` presents `ReviewView`,
so Review moved first. `ReviewCore` came before both because the phone and
watch needed the same types. Keep screen APIs `package` within `AmgiFeatures`
and expose host-facing APIs, including those of `IntentsFeature`, as `public`.

## Budget for these five

Every lift hit at least two.

1. **Move checks with the files.** Update `DesignConformanceTests` entries in
   `allowances` by exact path, rule and count, with a reason. See `AmgiUI/AGENTS.md`
   for scanned roots and `UI/` keys. Update moved catalog paths in
   `LocalizationCatalogTests` and verify the host still bundles the resources.
2. **`@testable import AmgiApp` tests** that reach moved types need a second
   `@testable import <NewModule>`.
3. **`MemberImportVisibility`** is on in the packages and off in the app target.
   A file that borrowed a transitive `import SwiftUI` or
   `import UniformTypeIdentifiers` spells it out once it moves.
4. **Scan for free functions, not just types.** Pass composition-root actions
   as callbacks, as `RootFeature` does for `switchProfile(to:)`.
5. **Check the graph, then build clean.** Register new test targets in
   `AmgiApp/Workspace.swift`. Run the local architecture check, regenerate and
   verify with `xcodebuild clean build`. Include the separate watch build for
   `WatchFeature` or shared watch changes. See `agents/build-and-verify.md`.

## What the lifts actually bought

A package target compiles under the package's stricter settings, and its
previews render independently. That is the reliable payoff.

The payoff that did **not** materialise, twice: moving code out of the app
target does not let the app drop its Cxx settings, because Xcode puts every
package's include dir on the app's `-Xcc` line and the Clang scanner walks
`hoshidicts/include/module.modulemap` regardless of what any source imports.
Both "drop all Cxx settings" and "keep all but the `OTHER_SWIFT_FLAGS` copy"
were tried against clean builds and both fail.

Measured levers, for calibration:

- Breaking the `ReviewFeature → ReaderFeature` edge: cached clean build 110.0s → 80.5s
  (−26.9%, 3/3 paired runs, non-overlapping ranges). Incremental unchanged.
- The `AmgiFeatures` phase-3 split: incremental rebuild −1.7s (−8.7%), clean
  build unchanged. Not enough to schedule; the remaining features moved
  opportunistically instead.

So: expect a boundary and stricter settings. Expect a build-time win only from
breaking a Cxx edge, and measure it paired, with cold DerivedData per arm.

## Extensions

`WidgetFeature` and `WatchFeature` leave `@main` in their respective hosts.
`WatchApp.init` also opens the watch collection. The iOS target excludes
`Sources/Widgets` and `Sources/Watch`, and the iOS scheme skips `AmgiWatchApp`.

Moving `AmgiWidget`, its intent and its provider into a package cost the real
WidgetKit previews; see `agents/build-and-verify.md`. Getting them back means
undoing that extraction.

## Two questions already settled

The "three duplicate reader preference systems" are two live readers with
separate namespaces (EPUB `reader_typo_*`, Anki-note `reader_pref_*`, branched
in `ReaderBookDetailView.swift`). Converging them is a product decision, not a
refactor.

The `Theme` / `ReaderThemeColor` hex duplication is deliberate. Check the
current rule and count in `DesignConformanceTests` before changing either.
