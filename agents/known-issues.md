# Known issues

Check the exact symptom before treating a failure as a known issue.

## Engine

- **Missing counts after sync.** `DecksService.fetchTree` requests the counted
  tree and propagates errors. On error, `fetchAll` uses `.deckNames`.
  This request supplies names, not counts. `countsForDeck` calls `.deckCounts(for:)`,
  which repeats the same counted `getDeckTree` RPC and searches the tree.
  The service returns `.zero` on error or a missing deck. Zero does not prove
  that nothing is due.
  For a structure-only probe, use `.deckTree(at: Date(timeIntervalSince1970: 0))`
  (`now=0`). Do not retry the request for each deck. See `DecksRequests.swift`.
- **Empty local collection.** `SyncService.sync` handles `FULL_DOWNLOAD` by
  downloading and checking the database. Preserve the separate confirmation
  paths for `FULL_SYNC` and `FULL_UPLOAD`. An unknown state is an error.
- **zstd.** The Rust engine handles compression. Do not add compression to the Swift bridge.

## Toolchain

- **SourceKit reports errors that do not exist.** Trust `build_sim` /
  `BuildProject` over the editor.
- **`libcxxshim.modulemap will be ignored`.** This C++ interop warning alone
  is cosmetic. Keep `COMPILATION_CACHE_ENABLE_CACHING` enabled in
  `Tuist/ProjectDescriptionHelpers/AmgiModule+Project.swift`. An error that
  `CHoshiDicts` requires `cplusplus` is different.
  Check the C++ dependency chain in `AmgiFeatures/AGENTS.md`.
  Check the flags for the app and hosted tests in `AmgiApp/Project.swift`.
- **`CODE_SIGNING_ALLOWED=NO` breaks a keychain test.** See
  `agents/build-and-verify.md`.
- **A missing resource bundle crashes at the first string lookup.** Tuist's
  `Bundle.module` for a static framework ends in `fatalError`, not an English
  fallback. A new extension or host that links a module with a catalog must
  also embed its generated resource bundle. Check target resources, generated
  accessors and the built host before changing localization keys.
