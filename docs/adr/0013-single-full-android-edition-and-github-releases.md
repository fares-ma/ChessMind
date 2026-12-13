---
status: accepted
---

# Single Unified Full Android Edition and GitHub Releases Distribution

ChessMind retires the `lite` Android product flavor and standardizes on a single unified `arm64-v8a` Full Edition APK (`com.chessmind.chessmind`) bundling Stockfish 19 Big NNUE (`93.95 MB`), strict `chessmind-v8-release.jks` signing, `targetSdk = 36`, and 16 KB ELF page-aligned native libraries (removing `useLegacyPackaging = true`). Because serving 180 MB binaries directly through the home `cloudflared` tunnel throttled downloads (~40 KB/s) and uncached `SELECT COUNT(*)` queries slowed `GET /` to ~12.6s, release APKs are hosted on `fares-ma/ChessMind` GitHub Releases with FastAPI `302` redirects on `/download/chessmind-latest.apk`, `/download/chessmind-full.apk`, and `/download/chessmind-lite.apk`, while `db.counts()` uses a 1-hour warm cache and Cloudflare Edge `Cache-Control` headers.

## Considered Options

- Keeping dual `Full` + `Lite` APKs and separate on-demand Big NNUE hosting (rejected: doubles build/test/release surface for minimal benefit on modern 64-bit phones).
- Using Cloudflare R2 instead of GitHub Releases (rejected: `fares-ma/ChessMind` is already public and integrates directly with `gh release`).

## Consequences

- `AppEditionConfig` resolves exclusively to `AppEdition.full`, and `chessmind/pubspec.yaml` bundles `assets/engine/` unconditionally.
- `server/release_meta.json` stores the canonical GitHub Releases URL and exact APK byte size for `/v1/release` and the single-button landing page.
