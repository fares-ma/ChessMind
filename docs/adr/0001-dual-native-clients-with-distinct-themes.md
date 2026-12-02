---
status: superseded by ADR-0003
---

# Dual Native Clients (.NET MAUI and Flutter) Over a Shared Domain Contract

ChessMind maintains two first-class client applications—`ChessMindMaui` (.NET MAUI, *Sovereign Grandmaster Atelier* palette) and `chessmind` (Flutter, *Grandmaster Telemetry Studio* palette)—backed by one shared server API, content pack, and Lotus-inspired coaching interaction model. Keeping both clients at full parity lets us validate native cross-platform ergonomics side-by-side while giving each app a distinct visual personality without fragmenting chess rules, curriculum data, or sync semantics.

## Consequences

- Shared curriculum, puzzles, openings, sound effects, move-classification rules, and sync merge behavior live in canonical shared formats rather than diverging per client.
- Both clients must uphold identical low-spec tablet performance budgets (60fps board interaction, lazy tab mounting, and single-thread offline engine limits).
