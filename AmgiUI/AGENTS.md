# AmgiUI

`Theme` (palette data, tokens, resources) and `UI` (shared SwiftUI components
built on `Theme`). Both are bare-noun modules: anything may depend on them, and
they depend on no feature.

`AmgiUI/Project.swift` declares both targets for watchOS too. Guard iOS-only
APIs and include the separate watch build in `agents/build-and-verify.md`.

## Themes are data

Add palettes as `PaletteData` with stable string IDs, not enum cases. Use
`palette.onAccent` for selected chip labels on `palette.accent`. Run
`ThemeTests/PaletteContrastTests` for palette changes: it checks specific
foreground/background pairs at 4.5:1 in light and dark schemes.

## The design-token ratchet

`AmgiAppTests/DesignConformanceTests` scans `AmgiApp/Sources`,
`AmgiFeatures/Sources` and `AmgiUI/Sources/UI`. Keys are relative to the first
two roots; prefix paths under the third with `UI/`. `Theme` owns the tokens.

- Use `palette.surface`, `palette.accent`, `AmgiSpacing`, `AmgiRadius` and
  `.amgiFont`. Preserve domain meaning with `palette.cardState…` roles.
- Use `AmgiMotion` for animation and `amgiMaterial(_:in:)` for translucent
  surfaces so Reduce Motion and Reduce Transparency work.
- Each `allowances` entry needs an exact path, rule, match count and reason.
  On a move, update the path and check the count. Shrink or remove allowances
  when fixing matches. Fix new styling violations instead of raising the count.
