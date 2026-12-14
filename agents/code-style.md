# Swift code style

Use `Documentation/CODE_STYLE.md` for the rationale and the owning `AGENTS.md`
for module boundaries. Match nearby code. Keep unrelated cleanup out of the diff.

## State and dependencies

- Use Swift 6 strict concurrency. Pass domain values and typed IDs across
  boundaries. Keep mutable view models `@Observable @MainActor` and blocking
  engine work off the main actor. Check for stale results after suspension.
- Model mutually exclusive view states with an enum. Keep `body` a composition
  of named views and modifiers; extract complex overlays, alerts and actions.
- For injectable operations, follow the local `@DependencyClient` pattern:
  `Sendable` struct, `@Sendable` closures, live implementation and test overrides.
  Use protocols where conformance is the contract, as in `LookupPopupProviding`.

## Imports and visibility

- Use the narrowest access that reaches the caller: `internal` within a target,
  `package` across its module group, `public` across package boundaries.
- Library targets enable `InternalImportsByDefault`, `AccessLevelOnImport` and
  `MemberImportVisibility`. Import the module defining each member, including
  extensions. Use `public import` for types exposed in public signatures,
  `package import` for package API, plain `import` for implementation details.
- When moving app code, check `Tuist/ProjectDescriptionHelpers/AmgiModule+SwiftSettings.swift`
  for library flags and `-package-name`. Public dependency clients typically need
  `public import Dependencies` and `import DependenciesMacros`; protobuf encoding
  and decoding need `import SwiftProtobuf`.

## UI

- Use the current palette, spacing, radius and typography tokens. For contrast,
  motion, materials and path-based style tests, see `AmgiUI/AGENTS.md`.
- Localize complete sentences in the owning bundle. Follow the catalog rules in
  `AmgiFeatures/AGENTS.md`; host-owned strings are listed in `AmgiApp/AGENTS.md`.
- Keep shared watch code free of unguarded iOS APIs. Fit charts horizontally on
  the watch and retain the large Again and Good actions in `WatchReviewView`.
