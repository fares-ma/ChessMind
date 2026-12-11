# ChessMind — عقل الشطرنج

> **Designed & Engineered by [Eng. Fares Mohamed (م. فارس محمد)](https://chess.digitbox.tech/#creator)**  
> **Live Website & Releases:** [https://chess.digitbox.tech/](https://chess.digitbox.tech/)

![ChessMind Showcase](server/app/static/hero_chess.jpg)

---

## Overview

**ChessMind** is a bilingual (**Arabic RTL & English LTR**), offline-first chess training app for **Android, iOS, and Web**. It pairs a calm, Apple Obsidian interface with **Stockfish 19 NNUE**, a **native Rust FFI core**, voiced game reviews, and an optional FastAPI cloud backend for live multiplayer and cross-device sync.

### At a Glance (`v9.0.0+18`)

| Component | Details |
|---|---|
| **Platforms** | Android (Phone & Tablet), iOS (iPhone & iPad), Web (Wasm) |
| **On-Device Engine** | Stockfish 19 Full Big NNUE (`~3600+ Elo`) + Light NNUE fallback |
| **Native Rust Core** | Zobrist position cache, bitboard tactical explainer, PGN analytics & Boss AI |
| **Offline Library** | `181,309+` puzzles · `983,404+` openings · `178` lessons · `268` endgame drills |
| **Voice & Languages** | Arabic (MSA `ar` + Egyptian `ar_eg`) & English offline voice review + TTS |
| **Optional Cloud** | Live Multiplayer (Chess960 + REST/WS), AI Coach (`Qwen`), Sync, Friends & Clubs |

---

## Key Features

- **Calm 4-Tab Workspace:** Clean navigation across **Learn** (Foundations, Openings, Endgames), **Puzzles**, **Play** (Bots, Boss Battles, Online), and **Games** (Review & Flashcards), plus a split-pane tablet layout and **Reduce Visual Effects** mode.
- **Auto-Coach & Game Review:** Links with **Chess.com** and **Lichess** (OAuth PKCE) or calibrates via an 8-position placement test, then breaks down games with phase accuracy, *Show Why* refutations, and voiced feedback.
- **Classic Staunton Boss Battles:** Multi-stage tactical bosses with focus abilities, adaptive difficulty, and friend score challenges.
- **100% Offline-First Core:** All puzzles, opening book (`CMBOOK1`), courses, endgames, Stockfish NNUE, and Rust analytics work with zero internet connection.
- **Live Multiplayer & Social Hub:** Private rooms, matchmaking, Chess960, authoritative clocks, friend leaderboards, clubs, and shareable web replay links (`/g/{id}`).
- **Built-In AI Coach + BYOK:** Zero-config cloud AI proxy with support for your own Gemini, OpenAI, Claude, or custom endpoint in Settings.

---

## Repository Structure

```text
Chess/
├── chessmind/                  # Flutter app (Android, iOS, Web)
│   ├── lib/                    # Riverpod state, GoRouter, UI features & chess core
│   ├── native/chessmind_rs/    # Native Rust FFI library (cache, coach, PGN, boss engine)
│   ├── assets/                 # Stockfish NNUE, SQLite DB, opening book, voice packs & SFX
│   ├── android/ & ios/         # Platform projects + MacBook setup script
│   └── test/                   # 570 unit, widget, parity & FFI tests
├── server/                     # FastAPI backend, Stockfish pool, landing page & Docker setup
│   ├── app/                    # REST + WebSocket APIs (/v1/*), sync merge, landing.py
│   └── tests/                  # Pytest suite
├── shared/                     # OpenAPI 3.1 contract, shared content packs & ETL tools
├── docs/                       # Setup & iOS/MacBook deployment guides
└── .github/workflows/          # CI pipelines (Flutter, Rust, Server, iOS IPA)
```

---

## Quick Start

### 1. Flutter App (`chessmind/`)

```bash
cd chessmind
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter run
```

Build a signed Android release APK (Full edition):

```bash
flutter build apk --release --flavor full --target-platform android-arm64
```

### 2. Run on a Real iPhone via MacBook

See the full step-by-step guide in [`docs/IOS_MACBOOK_RUN.md`](docs/IOS_MACBOOK_RUN.md), or run the automated Mac setup script directly:

```bash
bash chessmind/ios/prepare_iphone_mac.sh
open chessmind/ios/Runner.xcworkspace
```

> **No Mac?** Trigger **Build Personal iOS IPA** in GitHub Actions ([`.github/workflows/build-ios-ipa.yml`](.github/workflows/build-ios-ipa.yml)) to generate a `v9.0.0` unsigned `.ipa` for Sideloadly or AltStore.

### 3. Native Rust Core (`chessmind/native/chessmind_rs/`)

```bash
cd chessmind/native/chessmind_rs
cargo test
```

### 4. Backend Server (`server/`)

```bash
cd server
cp .env.example .env   # configure API keys & secrets
docker compose up -d --build
docker exec chessmind-api python -m pytest -q
```

---

## Author

**Eng. Fares Mohamed (م. فارس محمد)** — Designer & Developer of ChessMind  
Website: [https://chess.digitbox.tech/](https://chess.digitbox.tech/)
