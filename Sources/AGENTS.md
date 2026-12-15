# AnkiBridge

Use the root `Project.swift` for Tuist dependencies.
Use `Package.swift` for external SwiftPM consumers.
Check imports separately. Some live clients invoke `Request` factories directly.
Tuist lists `AnkiProtoBridge` under `AnkiServices`, not as a direct dependency of `AnkiClients`.

| Module | Role |
|---|---|
| `AnkiKit` | Domain values, typed IDs and `ProfileScope`. No target dependencies. |
| `AnkiProto` | Generated SwiftProtobuf types. Keep imports in `AnkiBackend`, `AnkiProtoBridge` and bridge tests. |
| `AnkiBackend` | Wraps the C FFI, owns the backend pointer, dispatches `Request<R>` and provides `backendOffload`. |
| `AnkiProtoBridge` | `Request<R>` factories, protobuf conversions, `ServiceCatalog.swift`. Return Swift values to callers. |
| `AnkiServices` | Engine facades such as `DecksService` and `SyncService`. |
| `AnkiClients` | `@DependencyClient` structs + live values. The UI's entry point. |
| `AnkiSync` | `KeychainHelper`, scoped per profile. |
| `AmgiCardWeb` | Swift helpers for card HTML, assets and native rendering. |
| `AnkiRustLib.xcframework` | Binary dependency of `AnkiBackend`: iOS device, iOS simulator and watchOS simulator. |

## Service and method IDs

Read service and method IDs from `Sources/AnkiProtoBridge/ServiceCatalog.swift`.
Do not copy the numbers into documentation. The numbers can change.

Use backend dispatch indexes, not collection method positions. Backend services
can prepend methods before delegating. Address collection operations through
`BackendCollectionService` (`ServiceID.collection`), not `CollectionService`.

## Adding a method

1. For an existing upstream RPC, reuse the generated types. If the schema
   changes, regenerate `Sources/AnkiProto/` per `agents/build-and-verify.md`.
2. Register new dispatch constants in `ServiceCatalog.swift`. Add a factory in
   `Sources/AnkiProtoBridge/Requests/`. Follow `DecksRequests.swift`:
   `Request<[DeckTreeNode]>.deckTree(at:)` uses
   `init(serviceId:methodId:encode:decode:)`. `invoke` runs the throwing encoder
   at dispatch time. Use `.empty(serviceId:methodId:decode:)` for an empty body.
3. Expose the operation through the relevant service or live client. Keep
   generated messages, dispatch numbers and wire conversions out of features.
4. Test the encoding and decoded values. Add a scratch-collection round trip in
   `Tests/AnkiProtoBridgeTests/*LiveTests.swift`. Assert the observable result.
   `RequestProbeCoverageTests` counts only direct `try backend.invoke(.method)` calls in these files.
   See `DecksLiveTests.swift` for an example.
   Remove entries from `pendingUnprobed` when tests cover them. Do not add entries.

## App-only RPCs

For a method without an upstream RPC, follow `findDuplicates`: `ServiceID.aux`
routes to `anki-bridge-rs/src/aux.rs` before upstream dispatch. Match the Rust
case to `AuxMethod` in `ServiceCatalog.swift`. Use `AuxRequests.swift` for the
JSON mirror and decoder, not a `.proto`. Rebuild the XCFramework.
Test the factory against a scratch collection as above.

## The FFI surface

`anki-bridge-rs/src/lib.rs` declares `anki_open_backend`, `anki_run_method`, `anki_free_response` and `anki_close_backend`.
Route new operations through `anki_run_method` with a new service and method pair.
Add a fifth symbol only as a last resort.

Keep the crate a `cdylib` shipped as a **dynamic** framework. XCPreviewAgent's
JIT needs the exported `anki_*` symbols for library-target previews.

## Clients and profile identity

Follow `AnkiClients/DeckClient.swift` and `DeckClient+Live.swift` for the async
client and offloaded service call. For login, preserve `SyncClient.login`'s
profile and endpoint checks after suspension. Keep credentials scoped through
`KeychainHelper`. Propagate removal errors during reset. iOS sync admission and
profile changes belong to the coordinators in `AmgiFeatures/AGENTS.md`.
