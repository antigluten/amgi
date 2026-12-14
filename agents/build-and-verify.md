# Build and verify locally

Use `AmgiApp/AmgiApp.xcworkspace` and the `AmgiApp` scheme on an iOS simulator.
Use disposable simulators, scratch collections, temporary app-group directories,
isolated defaults and test-only keychain entries. Stub network sync. Never test
reset, import, migration, profile switching or sync against user data or a live
account. Previews can resolve live dependencies too.

The checks here are local, not CI gates. The IPA workflow does not run the test
suite or build the watch app. Report which checks ran, failed, skipped or were
blocked. A static check or standalone SwiftPM build does not verify the app.

## Prepare the workspace

Run the relevant shell steps from the repository root. For first setup see
`Documentation/BUILDING.md`. Use the pinned Tuist (`mise exec -- tuist …` if
mise is not active) and the same Xcode for generation and builds.

| Trigger | Command |
|---|---|
| Missing XCFramework, Rust bridge, upstream revision or build patch changed | `./scripts/build-xcframework.sh` |
| Missing generated Swift messages or `.proto` changed | `./scripts/generate-protos.sh` |
| Fresh checkout or `Tuist/Package.swift` changed | `tuist install` |
| Target, dependency, interop or test registration changed; requires `tuist install` first | `python3 scripts/check-architecture.py` |
| Fresh checkout, dependency, Xcode, `Project.swift`, `Workspace.swift`, Tuist helper, source/test or resource membership changed | `tuist generate --path AmgiApp --no-open` |

For a new test target, add it to the owning `Project.swift` and to `testGroups`
in `AmgiApp/Workspace.swift` before generating. A source glob alone does not
register a test target in the workspace scheme. The local architecture check
uses the resolved graph to catch transitive engine dependencies in the widget,
missing C++ flags in the `ReaderDictionary` chain and unregistered first-party
test targets. It does not compile targets or run tests.

## Choose the build tool

Use MCP for builds, tests and previews. Besides preparation and local checks,
the shell exceptions are the destination fix, focused test confirmation,
result inspection, watch build and clean module-move build below. If neither
MCP is available, report that limit rather than silently substituting a shell
build for normal app verification.

1. **XcodeBuildMCP** (`mcp__XcodeBuildMCP__*`), preferred: inspect
   `session_show_defaults` and confirm the workspace, scheme and simulator
   belong to this checkout. Use `build_sim` / `test_sim`. For UI checks use
   `install_app_sim`, `launch_app_sim`, `snapshot_ui` and accessibility actions.
   Access IDE tools through `xcode_ide_call_tool`. After an initial timeout,
   refresh with `xcode_ide_list_tools({refresh: true})`.
2. **Xcode MCP** (`mcp__xcode__*`): open the workspace, match `XcodeListWindows`
   to this checkout and use its `tabIdentifier`. Use `BuildProject`, then
   `GetBuildLog` on failure. Select tests from `GetTestList` with `RunSomeTests`.

For a single library use its generated target in the workspace. Verify visible
changes through the app too. The host cannot link the iOS/watchOS Rust slices.

## Signing, discovery and missing results

- After regeneration a signing error may mean Xcode reset the destination to a
  device. Select a booted simulator in the matching workspace (or use `osascript`
  to set that workspace's active run destination). Keep simulator signing on:
  `CODE_SIGNING_ALLOWED=NO` breaks `KeychainProfileScopingTests` with `-34018`.
- For “not run” or “No result”, check the booted destination, scheme, target
  registration and generated file membership. Regenerate if stale. If MCP still
  omits a requested test, use this focused shell confirmation with an installed
  simulator, a discovered test identifier and a **new** result bundle path:

```bash
xcodebuild test -workspace AmgiApp/AmgiApp.xcworkspace -scheme AmgiApp \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
  -only-testing:"$TEST_ID" -resultBundlePath "$RESULT_BUNDLE"
```

## Verify the raw test result

Use the `.xcresult` from **this run** (`RESULT_BUNDLE`), not the last bundle in
DerivedData or the MCP pass count alone. For a strict local check, pass each
requested target or `Target/Suite` (without `-only-testing:`), for example:

```bash
python3 scripts/check-test-result.py "$RESULT_BUNDLE" AmgiAppTests/DesignConformanceTests ThemeTests
```

The script requires a passing result, at least one passing case per selector,
and no failures, skips or expected failures. It does not check individual case
coverage. For exact cases, intentional skips or any discrepancy, inspect:

```bash
xcrun xcresulttool get test-results summary --path "$RESULT_BUNDLE"
xcrun xcresulttool get test-results tests --path "$RESULT_BUNDLE"
```

- Require a successful overall `result`, nonzero execution and no unexpected
  failures. Reconcile `totalTestCount`, `passedTests`, `failedTests`, skips and
  expected failures. Inspect every `testFailures` entry and check the full tree
  for unassociated failures, including issues with no test identifier. A suite,
  runner or host failure still counts when every named case passed.
- Match each requested suite/case to its actual result in the tree. A missing,
  skipped or not-run test is not a pass. Report failures and coverage gaps
  separately. If the bundle is unavailable or the evidence disagrees, report
  verification as incomplete and inspect the test/build log.

## Separate builds

**Watch.** The iOS scheme skips `AmgiWatchApp`. Build it for changes to
`AmgiApp/Sources/Watch`, `WatchFeature`, target wiring or any watch dependency,
including `ReviewCore`, `StatsCharts`, `AppCore`, `Theme`, `UI` and engine code.
The Rust watch simulator slice is arm64-only; the default multi-arch link can
fail looking for x86_64.

```bash
xcodebuild build -workspace AmgiApp/AmgiApp.xcworkspace -scheme AmgiWatchApp \
  -destination 'generic/platform=watchOS Simulator' ARCHS=arm64
```

**Module move.** Regenerate, then verify a clean build. Cached modules can hide
missing imports or broken C++ settings.

```bash
xcodebuild clean build -workspace AmgiApp/AmgiApp.xcworkspace -scheme AmgiApp \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID"
```

## Previews

Use `RenderPreview`. For missing `anki_*` JIT symbols, check that the dynamic
`AnkiRustLib` framework is built and linked. For a `WidgetFeature` library view,
use a plain `#Preview` at a widget-sized frame. WidgetKit preview contexts need
an extension host; XCPreviewAgent is an app.
