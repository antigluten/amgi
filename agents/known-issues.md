# Known issues

Behaviour that looks like a bug in the code you are touching, and is not.

## Engine

- **Deck tree with counts fails on a fresh sync.** Pass `now=0` to skip counts
  and fetch per-deck counts separately.
- **`SyncCollection` returns `FULL_DOWNLOAD` for an empty local collection.**
  Act on it — trigger the download — rather than reporting "already complete".
- **Apple's Compression framework has no zstd.** Rust handles zstd internally;
  no Swift-side compression is needed.

## Toolchain

- **SourceKit reports errors that do not exist.** Trust `build_sim` /
  `BuildProject` over the editor.
- **`libcxxshim.modulemap will be ignored`, three times per build.** One each
  for `ReaderFeature`, `RootFeature` and `AmgiApp` — the Cxx chain — and six if
  you build two architectures. swift-frontend warns about its own argument: C++
  interop appends `-fmodule-map-file=…/libcxxshim.modulemap`, then CAS-backed
  caching drops every `-fmodule-map-file` and warns per dropped file. Cosmetic;
  the C++ still compiles, because the modulemap reaches the build through the
  dependency scanner. Not silenceable — the diagnostic has no group, and the one
  lever (`COMPILATION_CACHE_ENABLE_CACHING: NO`) cannot be scoped to those
  targets and costs the whole caching win. Keep that setting enabled in
  `AmgiApp/Project.swift`.
- **`CODE_SIGNING_ALLOWED=NO` breaks a keychain test.** See
  `agents/build-and-verify.md`.
- **A missing resource bundle crashes at the first string lookup.** Tuist's
  `Bundle.module` for a static framework ends in `fatalError`, not an English
  fallback. A new extension or host that links a module with a catalog must
  also embed that module's `<Package>_<Module>.bundle`.
