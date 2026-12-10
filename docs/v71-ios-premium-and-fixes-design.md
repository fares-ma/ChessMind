> **[Historical Design Spec — v7.1]** Superseded by the `v8.9.0+17` implementation (`CHESSMIND_GUIDE.md`, `GLOSSARY.md`, and `chessmind/pubspec.yaml` are authoritative for the current release).

# ChessMind v7.1 — iOS-Premium UI/UX, SovereignEG Managed AI & Critical Fixes Design

ChessMind v7.1 upgrades the flagship Flutter + Rust FFI (`libchessmind_rs.so`) client and the live `https://chess.digitbox.tech` FastAPI server from a functionally rich v7.0 build into a polished, iPhone/iPad-inspired premium experience with zero offline stalls, zero corrupted audio assets, automatic first-run onboarding, a secure server-proxied SovereignEG (`gpt-oss-20b`) AI Chess Coach with clear service-unavailable fallback to BYOK, and a branded landing/download web portal at `https://chess.digitbox.tech/`.

## Terms

- **iOS Grouped Surface**: An iPhone/iPad UI pattern grouping settings and cards inside soft rounded containers (`20px` radius) with quiet contrast and crisp hairline dividers (`0.5px`) instead of heavy drop shadows. *Avoid*: Material boxy cards, heavy drop shadows.
- **Managed AI Proxy**: The authenticated `/v1/ai/coach` endpoint on `chess.digitbox.tech` that forwards chess-coach prompts to SovereignEG (`https://backend.sovereigneg.com/v1`, model `gpt-oss-20b`) using the API key stored strictly in server `.env` rather than embedding secrets inside the APK. *Avoid*: hardcoded APK secret.
- **Offline Circuit Breaker**: A 30-second cooldown in `ChessMindApiClient` triggered on network/timeout errors so subsequent offline engine calls fall back to local Stockfish Light + Rust Position Cache in `0ms` instead of retrying network sockets on every move. *Avoid*: per-move network timeout.

## Why

The user wants ChessMind to feel like a genuine **iOS / iPhone premium mobile app** while remaining buttery-smooth (`60fps`) on a low-spec Android tablet, completely reliable both offline and online, with zero manual API-key friction out of the box (using SovereignEG `gpt-oss-20b` by default with a clear warning banner to switch in Settings if the default key goes out of service), and with `https://chess.digitbox.tech` showing a real branded page instead of `404 NOT_FOUND`.

## Locked Decisions

### Q1 — Hybrid Adaptive iOS UI/UX Architecture (`C`)

**Decision: Option C — Hybrid Adaptive iOS.** Use crisp, high-contrast 60fps iOS Grouped Cards (`20px` radius, `0.5px` hairlines, Large Titles, spring-like transitions) across the chessboard and scrollable lists, reserve subtle translucent glass (`BackdropFilter`) strictly for floating bottom navigation and modal Bottom Sheets, and provide an **Ultra Performance Mode** switch in Settings to disable blur completely on weak tablets.

| Option | User experience | Technical correctness | Risk | Cost |
|---|---|---|---|---|
| A — iOS Cupertino Clean (zero blur) | good | good | good | good |
| B — iOS Liquid Glass everywhere | good | mixed | poor | poor |
| **C — Hybrid Adaptive iOS** | **good** | **good** | **mixed** | **mixed** |

- **Why A lost**: Clean and fast, but gives up the signature tactile iOS glass touch on floating bars and sheets that the user specifically wants.
- **Why B lost**: Full-screen `BackdropFilter` over live chessboards and long lists risks frame drops and thermal throttling on low-spec Android tablets (`risk: poor`, `cost: poor`).
- **Trade-off accepted on C**: Weakest axes are `risk` and `cost` (minor GPU overhead on sheet/nav blur), fully mitigated by scoping blur away from the board and exposing an Ultra Performance toggle.

### Q2 — Secure SovereignEG Default AI Coach Routing (`C`)

**Decision: Option C — Managed AI Proxy (`/v1/ai/coach`) by default + direct client BYOK override.** Store the SovereignEG API key (`https://backend.sovereigneg.com/v1`, `gpt-oss-20b`) exclusively in `/home/fares/stacks/chessmind/.env` on the server (never inside the APK). The Flutter app calls `/v1/ai/coach` automatically with zero user setup. If SovereignEG returns an auth/quota/network outage (`502`/`503`/`429`), the server returns structured error code `AI_SERVICE_UNAVAILABLE` and the client displays a clear Arabic/English warning banner with a 1-tap button to open Settings and configure a personal BYOK key (which connects directly from the client).

| Option | User experience | Technical correctness | Risk | Cost |
|---|---|---|---|---|
| A — Server Proxy only (no direct BYOK) | good | good | good | good |
| B — Hardcode SovereignEG key in APK | good | mixed | poor | mixed |
| **C — Server Proxy default + direct BYOK override** | **good** | **good** | **good** | **good** |

- **Why A lost**: Does not allow power users to bypass the server directly with their own personal Gemini/OpenAI/Claude/SovereignEG key if needed.
- **Why B lost**: Embedding `sk-...` inside the APK exposes the key to trivial extraction (`strings`/decompilation) and requires rebuilding the APK whenever the key rotates (`risk: poor`).
- **Trade-off accepted on C**: Best or tied on every axis; zero secret exposure, instant key/model rotation from server `.env`, and seamless fallback warning to user BYOK.

