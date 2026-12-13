---
status: superseded by ADR-0013
---

# Dual Android Editions (`Full` & `Lite`) with Strict Release Signing and Android 15/16 Packaging

ChessMind ships two Android product flavors (`full` and `lite`) in `chessmind/android/app/build.gradle.kts`, both sharing the exact same `applicationId` (`com.chessmind.chessmind`) and permanent release signing identity (`chessmind-v8-release.jks`), so users can upgrade from v8.7 or switch freely between `Full` and `Lite` without uninstalling or losing local progress.

- **Full Edition (`full`, `arm64-v8a`)**: Bundles `assets/engine/nn-1a298aa575a0.nnue` (`93.95 MB`) via `pubspec.yaml` `flavors: [full]`, running Stockfish 19 Full Big NNUE (`~3600+ Elo`) 100% offline.
- **Lite Edition (`lite`, `arm64-v8a` / `armeabi-v7a`)**: Excludes the 93.95 MB Big NNUE file at build time and boots directly into Stockfish 19 Light NNUE (~45–55 MB APK) for low-RAM tablets and older phones.
- **Strict Signing Guard**: Release builds must resolve `chessmind-v8-release.jks` credentials (via `key.properties` or `CHESSMIND_STORE_PASS`/`CHESSMIND_KEY_PASS`). Silent fallback to the `debug` keystore is forbidden unless `-PallowDebugReleaseSigning=true` is explicitly passed; missing credentials throw `GradleException` during Release tasks.
- **Android 15/16 16KB Compatibility**: Because bundled native `libchessmind_rs.so` currently has `0x1000` (4KB) `PT_LOAD` `p_align`, `packaging.jniLibs.useLegacyPackaging = true` keeps native `.so` extraction compatible with Android 15/16 devices until a 16KB-aligned NDK/Rust toolchain rebuild is performed.

## Consequences

- Builds specify `--flavor full --dart-define=APP_EDITION=full` or `--flavor lite --dart-define=APP_EDITION=lite`.
- `AppEditionConfig` serves as the single runtime source of truth for edition identity, Big NNUE bundling checks, and in-app update matching against `GET /v1/release`.
