# ChessMind — عقل الشطرنج

> **Designed & Engineered by [Eng. Fares Mohamed (م. فارس محمد)](https://chess.digitbox.tech/#creator)**
>
> Live Website & Android Release: **[https://chess.digitbox.tech/](https://chess.digitbox.tech/)**

![ChessMind Showcase](server/app/static/hero_chess.jpg)

---

## Overview

**ChessMind** is a bilingual (**Arabic RTL + English LTR**), offline-first chess training platform engineered for **Android phones, 10-inch tablets, and iOS**. It pairs an Apple Obsidian iOS-inspired minimalist interface with a **native Rust FFI tactical engine**, **Stockfish 17**, a **built-in AI Chess Coach**, and an indexed local SQLite library.

### Highlights

- **Minimalist Adaptive UI (Phone + Tablet + Web Wasm)**: Apple Obsidian dark/light themes, Liquid Glass translucent bottom navigation, one-hand phone navigation, split-pane tablet analysis cockpit, and **Reduce Visual Effects** mode for steady 60fps on budget devices.
- **Native Rust Core (`chessmind_rs`)**: Sub-millisecond bitboard tactical motif detection (forks, pins, skewers, back-rank mates) and PGN/Chess.com/Lichess batch analytics via `dart:ffi`.
- **100% Offline-First + Zero-Wait Cloud Sync**: Local SQLite database (`chessmind_local.db` with 181,719 adaptive puzzles), embedded Stockfish 19 Full NNUE (with Light NNUE fallback), 77 studio audio assets (17 SFX + 60 bilingual neural voice coach clips in MSA `ar-SA` + English), and a 30-second offline circuit breaker.
- **Built-In AI Chess Coach + Full BYOK**: Zero-config server proxy powered by **`SovereignEG/Qwen3.8-27B-FP8`**, with full user freedom to configure **Google Gemini, OpenAI, Anthropic Claude, or any custom OpenAI-compatible API/model/endpoint** in Settings.
- **Structured Curriculum & Personal Analytics (`v8.9.0+17`)**: 162 interactive lessons across 14 chapters, Today's Workout daily habit loop + streak recovery, Personal Game-Driven Opening Repertoire, 64 canonical endgames with 7-piece Syzygy verification, 2,021,371 opening positions (`CMBOOK1`), 3-bucket mistake flashcards, and Chess.com / Lichess game import & analytics.

---

## Repository Structure

```text
Chess/
├── chessmind/                 # Flagship Flutter app (Android, iOS, Windows)
│   ├── lib/                   # Riverpod state, GoRouter, Apple Obsidian theme, features
│   ├── native/chessmind_rs/   # Native Rust FFI core (tactics + PGN analytics)
│   ├── assets/                # 77 SFX/Voice clips + local SQLite + curriculum packs
│   └── test/                  # Unit, widget, responsive, FFI & v8.9 parity tests
├── server/                    # FastAPI + Stockfish 19 backend & bilingual landing page
│   ├── app/                   # REST API (/v1/*), AI Coach proxy, landing.py, static assets
│   └── tests/                 # Pytest suite
├── shared/                    # OpenAPI contract, shared bilingual curriculum & ETL scripts
├── e2e_tests/                 # Flutter & contract E2E verification suite
├── docs/                      # Architecture & design specifications
└── .github/workflows/         # CI (Flutter + Rust + Server) & macOS iOS .ipa builder
```

---

## Quick Start

### 1. Flutter Mobile App (`chessmind/`)

```bash
cd chessmind
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter run
```

To build a signed Android release APK locally, provide your keystore environment variables (`CHESSMIND_STORE_PASS`, `CHESSMIND_KEY_PASS`, `CHESSMIND_KEY_ALIAS`) and place `chessmind-release.jks` in `chessmind/android/app/`:

```bash
flutter build apk --release --target-platform android-arm64,android-arm
```

### 2. Native Rust Core (`chessmind/native/chessmind_rs/`)

```bash
cd chessmind/native/chessmind_rs
cargo test
```

### 3. Running on iPhone (iOS) — No Mac Required

This repository includes an automated macOS workflow at [`.github/workflows/build-ios-ipa.yml`](.github/workflows/build-ios-ipa.yml):

1. Open the **Actions** tab on GitHub → select **Build iOS IPA (Unsigned)** → click **Run workflow**.
2. Download the `ChessMind-iOS-unsigned-ipa` artifact when the build finishes.
3. Install `ChessMind-v7.1-iOS-unsigned.ipa` onto your iPhone from Windows or macOS using **Sideloadly** or **AltStore** with your Apple ID.
4. On your iPhone, trust the developer profile under **Settings → General → VPN & Device Management**.

*(If you have a Mac with Xcode, simply run `flutter pub get && (cd ios && pod install)`, open `chessmind/ios/Runner.xcworkspace`, select your signing team, and press Run.)*

### 4. Backend Server (`server/`)

```bash
cd server
cp .env.example .env   # fill in your API keys & auth secret
docker compose up -d --build
docker exec chessmind-api pytest -q
```

---

## Author

**Eng. Fares Mohamed (م. فارس محمد)** — Official Designer & Developer of ChessMind.
Website: [https://chess.digitbox.tech/](https://chess.digitbox.tech/)
