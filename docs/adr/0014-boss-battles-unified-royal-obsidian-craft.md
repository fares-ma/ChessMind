---
status: accepted
---

# Boss Battles Unified Royal Obsidian Craft, Interactive Clarity, and High-Craft VFX

Extending `ADR-0012`, Boss Battles unify exterior map cards and in-game board pieces under a shared Royal Obsidian & Metallic Staunton vector craft (`BossPieceArt`), pairing each of the five heroic Royal Defender Champions protecting the White King with its own metallic color palette (`#D4AF37` Royal Gambit, `#10B981` Emerald Vanguard, `#8B5CF6` Royal Alchemist, `#F59E0B` Royal Shepherd, `#E11D48` Royal Bastion) and clearly distinguishing Champion names from the black Enemy Armies (`Black Guard`, `Shadow Legion`, `Arcane Coven`, `Siege Vanguard`, `Iron Throne`) while retiring leftover Cow/Mothership terminology in favor of `Spellbound` and `Royal Guard Rescue`. Gameplay legibility and controls add a live contextual action banner, disabled-button lock explanations, a 2–3 step first-time board spotlight, an explicit Shepherd Tractor Beam toggle, live 3×3 impact/refund preview for Alchemist, direct board tap/drag advance/retreat for the unified stone-and-steel Wall, corner-aligned badges with a Champion pedestal ring, and dedicated High-Craft VFX with floating `Combat Callout` pills.

## Considered Options

- Splitting exterior portraits into raster RPG illustrations separate from board SVGs (rejected: perpetuates visual mismatch between the map card and the live board).
- Altering Rust/Dart asymmetric engine rules alongside UI fixes (rejected: risks parity regressions across the 33 parity vectors; UX friction can be resolved cleanly in UI/controller layers).

## Consequences

- `BossStageMeta` carries stage color identities, enemy army labels, and concise ability tags consumed identically by `BossMapScreen`, `BossBriefingSheet`, `BossHud`, and `BossBoardWidget`.
- All new animations and VFX honor `settings.reduceVisualEffects` and preserve `BossEngineDart` / `boss_engine.rs` rule parity.
