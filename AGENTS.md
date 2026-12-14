# Amgi

Offline-first, Anki-compatible iOS flashcard client with sync-server support,
plus an EPUB reader with offline dictionary lookup. The Anki engine is the
upstream Rust crate (`anki-upstream/`, AGPL-3.0) compiled into an XCFramework
and called from Swift over C FFI + protobuf.

**Rust owns**: the SQLite collection, sync, FSRS scheduling, card template
rendering, search, import/export.
**Swift owns**: SwiftUI, navigation, charts, keychain, the EPUB reader,
dictionary UI, widgets.

## Where things live

Read the matching guide before editing a module, including its tests or manifest.
Read `agents/code-style.md` before writing, moving or reviewing Swift.

| Path | What | Read first |
|---|---|---|
| `Sources/`, `Tests/`, root `Project.swift` | `AnkiBridge` modules and tests | `Sources/AGENTS.md` |
| `AmgiFeatures/` | Every screen, plus the sinks they share | `AmgiFeatures/AGENTS.md` |
| `AmgiUI/` | `Theme` (palettes, tokens) and `UI` (shared components) | `AmgiUI/AGENTS.md` |
| `AmgiReader/` | Reader domain types, EPUB parsing, the C++ dictionary | `AmgiReader/AGENTS.md` |
| `AmgiApp/` | Tuist project: app, widget and watch targets | `AmgiApp/AGENTS.md` |
| `Tuist/` | Shared project settings and remote dependencies | `Tuist/ProjectDescriptionHelpers/` and `Tuist/Package.swift` |
| `anki-bridge-rs/` | The Rust crate exposing the C ABI | `Sources/AGENTS.md` |
| `Package.swift`, `AmgiReader/Package.swift` | SwiftPM for external consumers; mirror target changes in the corresponding Tuist and SwiftPM manifests | `Sources/AGENTS.md` or `AmgiReader/AGENTS.md` |

`Documentation/` carries the human-facing half: `ARCHITECTURE.md` (layers,
package layout), `RUST_BRIDGE.md` (the C seam and its build pipeline),
`DATA_FLOWS.md` (sync, study, browse, stats, widgets), `BUILDING.md`,
`CODE_STYLE.md` and `FEATURES.md`.

## The layer rule

```
feature code → AnkiClients → AnkiServices → AnkiProtoBridge → AnkiBackend → Rust
```

This is the preferred RPC path, not the full target graph. Use an `AnkiClients`
client first, then an `AnkiServices` facade if no client wraps the call. Keep
blocking FFI off the main actor with `backendOffload`. Leave backend lifetime
and collection open/close to the composition roots and transition code.

For profile, sync, reset, reader progress or widget changes, read the collection
lifecycle rules in `AmgiFeatures/AGENTS.md` even when editing another module.

## Verify locally

Read `agents/build-and-verify.md` before generation, local architecture checks,
builds, tests or previews.
Use XcodeBuildMCP first, then Xcode MCP. The guide names the shell exceptions,
including clean module moves and the separate watch build. Use disposable test
data only. Verify the requested tests actually ran in the raw `.xcresult`.

Edit Tuist manifests, not generated projects. Register new test targets in both
the owning `Project.swift` and `AmgiApp/Workspace.swift` (`testGroups`).
For graph changes, run `python3 scripts/check-architecture.py` after `tuist install`.
For a module move, read `agents/module-extraction.md` before changing the graph.

## When it looks like the toolchain, not the code

`agents/known-issues.md` — SourceKit phantom errors, the `libcxxshim` warning,
the empty-collection sync path, deck-tree counts on a fresh sync.
