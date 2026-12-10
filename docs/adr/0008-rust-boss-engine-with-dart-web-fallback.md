---
status: accepted
---

# Native Rust Boss Engine in chessmind_rs with Dart Web Fallback

Boss Battles implements its asymmetric rules validator and Alpha-Beta opponent AI natively inside ChessMind's existing zero-dependency Rust core (`chessmind/native/chessmind_rs`), paired with a Dart fallback for Web Wasm targets. Standard UCI Stockfish (`multistockfish`) and `dartchess` reject or misplay non-standard Boss states such as 14 `Alien Pawns`, `Frozen` pieces, king-stepping `Cows`, `Arcane Shield` bounce-back, and an 8-square shared-HP `The Wall`. Running the search natively in Rust achieves ~15×–40× faster tree search than Dart (6–8 ply + Quiescence + Transposition Table within ~150ms, ~2000+ ELO strength with full ability awareness) while adding minimal binary size (~200 KB) and preserving 100% offline-first operation across Android Full, Android Lite, iOS, and Windows.

## Considered Options

- Pure Dart Alpha-Beta engine in `Isolate.run` (simpler single-language build, but shallower search depth on Hard / `Ability-Aware Bot`).
- Hybrid Stockfish `searchmoves` with Proxy FEN translation (rejected: brittle FEN edge cases and crashes on Cows, Frozen pieces, >8 pawns, and Wall segments).
- Bundling Fairy-Stockfish C++ (rejected: still cannot model Energy Pool, 3×3 AoE, Cow countdowns, or Wall bulldozer push; bloats APK and breaks Lite/Web).

## Consequences

- `chessmind_rs` remains the single high-performance native core for Android, iOS, and Windows; Web builds use a matching Dart fallback kept in sync via shared parity test vectors.
- Post-game analysis cannot delegate to standard Stockfish review and uses a dedicated Boss Battle Summary instead.
