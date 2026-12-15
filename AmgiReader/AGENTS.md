# AmgiReader

Declare targets in `AmgiReader/Project.swift`.
Declare the same targets in `AmgiReader/Package.swift`.
The watchOS build includes `Reader` and `ReaderEPUB` through `AnkiClients`.
Keep both modules independent of the dictionary runtime.

| Module | Holds | Cxx |
|---|---|---|
| `Reader` | Swift domain types and `Resources/LookupExtraction.js`. Each web view that supports lookup injects `LookupExtractionScript.source`. `ReaderTests` exercises the script in a real `WKWebView`. | no |
| `ReaderEPUB` | EPUB parsing over the vendored `EPUBKit` (`Libraries/EPUBKit`, MIT) | no |
| `ReaderDictionary` | Wrapper around `hoshidicts`, the Yomitan-compatible offline dictionary | yes |

## Keep the C++ import in one file

Use `import CHoshiDicts` only in `DictionaryLookupRuntime.swift`.
This file defines an internal actor in `ReaderDictionary`.
The public `+Live.swift` file creates the runtime and delegates operations to it without importing C++.

Keep `cxx: true` and `unsafeBoundary: true` on `ReaderDictionary` and
`ReaderDictionaryTests`. Keep Anki out of the reader modules: `AmgiRoot`
injects `AnkiBackedDictionaryConfigStore` at bootstrap. See the Cxx chain in
`AmgiFeatures/AGENTS.md` before adding another dictionary consumer.

## Progress and lookup

`ReaderProgressStore` owns local storage, not profile selection. For progress,
cache keys or pending writes, follow `ReaderProgressCoordinator` in
`AmgiFeatures/Sources/ReaderFeature/Reader/` and the lifecycle rules in
`AmgiFeatures/AGENTS.md`. Use isolated defaults for both tests:

- Recreate a disposable test profile with the same ID.
- Save new progress while an earlier push is still in progress.

For lookup extraction changes exercise `ReaderTests` on a simulator. Use the
local fixtures in `ReaderDictionaryTests` for dictionary changes.
