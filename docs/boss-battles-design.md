# Boss Battles — Architecture & Implementation Design

**Status:** Implemented (Phases 1–3 Complete — All 5 Bosses Live; `/grill-with-docs` Q1–Q14)  
**Product Spec:** [`chess_mind_boss_battles_spec.md`](../chess_mind_boss_battles_spec.md)  
**Domain Glossary:** [`GLOSSARY.md`](../GLOSSARY.md#boss-battles)  
**Architectural Decision Records:**  
- [ADR-0007: Dedicated `BossBoardWidget` Instead of Extending `chessground`](adr/0007-dedicated-boss-board-widget.md)  
- [ADR-0008: Native Rust Boss Engine in `chessmind_rs` with Dart Web Fallback](adr/0008-rust-boss-engine-with-dart-web-fallback.md)  
- [ADR-0009: Offline-First Boss Battles Progression Integrated with `UserStats` and Cloud Sync](adr/0009-boss-battles-offline-first-progression-and-sync.md)

---

## 1. Summary & Goal

**Boss Battles** adds an original, IP-safe, 5-stage asymmetric single-player campaign inside **ChessMind** where the player abandons the traditional 16-piece army and controls a single custom **Boss Piece** (alone or paired with the white king) against a full standard 16-piece black army until legal checkmate. The 5 stages progress from clear tactical rules (`Hex King`, `Alien Pawn`) to resource/control mechanics (`Arcane Boss`, `Alien UFO`) and physical board manipulation (`The Wall`), across three difficulty tiers (`Blind Bot`, `Tactical Bot`, `Ability-Aware Bot`) for up to 15 stars.

---

## 2. Verified Codebase Facts

These facts were verified directly against the current repository:
- **Flutter App (`chessmind/pubspec.yaml`):** Targets Android (`full` and `lite` flavors per ADR-0005), iOS, Windows, and Web Wasm (`stockfish_bridge_web.dart`). Uses `dartchess ^0.15.0`, `chessground ^11.1.0`, `multistockfish ^0.7.1`, `flutter_riverpod ^3.5.0`, `go_router ^18.1.4`, `sqflite ^2.4.2`, `audioplayers ^6.8.1`, `flutter_svg ^2.1.0`.
- **Native Rust Core (`chessmind/native/chessmind_rs/`):** Zero-external-dependency crate (`cdylib`, `staticlib`, `rlib`) compiled via `build_rust.sh` for Android ARM64/ARMv7 and Windows x64, connected to Flutter via `dart:ffi` (`chessmind_rust_bridge_io.dart`) with a Web stub (`chessmind_rust_bridge_stub.dart`).
- **Engine & Board Constraints:** `multistockfish` (Stockfish 19) and `ChessBoardWrapper` (`chessground`) only accept standard chess FENs and the 6 canonical piece kinds; they cannot represent 14 `Alien Pawns`, `Frozen` pieces, `Cow` 1-square movers, `Arcane Shield` bounce-back, or an 8-square shared-HP `The Wall`.
- **Navigation Shell (`chessmind/lib/core/router/app_router.dart`, ADR-0004):** Strict 3-tab Lotus bottom navigation (`/train`, `/play`, `/games`). Secondary modes (`/multiplayer`, `/puzzles`, `/flash-positions`, `/playout`) are pushed routes.
- **Storage, Visuals & Sharing:** Progression lives in `UserStats` (`app_storage_models.dart`) and merges across devices via `server/app/sync_merge.py`. Theme settings include `BoardThemeOption` and `reduceVisualEffects`. Shareable PNG summaries reuse `share_card_service.dart`.

---

## 3. Locked Decisions Matrix (Q1–Q14)

| ID | Topic | Locked Decision | Rationale & Trade-off | ADR |
|---|---|---|---|---|
| **Q1** | Rules & AI Engine | Native Rust **Boss Engine** inside `chessmind_rs` + Dart fallback for Web | Eliminates FEN crashes, 0 MB extra engine bloat, ~2000+ ELO ability-aware search in ~150–180ms | [ADR-0008](adr/0008-rust-boss-engine-with-dart-web-fallback.md) |
| **Q2** | Board UI Widget | Independent **`BossBoardWidget`** reusing ChessMind board themes & `140ms` move glide | Full control over `The Wall`, `3×3` AoE previews, non-moving targeting, and status overlays without `chessground` conflicts | [ADR-0007](adr/0007-dedicated-boss-board-widget.md) |
| **Q3** | Navigation Placement | Featured card inside **Play (`/play`)** routing to `/boss-battles` | Preserves ADR-0004 3-tab bottom bar cleanliness on narrow Arabic/English mobile screens | — |
| **Q4** | Rollout Strategy | **3 Phased Vertical Slices** (P1: Core + Boss 1–2; P2: Boss 3–4 + Sync; P3: Boss 5 + Hard AI polish) | Validates FFI, board feel, and difficulty pacing early before tackling Wall physics | — |
| **Q5** | Progression & Sync | Offline-first inside `UserStats` + XP + `Streak Score` + `Player Card` badge + `sync_merge.py` | Integrates Boss Battles into ChessMind's core habit loop and preserves stars across devices | [ADR-0009](adr/0009-boss-battles-offline-first-progression-and-sync.md) |
| **Q6** | Rust/Dart Split | Rust = authoritative rules & AI on native; Dart fallback for Web; **Golden JSON Parity** tests | Avoids adding `wasm-pack` CI complexity while guaranteeing identical rules across native & Web | [ADR-0008](adr/0008-rust-boss-engine-with-dart-web-fallback.md) |
| **Q7** | Art, FX & Audio | High-res **PNG/WebP artwork** + standalone heavy animations + 4–5 new boss SFX + reused core SFX | Delivers maximum arcade spectacle and distinct boss identity (trades ~2–4 MB asset budget) | — |
| **Q8** | Undo & Post-Match | **Undo allowed on Easy only**; optional yellow Stalemate warning; **`Boss Battle Summary`** shareable PNG | Protects Medium/Hard star integrity while giving learners room on Easy; replaces Stockfish review | — |
| **Q9** | `The Wall` Edge Cases | Max **Rank 7** cap; backward move pushes Black (not King), blocked by White King; allied `Spear Knight` pushed forward & promoted at Rank 8 | Cleanly prevents Black King edge-crush paradoxes and backward-trap deadlocks | — |
| **Q10** | `Alien UFO` & `Arcane Boss` Edge Cases | UFO death stops Cow abduction (Cows stay); Arcane Shield bounces attacker on all tiers + free starting Shield on Easy only; abilities may break single-source check | Rewards bot for hunting the UFO, balances Easy vs Medium/Hard, and enforces consistent check resolution | — |
| **Q11** | `Hex King` & `Alien Pawn` Edge Cases | `Hex King` cycles `Knight→Bishop→Rook→Queen` after kill 12; `Hive March` promotes Rank-8 pawns to `Alien Beast` immediately; `En Passant` disabled for Alien Pawns | Predictable late-game scaling and clean cloning rules without En Passant anomalies | — |
| **Q12** | Assets on `Full`/`Lite` & `reduceVisualEffects` | Same optimized PNG/WebP assets (~2–4 MB) in both **`Full` and `Lite`**; honors manual `reduceVisualEffects` for shake/particles | Keeps `Lite` experience complete while still protecting low-end devices via manual toggle | — |
| **Q13** | XP Economy | First-time star XP: **`+100` (Easy) / `+200` (Medium) / `+350` (Hard)** (`3,250 XP` total); replays `+15 XP` (max 3/day); first daily match counts for `Streak Score` | Rewards skill mastery and daily play without enabling Easy-tier `Rank` farming | [ADR-0009](adr/0009-boss-battles-offline-first-progression-and-sync.md) |
| **Q14** | AI Calibration | Rust **Auto-Play benchmarks**: Easy (depth 2, blind), Medium (depth 4, tactical), Hard (depth 6 + Quiescence, ability-aware, `180ms` hard cap) | Ensures measurable separation between difficulty tiers and guaranteed responsive turn times | — |

---

## 4. System Architecture

### 4.1 Native Rust Boss Engine (`chessmind/native/chessmind_rs/src/boss_engine/`)

Because `chessmind_rs` has zero external crates, the Boss Engine is built as a self-contained Rust module (`mod boss_engine;`) with zero allocations on hot search paths where possible:

- **Core State (`BossGameState`):**
  - `board: [Option<BossSlot>; 64]` storing side (`White` / `Black`), piece kind (`Standard` + `HexKing`, `HexKnight`, `HexBishop`, `HexRook`, `HexQueen`, `AlienPawn`, `AlienBeast`, `ArcaneBoss`, `AlienUfo`, `WallSegment`, `SpearKnight`, `RoyalLancer`), and attached **`StatusEffect`** (`Frozen { turns_remaining: u8 }`, `Cow { turns_remaining: u8 }`, `Shield { hp: u8 }`).
  - Boss-specific counters: `kills: u8`, `queen_leap_cd: u8`, `hive_march_cd: u8`, `arcane_energy: u8` (0–20), `mothership_used: bool`, `wall_rank: Option<u8>`, `wall_hp: u8`, `turn_number: u16`, `black_castling_rights: u8`.
  - `position_history: Vec<u64>` (Zobrist hashes for 3-fold repetition draw detection).
- **C FFI Surface (exposed in `lib.rs` and bound in `chessmind_rust_bridge_io.dart`):**
  - `cm_boss_init_stage(stage_id, difficulty) -> *mut c_char` (JSON initial `BossGameState` + legal actions)
  - `cm_boss_legal_actions(state_json) -> *mut c_char` (`<0.1ms` per tap/drag; returns legal destination squares, ability targets, AoE preview tiles, and `causes_stalemate` flags for the yellow warning)
  - `cm_boss_apply_action(state_json, action_json) -> *mut c_char` (authoritative state transition, passive triggers, win/loss/draw status, visual event tags for animations/SFX)
  - `cm_boss_best_move(state_json, difficulty, time_budget_ms) -> *mut c_char` (Alpha-Beta + iterative deepening up to `180ms` cap, returning the chosen Black move + updated state)
  - `cm_boss_free_string(ptr)` (reusing existing string deallocation discipline in `chessmind_rs`).

### 4.2 Bot Difficulty Tiers & Evaluation (`Boss Difficulty Tier`)

| Tier | Search Budget | Behavior & Heuristics | Target Feel |
|---|---|---|---|
| **Blind Bot (Easy)** | Depth `2` + mild top-2 noise | Treats custom pieces by base material estimate; ignores `Queen Leap`, `Hive March`, `3×3 Arcane Blast` clusters, `Cow` timers, and `The Wall` push | Accessible onboarding; lets player enjoy boss power |
| **Tactical Bot (Medium)** | Depth `4` + capture ordering | Avoids leaving high-value pieces exposed to `Tractor Beam` or grouped inside `3×3` blast range when `arcane_energy >= 10`; avoids stepping directly into `Wall` edge-crush | Solid tactical test requiring ability timing |
| **Ability-Aware Bot (Hard)** | Iterative deepening up to Depth `6` + Quiescence + Transposition Table (`<=180ms`) | Full boss-aware evaluation: hunts original `Alien Pawn` on turns 1–4, pressures White King during `Queen Leap` / `Hive March` cooldowns, avoids feeding `Arcane` energy trades, targets `Alien UFO` before `Mothership Sacrifice`, jumps Knights behind `The Wall` | True mastery challenge for the 3rd star |

### 4.3 Dart Web Fallback & Golden Parity (`Q6`)

- `chessmind/lib/features/boss_battles/engine/boss_engine_client.dart` abstracts `BossEngineClient` behind conditional imports:
  - Native (`dart:ffi`): calls `chessmind_rs` inside `Isolate.run` for `bestMove` (keeping UI at 60fps) and synchronously for `<0.1ms` `legalActions`.
  - Web (`boss_engine_web.dart`): Dart implementation of identical state models, move generation, and depth-limited search.
- **Golden JSON Parity (`shared/boss_battles/parity_vectors.json`):** Contains canonical starting positions, mid-game ability triggers, and tricky edge cases for all 5 bosses; validated in both `cargo test` and `flutter test` on every CI run.

### 4.4 `BossBoardWidget`, High-Res PNG/WebP Art & Visual Effects (`ADR-0007`, `Q7`, `Q12`)

- **Widget Structure (`chessmind/lib/features/boss_battles/widgets/boss_board_widget.dart`):**
  - Renders 8×8 grid inheriting ChessMind's active `BoardThemeOption` and coordinate visibility settings.
  - Supports both drag-and-drop and tap-to-move with calibrated `140ms` glide (`viaDragAndDrop` skips re-animation, matching `ChessBoardWrapper`).
  - **Custom Layers (bottom to top):**
    1. Board squares + last-move tint.
    2. Legal move dots (green), enhanced/jump squares (gold/blue), active ability AoE preview (red/purple `3×3` or push lane), and optional **yellow Stalemate warning** highlight on moves that cause Black stalemate.
    3. Pieces & **The Wall** (8-column connected fortified sprite spanning `a<rank>..h<rank>` with shared `HP` bar).
    4. **Status Effect Overlays:** translucent ice crystal + turn counter (`2`, `1`) on `Frozen` pieces; `Cow` sprite + green abduction beam + countdown badge (`3`, `2`, `1`); `Shield 1 HP` aura on `Arcane Boss` / upgraded `Spear Knights`.
    5. **Heavy FX Layer:** screen shake (`Arcane Blast`, `Wall Push`), tractor beam laser, summon burst flash, freeze shatter. Respects `settings.reduceVisualEffects` when toggled manually by disabling shake/particles while keeping all functional badges and PNG art crisp.
- **Asset Budget (`Q7` + `Q12`):**
  - Crisp Staunton vector pieces (`assets/boss_battles/svg/*.svg` + `assets/audio/sfx/boss_*.wav`), keeping bundle footprint minimal across Android, iOS, and Web.

### 4.5 Navigation, Screens & Post-Game Flow (`Q3`, `Q8`)

- **Entry Point (`Q3`):** Prominent featured card in `PlayScreen` (`/play`) leading to `/boss-battles` (`BossMapScreen`). Does not alter the 3-tab bottom bar (`ADR-0004`).
- **Screen Flow:**
  1. **`BossMapScreen` (`/boss-battles`):** Vertical 5-stage progression map showing locked/unlocked state, 3 stars per stage (`0–15` total), difficulty selector (`Blind Bot` / `Tactical Bot` / `Ability-Aware Bot`), and **Start Battle**.
  2. **`BossBriefingSheet`:** Auto-opens before the player's first match on each boss (and via `?` in the HUD). Strictly 3 concise visual points: (1) Movement, (2) Abilities, (3) Main Weakness.
  3. **`BossBattleScreen` (`/boss-battles/play/:stageId`):** Top Status Bar (stage-specific resource: Kills/Cooldown, Swarm count `X/14`, Energy `0–20` + Shield, Cow count + Mothership status, Wall HP + Turn/Upgrade milestone), `BossBoardWidget`, Bottom **Active Ability Dock** (with cooldown/energy badges & tap-to-arm targeting), and **Undo button** (enabled **only on Easy / Blind Bot**; hidden/disabled on Medium & Hard).
  4. **`BossSummaryDialog` (`Q8`):** Dedicated **`Boss Battle Summary`** replacing Stockfish post-game review. Shows outcome, difficulty, stars earned, XP awarded, turns survived, captures, abilities triggered, and **Share PNG** via `share_card_service.dart` + **Instant Rematch** / **Next Stage**.

### 4.6 Offline-First Progression, XP Economy & Cloud Sync (`ADR-0009`, `Q13`)

- **`UserStats` Extension (`app_storage_models.dart`):**
  - `bossProgress: Map<String, BossStageProgress>` (`unlocked`, `easyWon`, `mediumWon`, `hardWon`, `bestTurns`, `stars`). Stage 1 (`hex_king`) starts `unlocked: true`; winning Stage $N$ on at least Easy unlocks Stage $N+1$.
  - `bossDailyReplayXpCount` & `bossDailyReplayDate` to enforce the 3/day replay cap cleanly offline.
- **XP & Streak Rules (`Q13`):**
  - First-time star awards: Easy `+100 XP`, Medium `+200 XP`, Hard `+350 XP` (`650 XP/stage`, `3,250 XP` max across 15 stars).
  - Replays of already-earned difficulty tiers: `+15 XP` (capped at `3` replays per calendar day).
  - Completing the first Boss Battle of the day increments **`Streak Score`** via existing `UserStats` streak logic.
  - **`Player Card`:** Displays a compact Boss Mastery pill (`X/15 ★`) alongside existing training stats.
- **Cloud Sync (`server/app/sync_merge.py`):**
  - Backward-compatible merge: missing `bossProgress` defaults to `{}`. Per stage: `unlocked = a.unlocked || b.unlocked`, `easyWon = a.easyWon || b.easyWon` (and `mediumWon`, `hardWon`), `stars = max(a.stars, b.stars)`, `bestTurns = min_nonzero(a.bestTurns, b.bestTurns)`.

---

## 5. Locked Per-Boss Edge Cases (Q9–Q11)

All universal rules from [`chess_mind_boss_battles_spec.md`](../chess_mind_boss_battles_spec.md) apply (legal checkmate only, no Turn-1 mate, active ability consumes turn, White King safety priority, standardized `Frozen`/`Cow`/`Shield` behavior), plus these settled edge cases:

1. **Stage 1 — `Hex King` (`Q11`):**
   - Summons cycle continuously after kill 12: kills `3, 6, 9, 12` spawn `Hex Knight → Hex Bishop → Hex Rook → Hex Queen`, then kills `15, 18, 21...` repeat the cycle from `Hex Knight`.
   - Summoned allies spawn next to the **White King** (nearest empty square by Chebyshev, then Euclidean distance, then square index) without displacing existing pieces. *(Changed 2026-12-10, see §5.1.)*
   - White has no castling; Black retains normal castling rights.
2. **Stage 2 — `Alien Pawn` (`Q11`):**
   - **`En Passant` is disabled** for Alien Pawns to prevent cloning conflicts.
   - During **`Hive March`**, pawns advance in front-to-back rank order without triggering `+1` Same-Row Cloning; any pinned pawn whose advance exposes the White King stays put; any pawn reaching **Rank 8 during `Hive March` promotes immediately to `Alien Beast`**.
   - Swarm cap is **14 Alien pieces** (`AlienPawn + AlienBeast`) total; above-cap moves/captures succeed normally without spawning new clones.
3. **Stage 3 — `Arcane Boss` (`Q10`):**
   - **Starting Shield:** Free `1 HP` Shield at match start on **Easy only**; `0` starting Shield on Medium and Hard.
   - **Shield Bounce:** Attacking a shielded `Arcane Boss` breaks the shield and bounces the attacker back to its origin square on **all 3 difficulty tiers**.
   - **Check Resolution:** `Frost Lock` and `Arcane Blast` may be used while the White King is in check *if and only if* the resulting board state leaves the White King completely out of check (e.g., freezing or blasting the sole checking piece).
   - **Friendly/King Immunity:** `Arcane Blast` (`3×3`) never harms or moves the Black King or White King.
4. **Stage 4 — `Alien UFO` (`Q10`):**
   - **UFO Death:** If Black captures the `Alien UFO`, all active `Cow` abduction countdowns stop immediately; existing Cows remain on the board as `Cow` pieces (1-square movers) for the rest of the match.
   - **Check Resolution:** `Tractor Beam` may target a checking piece (except King/Pawn) if transforming it into a 1-square `Cow` resolves the check on the White King.
   - **Mothership Sacrifice:** Triggers once if the White King is checkmated while the `Alien UFO` is alive: removes the UFO, relocates the White King to `e2` (or nearest unthreatened empty square), and places up to `3` white Rooks on the nearest empty squares around the king **filtering out placements that would cause immediate Black stalemate**.
5. **Stage 5 — `The Wall` (`Q9`):**
   - **Max Rank Cap:** `The Wall` advances no further than **Rank 7** (preventing any Black King edge-crush paradox while allowing Rank-8 crushing of other Black pieces).
   - **Allied `Spear Knights` Ahead:** Advancing `The Wall` pushes allied `Spear Knights` standing immediately in front of it forward 1 rank; if a pushed `Spear Knight` reaches Rank 8, it immediately promotes to **`Royal Lancer`**. (If a Black piece blocks a chain ahead of a pushed `Spear Knight`, the chain pushes normally off Rank 8 except Black King, which halts that file's chain—prevented by stopping the Wall or blocking only that file? With Wall capped at Rank 7, a Spear Knight on Rank 7 pushed forward enters Rank 8; if Black King sits on Rank 8 in that file, the Spear Knight stays behind/swaps to safe adjacent square rather than crushing Black King).
   - **Backward Retreat (`Q9`):** `The Wall` cannot move onto a rank occupied by the **White King**; if a **Black piece** (e.g., a jumped Black Knight) stands on the rank behind `The Wall` when it retreats, that Black piece is pushed backward 1 rank (and crushed if forced behind Rank 1, except the Black King which blocks retreat in that file).
   - **No Rank-8 summons:** `Summon Spear Knight` needs a front rank of 7 or lower. With `The Wall` on Rank 7 the summon is unavailable, because a Spear Knight on Rank 8 could never move. *(Changed 2026-12-10, see §5.1.)*

### 5.1 Rule changes — 2026-12-10 (P0 fixes)

Both engines (`boss_engine.rs` and `boss_engine_dart.dart`) changed together; `shared/boss_battles/parity_vectors.json` covers each change.

| Change | Before | After | Why |
|---|---|---|---|
| Gambit (`hex_king`) summon square | Next to the capture square (inside Black's camp) | Next to the White King | The start position had a forced mate in 2 on every difficulty (Queen Leap e2xe7+, then mate with the summoned Hex Knight). An exhaustive search now finds no forced mate within 4 White moves from the start. Vector: `gambit_hex_summon_spawns_next_to_white_king`. |
| Spear Knight summon on Rank 8 | Allowed when the Wall stood on Rank 7; the piece could never move | Not allowed | Removes a dead piece. Vectors: `the_wall_no_spear_summon_on_rank_8`, `the_wall_spear_summon_on_rank_7_still_legal`. |
| Bot tie-breaking and Easy noise | Fully deterministic: first best move in move order; Easy played the runner-up (within 90 cp) on even turn numbers | Seeded per match. `BossState.seed` (JSON `seed`, not part of the rules or the repetition hash) feeds a shared 32-bit mixer (`botRng`/`bot_rng`). Exact ties are broken by the seed on every tier; Easy plays the runner-up (within 90 cp, unique best move, not a mate) on a seeded coin flip | Games no longer repeat move for move; a given seed still reproduces the same game. Vectors: `bot_rng_vectors`, `root_choice_vectors`. |
| Free Play | Results were recorded: XP, stars, streak and unlocks | A battle started with the Free Play switch on records nothing; the summary shows "Free Play — no rewards" | The switch unlocks every stage, so rewards bypassed progression. |

---

## 6. Pros, Cons, Risks & Mitigations

### Pros
- Zero dependency on Stockfish FEN hacks; 100% crash-free across all custom mechanics and 14-pawn swarms.
- Native Rust search delivers genuine tactical & ability-aware challenge (`<=180ms`) with 0 MB engine bloat.
- Clean isolation from standard `Play`, `Review`, and `Puzzles` via `BossBoardWidget` and `/boss-battles`.

### Cons & Key Risks to Monitor
1. **Rust ↔ Dart Rule Drift (Web vs Native):**
   - *Mitigation:* `shared/boss_battles/parity_vectors.json` run by both `cargo test` and `flutter test` on every change.
2. **APK Size & Memory from PNG/WebP + Heavy Animations (`Lite` Edition):**
   - *Mitigation:* Compress sprites (`WebP` / quantized `PNG` under `4 MB` total), pre-cache only the active boss's assets, and honor `reduceVisualEffects`.
3. **AI Balance Skew (Easy too punishing or Hard too slow):**
   - *Mitigation:* Automated Rust Auto-Play test suite asserting win-rate bands per tier and strict `<180ms` move latency.
4. **Cross-Platform Native Build Regressions:**
   - *Mitigation:* Verify `build_rust.sh` (`aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-pc-windows-gnu`) and iOS staticlib builds in GitHub Actions on Phase 1 completion.

---

## 7. Phased Implementation Roadmap (Q4)

### Phase 1 — Core Engine, Board, Navigation & Bosses 1–2 (`Hex King`, `Alien Pawn`)
- Implement `boss_engine` core types, FFI bindings (`chessmind_rs` + `chessmind_rust_bridge_io.dart`), and Web Dart fallback (`Hex King` + `Alien Pawn`).
- Add `shared/boss_battles/parity_vectors.json` + `cargo test` + `flutter test` parity checks.
- Build `BossBoardWidget`, `BossMapScreen`, `BossBriefingSheet`, `BossBattleScreen`, `BossSummaryDialog`, and the `/play` featured card + `/boss-battles` GoRouter routes.
- Integrate Phase 1 PNG/WebP sprites, heavy FX (with `reduceVisualEffects` support), Easy-only Undo, and SFX.

### Phase 2 — Bosses 3–4 (`Arcane Boss`, `Alien UFO`) & Cloud Sync
- Implement `Arcane Boss` (Energy Pool `0–20`, `Frost Lock`, `3×3 Arcane Blast`, `1 HP` Shield bounce + Easy starting Shield) and `Alien UFO` (`Queen + Knightrider + Grasshopper`, `Tractor Beam`, 3-turn `Cow` abduction, `Mothership Sacrifice`) in Rust + Web Dart + parity tests.
- Add Boss 3–4 sprites, `3×3` AoE preview, green laser beam, ice overlays, and cow countdown UI.
- Extend `UserStats` (`bossProgress`, XP awards, 3/day replay cap, `Streak Score`), `Player Card` star badge, and `server/app/sync_merge.py` (+ `pytest` coverage).

### Phase 3 — Boss 5 (`The Wall`), Hard AI Calibration & Full Polish
- Implement `The Wall` (8-square shared `5 HP` entity, Rank-7 cap, forward/backward Bulldozer Push, `Spear Knights` + `Royal Lancer`, 5/10/15-turn upgrades) in Rust + Web Dart + parity tests.
- Calibrate `Blind` / `Tactical` / `Ability-Aware` search across all 5 stages via Rust Auto-Play benchmarks (`<=180ms`).
- Final animation/audio polish, responsive phone + 10" tablet + Arabic RTL layout verification, and full CI pass (`cargo test`, `flutter analyze`, `flutter test`, `pytest`).

---

## 8. Phase 2 (2026-12-11): boss characters, talk, Focus, review

Plan: `docs/IMPROVEMENT_PLAN.md`, Phase 2. **No rule changes**: both engines play exactly as before and `shared/boss_battles/parity_vectors.json` is unchanged. Everything below is Dart presentation code plus two read-only helpers in `boss_engine_dart.dart` (`pieceAttacksSquare`, extracted from `isSquareAttacked` with identical behaviour, and `analyzeBest` / `analyzeAction`, fixed-depth searches the bot never calls).

### 8.1 Framing
The player still controls the special piece (now called **your champion**: Gambit, Locust, Alchemist, Shepherd, Juggernaut). The Black army in each stage is led by a **boss character**, a comic chess piece drawn in Flutter (`characters/boss_character_art.dart`, `CustomPainter`, light/dark aware, one accent colour). Faces: neutral, happy, angry, shocked, defeated. A face change plays one short motion (bounce, shake, pop, slump); nothing loops.

| Stage | Boss (AR / EN) | Piece | Personality | Tactic taught |
|---|---|---|---|---|
| hex_king | الملك نعسان / King Snooze | king | lazy, leaves pieces loose | Fork |
| alien_pawn | الحصان طيّاش / Sir Tumble | knight | reckless | Promotion |
| arcane_boss | الفيل فشّار / Bishop Bluster | bishop | braggart | Pin |
| alien_ufo | عم طوبة / Uncle Brick | rook | stubborn | Skewer |
| the_wall | الملكة دراما / Queen Drama | queen | drama queen | Back rank |

### 8.2 Talk (facts only)
Lines live in `characters/boss_character.dart` (per boss) and `talk/boss_lines.dart` (shared reactions), each in Fusha, Egyptian and English, picked with `coachTextFor` (`settings.coachEgyptian`). The controller emits a line only after checking the fact on the board (`talk/boss_facts.dart`):
- After the player's move: the stage tactic (with the real targets), a phase change, a check, the piece just captured, or a caption of the ability event.
- After the boss's move: the piece it really captured (a move onto a White piece that is now Black), a check, a shield or wall hit, or a **new** threat ("Your X is under attack": Black has a legal capture of X if it were Black's move).
- Pre-battle: greeting + the tactic in one sentence (+ an adaptive note), skippable, tap to advance. Post-battle: one line by outcome, also shown in the summary.
- The HUD queues lines (1.4 s minimum each) and drops stale queued lines when a newer batch arrives.

### 8.3 Phases, Focus, adaptive difficulty
- **Phases** from Black's material (P1 N3 B3 R5 Q9, Cow 1; 39 at start): phase 2 at 26 or less, phase 3 at 13 or less. Each phase lifts the bot's **search tier** by one (`BossFacts.botTierFor`): Easy→Medium (cap), Medium→Hard. Hard is already the top tier. The "I play stronger" sentence is added only when the tier really rises.
- **Focus** (0–4): +1 capture, +1 check, +2 stage tactic. **Insight** (2): an arrow with the move `analyzeBest` picks. **Rewind** (3, Medium/Hard only; Easy keeps free Undo): undoes the last move and the reply; Focus after Rewind is `min(focus before that move, focus − 3)`, so it cannot be farmed.
- **Adaptive**: two rewarded losses in a row on a stage+tier turn off the phase lift for the next battles there (said in the intro and the stage sheet). A rewarded win resets it. Free Play and practice runs are not counted. Key: `boss_adapt_losses_<stage>_<tier>`. The stage sheet starts a player rated 1600+ with no star there on Medium.

### 8.4 After the battle
Each player move is judged with `analyzeBest` / `analyzeAction` (depth 2, Medium evaluation, no clock, so identical on every device) while the bot thinks. The summary shows the boss's outro line, the stage stars, the tactic and how often it was used, the **best move** (matched the engine's choice and gained the most since the previous move) and the **biggest mistake** (lost 150 cp or more against the engine's choice, with that choice shown; "no big mistake" otherwise). **Retry from your mistake** restarts from the position before that move as a practice run (no XP, stars, streak, unlocks or adaptive count). XP rules (Q13) are unchanged; Free Play still gives nothing.

### 8.5 Effects
Board effects are flat (no gradients): stage tactic = lines from the attacker to each target; Insight = an arrow drawn in 420 ms that stays until the next move; Rewind = the move's line running backwards. Existing ability effects are unchanged except the per-square ring, now a flat fill. `reduceVisualEffects` turns motion off.

### 8.6 Deep link
`/boss-battles?stage=<stageId>[&difficulty=easy|medium|hard]` opens the map with that stage's sheet (boss, lesson, champion, difficulty) already open. Unknown values are ignored. A locked stage shows the usual "win the previous stage" message.
