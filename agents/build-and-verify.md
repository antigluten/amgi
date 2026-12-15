# Local builds and checks

Use `AmgiApp/AmgiApp.xcworkspace` and the `AmgiApp` scheme on an iOS simulator.
Never test reset, import, migration, profile switching or sync with user data or a live account.
Previews can also use live dependencies.

Use these resources for tests:

- Disposable simulators and scratch collections
- Temporary App Group directories
- Isolated defaults and test-only keychain entries
- Stubs or isolated loopback fixtures for network sync

Run checks locally. The IPA workflow does not run the test suite or build the watch app.
Static checks and standalone SwiftPM builds cannot replace app tests.
Report each check as passed, failed, skipped or blocked.

## Prepare the workspace

For initial setup, see `Documentation/BUILDING.md`.
Use the pinned Tuist version. If mise is inactive, use `mise exec -- tuist …`.
Use the same Xcode version for generation and builds.

Before generation, declare each new test target in its module’s `Project.swift`.
Register the target in `testGroups` in `AmgiApp/Workspace.swift`.
A source glob alone does not register a test target in the workspace scheme.

Run the applicable shell commands from the repository root, in table order.

| Condition | Command |
|---|---|
| The XCFramework is missing, or the Rust bridge, upstream revision or build patch changed | `./scripts/build-xcframework.sh` |
| Generated Swift messages are missing or a `.proto` file changed | `./scripts/generate-protos.sh` |
| Fresh checkout or a change to `Tuist/Package.swift` | `tuist install` |
| Target, dependency, interop or test registration changes. Run `tuist install` first. | `python3 scripts/check-architecture.py` |
| Fresh checkout or changes to dependencies, Xcode, `Project.swift`, `Workspace.swift`, Tuist helpers or source, test or resource membership | `tuist generate --path AmgiApp --no-open` |

The architecture script reads the resolved Tuist graph. It reports these problems:

- Direct or indirect engine dependencies in the widget
- Missing C++ flags in the `ReaderDictionary` dependency chain
- First-party test targets missing or inactive in the `AmgiApp` scheme

The script does not compile targets or run tests.

## Choose the build tool

Use MCP for builds, tests and previews. If neither server is available, report the limitation.
Do not substitute a general shell build for MCP.
Use the shell only for preparation, local checks and the specific exceptions below.

### XcodeBuildMCP (`mcp__XcodeBuildMCP__*`, preferred)

1. Inspect `session_show_defaults`.
2. Check the workspace, scheme and simulator for this checkout.
3. Use `build_sim` for builds. Use `test_sim` for tests.
4. For UI checks, use `install_app_sim`, `launch_app_sim`, `snapshot_ui` and accessibility actions.
5. Use `xcode_ide_call_tool` for IDE tools. After an initial timeout, refresh the list with `xcode_ide_list_tools({refresh: true})`.

### Xcode MCP (`mcp__xcode__*`, alternative)

1. Open the workspace.
2. Find the window for this checkout in `XcodeListWindows`.
3. Use that window’s `tabIdentifier` for subsequent calls.
4. Run `BuildProject`. If the build fails, inspect `GetBuildLog`.
5. Select tests from `GetTestList`.
6. Run the selected tests with `RunSomeTests`.

For one library, use its generated target in the workspace.
Check visible changes in the app as well. The macOS host cannot link the iOS or watchOS Rust slices.

## Signing and missing results

After generation, a signing error can indicate that Xcode selected a physical device.
Select a booted simulator in the matching workspace. As an alternative, use `osascript` to set that workspace’s destination.
Keep simulator signing active. `CODE_SIGNING_ALLOWED=NO` causes `KeychainProfileScopingTests` to fail with `-34018`.

For “not run” or “No result”:

1. Check the booted simulator and scheme.
2. Check target registration and generated file membership.
3. Regenerate the workspace if necessary.
4. If MCP still omits a requested test, use the focused shell command below.

Set `SIMULATOR_ID` to the ID of an installed simulator.
Set `TEST_ID` to a test identifier from discovery.
Set `RESULT_BUNDLE` to a new path for this run.

```bash
xcodebuild test -workspace AmgiApp/AmgiApp.xcworkspace -scheme AmgiApp \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
  -only-testing:"$TEST_ID" -resultBundlePath "$RESULT_BUNDLE"
```

## Check the raw test result

Use the `.xcresult` from this run, not the most recent bundle in DerivedData.
Do not rely on the MCP pass count alone.
Pass each requested target or `Target/Suite` to the script without `-only-testing:`.

```bash
python3 scripts/check-test-result.py "$RESULT_BUNDLE" AmgiAppTests/DesignConformanceTests ThemeTests
```

The script requires an overall pass and at least one passing test per selector.
It rejects failures, skips and expected failures. It does not check individual case coverage.
For specific cases, intentional skips or discrepancies, inspect the raw summary and test tree:

```bash
xcrun xcresulttool get test-results summary --path "$RESULT_BUNDLE"
xcrun xcresulttool get test-results tests --path "$RESULT_BUNDLE"
```

1. Require a successful `result`, nonzero execution and no unexpected failures.
2. Reconcile `totalTestCount`, `passedTests`, `failedTests`, skips and expected failures.
3. Inspect every `testFailures` entry.
4. Check the full tree for failures without a test identifier.
   A suite, runner or host failure counts even if every named case passed.
5. Match each requested suite or case to its actual result.
   A missing test, a skipped test or a test that did not run is not a pass.
6. Report failures separately from coverage gaps.
7. If the bundle is missing or the evidence conflicts, report the check as incomplete.
   Inspect the test and build logs.

## Separate builds

The iOS scheme skips `AmgiWatchApp`. Run the watch build after changes to any of these items:

- `AmgiApp/Sources/Watch` or `WatchFeature`
- Target dependencies or build settings that affect the watch
- Shared watch dependencies, including `ReviewCore`, `StatsCharts`, `AppCore`, `Theme`, `UI` and engine code

The Rust slice for the watch simulator supports only arm64. A multi-architecture link can fail because it requests x86_64.

```bash
xcodebuild build -workspace AmgiApp/AmgiApp.xcworkspace -scheme AmgiWatchApp \
  -destination 'generic/platform=watchOS Simulator' ARCHS=arm64
```

After a module move, regenerate the workspace. Then run a clean build.
Cached modules can hide missing imports or incorrect C++ settings.

```bash
xcodebuild clean build -workspace AmgiApp/AmgiApp.xcworkspace -scheme AmgiApp \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID"
```

## Previews

Use `RenderPreview`. For missing `anki_*` JIT symbols, check that Xcode built and linked the dynamic `AnkiRustLib` framework.
For a `WidgetFeature` library view, use a plain `#Preview` with a widget-sized frame.
WidgetKit preview contexts require an extension host. XCPreviewAgent is an app.
