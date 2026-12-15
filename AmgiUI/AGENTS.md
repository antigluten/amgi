# AmgiUI

`Theme` contains palette data, tokens and resources.
`UI` provides shared SwiftUI components that use `Theme`.
Any module can depend on these modules. Neither module depends on a feature.

`AmgiUI/Project.swift` declares both targets for watchOS too. Guard iOS-only APIs.
Run the separate watch build in `agents/build-and-verify.md`.

## Themes are data

Add palettes as `PaletteData` with stable string IDs, not enum cases. Use
`palette.onAccent` for selected chip labels on `palette.accent`. Run
`ThemeTests/PaletteContrastTests` for palette changes: it checks specific
foreground/background pairs at 4.5:1 in light and dark schemes.

## Design checks

`AmgiAppTests/DesignConformanceTests` scans `AmgiApp/Sources`,
`AmgiFeatures/Sources` and `AmgiUI/Sources/UI`.
For app and feature files, use paths relative to their respective source roots.
For files under `AmgiUI/Sources/UI`, prefix the relative path with `UI/`.
`Theme` defines the tokens.

- Use `palette.surface`, `palette.accent`, `AmgiSpacing`, `AmgiRadius` and
  `.amgiFont`. Preserve domain meaning with `palette.cardState…` roles.
- Use `AmgiMotion` for animations to support Reduce Motion.
- Use `amgiMaterial(_:in:)` for translucent surfaces to support Reduce Transparency.
- Each `allowances` entry needs an exact path, rule, match count and reason.
  After a file move, update the path. Check the match count.
  Reduce or remove allowances when you correct violations.
  Correct new violations instead of increasing the count.
