---
status: accepted
---

# Personal Android-First Distribution and Native Rust Parity

ChessMind is maintained for personal use by the owner and a friend with Android (`Full` and `Lite` APKs) as the primary target platform. Engine-audited Lotus-origin curriculum data, puzzles, and the English review voice pack (`review_voice/en`) are intentionally retained alongside ChessMind's native Arabic (`ar`, `ar_eg`) neural male voice packs. Any modification to `chessmind/native/chessmind_rs` must be verified with `cargo test` and compiled into updated `libchessmind_rs.so` libraries (`arm64-v8a` and `armeabi-v7a`, 16 KB ELF page-aligned) under `chessmind/android/app/src/main/jniLibs/` so Android never runs stale rules or move-coach logic relative to the Dart fallback. As a runtime safety net, `BossEngineClient` probes `cm_boss_init_stage` for the current ABI (`seed` field) and falls back to `BossEngineDart` if an older `.so` is packaged.

## Considered Options

- Stripping all Lotus-derived assets immediately for public store submission (rejected: unnecessary for personal distribution and would erase 14 chapters of audited lessons and 3,013 English review clips).
- Relying on Dart-only engine fallbacks on Android (rejected: drops native performance and creates rule/coach drift between `boss_engine.rs` / `move_coach.rs` and mobile builds).