### Q5 — Automatic First-Run Onboarding & Password Recovery (`A`)

**Decision: Option A — Auto-launch 4-step Onboarding on fresh install + Email/Password with one-time `CM-XXXX-XXXX-XXXX` recovery code (no SMTP).** Fresh installs (`!hasCompletedOnboarding && xp == 0`) open `/onboarding` automatically (Language & Focus -> Link Chess.com/Lichess or Placement Test -> Player Card & 90-day Plan -> Create Account / Sign In / Start Instantly as Guest with lossless union merge).

| Option | User experience | Technical correctness | Risk | Cost |
|---|---|---|---|---|
| **A — Auto Onboarding + Email/Password + `CM-XXXX` recovery** | **good** | **good** | **good** | **good** |
| B — Auto Onboarding + external SMTP/Resend email delivery | good | good | mixed | mixed |
| C — Skip Onboarding, show Home banner | mixed | good | good | good |

- **Why B lost**: Adds external SMTP/DNS/SPF/DKIM dependencies, deliverability/spam risks, and recurring email-provider cost (`risk: mixed`, `cost: mixed`).
- **Why C lost**: Repeats the user's exact prior complaint that Flutter jumped straight into Home without prompting for account/handle setup (`ux: mixed`).
- **Trade-off accepted on A**: Best or tied on every axis; SMTP can be layered additively later without breaking existing accounts.

## Routine Choices

- **Q3 (`A`) — Branded Landing & Direct APK Download at `https://chess.digitbox.tech/`**: Serve an Apple-inspired bilingual HTML landing page at `GET /` displaying live `Stockfish 17` status, puzzle/opening counts, and a 1-tap direct download link (`GET /download/chessmind-latest.apk`) for the latest signed release APK.
- **Q4 (`B`) — Apple Obsidian Blue Default Palette**: Make **Apple Obsidian Blue** (`#000000` pure OLED background, `#1C1C1E` grouped elevated cards, `#0A84FF` iOS Blue primary, `#30D158` Apple Green accent, crisp `#F2F2F7` light mode) the default theme, while keeping Lotus Atelier Emerald, Royal Gold, and Walnut themes switchable in Settings.
- **Q6 (`A + B + C + D`) — Complete v7.1 Polish Bundle**: Fix all 4 corrupted SFX files (`check`, `game_win`, `game_loss`, `game_draw`), add the 30-second Offline Circuit Breaker, wire `LocalChessDb` into Play/Review/Courses and drop redundant `.gz` copies where safe, apply iOS-Premium grouped surfaces/typography/performance toggle, add captured-pieces + material-advantage strip (`+3`) in Play, render `MoveQualityBadge` SVGs in Review, add beginner Foundations quick cards, and wire SovereignEG Arabic/English AI Coach with outage warning.
- **Q7 (`A`) — AI Coach Placement Across All Analysis Screens**: Surface the «اسأل المدرب الذكي ✨ / Ask AI Coach» action inside Play (Coaching Mode), Game Review, Position Lab (FEN), and Lessons, backed by server-side FEN caching to conserve SovereignEG quota.

## Verified Facts

- **Corrupted SFX in v7.0 APK**: `check.mp3` (`14 B`), `game_win.mp3` (`17 B`), `game_loss.mp3` (`17 B`), and `game_draw.mp3` (`17 B`) contained HTTP 404 text strings instead of audio data; all other 13 SFX and all 48 neural voice clips (`ar/` + `en/`) are valid and stored uncompressed in the APK (compatible with Android `SoundPool.openFd`).
- **Onboarding skipped on v7.0**: `app_router.dart` hardcoded `initialLocation: '/home'`, bypassing `/onboarding` on fresh installs.
- **Offline latency gap**: `ChessMindApiClient._send()` had no offline cooldown/circuit breaker, retrying network calls on every move when offline.
- **Server profile verified live**: `chessmind-api` on `ssh fares` runs FastAPI + `Stockfish 17` at `0.24% CPU` and `487.9 MiB RAM`, confirming Python is not the latency bottleneck (~2–3ms vs 60–180ms in C++ Stockfish 17).
- **Root URL 404**: `GET https://chess.digitbox.tech/` returned `{"error":{"code":"NOT_FOUND"}}` because no root route was registered in `server/app/main.py`.

## Risks

- **SovereignEG API downtime or rate limits**: Mitigated by server-side FEN response caching (`OrderedDict` / SQLite cache), strict timeout (`15s`), and structured `AI_SERVICE_UNAVAILABLE` error rendering an actionable Settings button in Flutter.
- **Existing widget tests expecting `/home`**: Setting `initialLocation` to `/onboarding` for fresh installs requires seeding `'settings_onboarding_done': true` in existing Home/Responsive widget tests while adding a dedicated test proving fresh installs land on `/onboarding`.
- **Keeping `EcoDatabase` / `Courses` fallback compatibility**: Unit tests (`cc0_datasets_test.dart`, `v5_sharded_mega_data_test.dart`) test gzip asset decoding directly; therefore we keep essential fallback assets intact while avoiding eager gzip loading on Play/Review/Home startup.

## Deferred

- **SMTP transactional emails (verification / password reset links)**: Deferred until custom mail provider credentials and DNS records for `digitbox.tech` are supplied.
- **Rewriting the backend server in Rust**: Deferred; only worth revisiting if concurrent users scale into the thousands under tight RAM limits.

## Open Threads

- None — all 7 design questions were resolved cleanly with zero unresolved threads.
