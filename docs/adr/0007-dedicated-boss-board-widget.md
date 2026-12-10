---
status: accepted
---

# Dedicated BossBoardWidget Instead of Extending chessground

Boss Battles uses a dedicated `BossBoardWidget` rather than wrapping or patching ChessMind's existing `ChessBoardWrapper` (`chessground` + `dartchess`). Because `chessground` is coupled to the six standard chess piece kinds and square-to-square `Move` callbacks, attempting to overlay an 8-square continuous entity (`The Wall` with shared HP), status-effect badges (`Frozen` ice, `Cow` 3-2-1 countdowns), non-moving square targeting (`Frost Lock`, `Tractor Beam`), and 3×3 AoE previews (`Arcane Blast`) would be brittle across package upgrades and clash with drag-and-drop gestures. The dedicated widget reuses ChessMind's `BoardThemeOption` palette, `reduceVisualEffects` setting, and calibrated `140ms` animation timing so visual continuity stays intact.

## Considered Options

- Wrap `ChessBoardWrapper` with external `Stack` overlays and hide underlying standard pieces (rejected: gesture/drag conflicts, flicker, fragile against `chessground` updates).

## Consequences

- Boss Battles owns its own board interaction, targeting preview, and animation layer without risking regressions in standard `Play`, `Review`, or `Puzzles`.
- Drag-and-drop and tap-to-move feel must be explicitly calibrated to match `ChessBoardWrapper`.
