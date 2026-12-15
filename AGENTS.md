# Amgi

Amgi is an offline-first iOS flashcard app compatible with Anki.
It supports sync servers and includes an EPUB reader with an offline dictionary.
The build compiles the upstream Rust engine (`anki-upstream/`, AGPL-3.0) into an XCFramework.
Swift calls the engine through a C interface with protobuf messages.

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
| `Package.swift`, `AmgiReader/Package.swift` | External SwiftPM consumers. Apply target changes to both the Tuist and SwiftPM manifests. | `Sources/AGENTS.md` or `AmgiReader/AGENTS.md` |

`Documentation/` carries the human-facing half: `ARCHITECTURE.md` (layers,
package layout), `RUST_BRIDGE.md` (the C seam and its build pipeline),
`DATA_FLOWS.md` (sync, study, browse, stats, widgets), `BUILDING.md`,
`CODE_STYLE.md` and `FEATURES.md`.

## The layer rule

```
feature code → AnkiClients → AnkiServices → AnkiProtoBridge → AnkiBackend → Rust
```

This diagram shows the preferred RPC path, not all target dependencies.
Use an `AnkiClients` client if one provides the operation.
Otherwise, use an `AnkiServices` facade.
Use `backendOffload` for blocking FFI calls outside the main actor.
Only composition roots and transition code manage backend lifetime and open or close collections.

For profile, sync, reset, reader progress or widget changes, read the collection
lifecycle rules in `AmgiFeatures/AGENTS.md` even when editing another module.

## Local checks

Read `agents/build-and-verify.md` before generation, local architecture checks,
builds, tests or previews.
Use XcodeBuildMCP first. If XcodeBuildMCP is unavailable, use Xcode MCP.
The guide lists shell exceptions for clean builds after module moves and for the separate watch build.
Use disposable test data only. Check the raw `.xcresult` for each requested test.

Edit Tuist manifests, not generated projects.
Declare each new test target in the module’s `Project.swift`.
Register the target in `testGroups` in `AmgiApp/Workspace.swift`.
For graph changes, run `python3 scripts/check-architecture.py` after `tuist install`.
For a module move, read `agents/module-extraction.md` before changing the graph.

## When it looks like the toolchain, not the code

`agents/known-issues.md` — SourceKit phantom errors, the `libcxxshim` warning,
the empty-collection sync path, deck-tree counts on a fresh sync.
