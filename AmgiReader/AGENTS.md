# AmgiReader

Declare targets in `AmgiReader/Project.swift` and mirror them in
`AmgiReader/Package.swift`. `Reader` and `ReaderEPUB` also build for watchOS
through `AnkiClients`; keep both independent of the dictionary runtime.

| Module | Holds | Cxx |
|---|---|---|
| `Reader` | Pure-Swift reader domain types, plus `Resources/LookupExtraction.js` (`LookupExtractionScript.source`) — the tap-to-lookup extractor every lookup-capable web view injects, driven by `ReaderTests` in a real `WKWebView` | no |
| `ReaderEPUB` | EPUB parsing over the vendored `EPUBKit` (`Libraries/EPUBKit`, MIT) | no |
| `ReaderDictionary` | Wrapper around `hoshidicts`, the Yomitan-compatible offline dictionary | yes |

## Keep the C++ import in one file

`import CHoshiDicts` lives in exactly one place: `DictionaryLookupRuntime.swift`,
an internal actor inside `ReaderDictionary`. The public `+Live.swift` imports no
Cxx — it constructs the runtime and delegates.

Keep `cxx: true` and `unsafeBoundary: true` on `ReaderDictionary` and
`ReaderDictionaryTests`. Keep Anki out of the reader modules: `AmgiRoot`
injects `AnkiBackedDictionaryConfigStore` at bootstrap. See the Cxx chain in
`AmgiFeatures/AGENTS.md` before adding another dictionary consumer.

## Progress and lookup

`ReaderProgressStore` owns local storage, not profile selection. For progress,
cache keys or pending writes, follow `ReaderProgressCoordinator` in
`AmgiFeatures/Sources/ReaderFeature/Reader/` and the lifecycle rules in
`AmgiFeatures/AGENTS.md`. Test with isolated defaults,
including a recreated profile with the same ID and a save racing an older push.

For lookup extraction changes exercise `ReaderTests` on a simulator. Use the
local fixtures in `ReaderDictionaryTests` for dictionary changes.
