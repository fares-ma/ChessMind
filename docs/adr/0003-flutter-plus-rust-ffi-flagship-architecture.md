---
status: accepted
---

# Flutter + Rust FFI Single Flagship Mobile Client (MAUI Frozen)

We focus 100% of active mobile/tablet engineering on `chessmind` (Flutter) backed by a native Rust FFI core (`chessmind_rs` compiled to `libchessmind_rs.so` for Android and staticlib for iOS), mirroring Lotus Chess's proven Flutter + native C++/Rust architecture. `ChessMindMaui` is frozen on disk as a feature reference while every unique MAUI service, cache, analytics metric, and training flow is harvested into Flutter so zero capabilities are lost and low-spec Android/iOS tablets achieve locked 60fps performance.

## Consequences

- Heavy non-UI work—binary position/opening caching, 64-bit bitboard tactical motif explanation, move classification, and batch PGN analytics for Chess.com/Lichess imports—executes in Rust with zero Dart GC pauses.
- `ChessMindMaui` receives no further UI/mobile edits unless explicitly revived later for Windows desktop; all mobile/tablet polish, branding, and QA go exclusively into `chessmind`.
