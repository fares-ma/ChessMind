# ChessMind Unified Backend API Contract (`v1`)

**Contract Status:** Active (`v9.2.1`)  
**OpenAPI Authority:** [`openapi.json`](./openapi.json) (`OpenAPI 3.1.0`, FastAPI `2.2.0`)  
**Consumers:** `server/` (FastAPI + Stockfish + SQLite/FTS5), `chessmind/` (Flutter v9.2.1 — Android / iOS / Web), and `shared/etl/`.

---

## 1. Versioning, Base URL, Authentication & Isolation

### 1.1 Base URLs & Versioning
- **Base path:** `/v1`
- **Production server:** `https://chess.digitbox.tech` (exposed via `cloudflared` tunnel `digitbox-erp`)
- **Local Docker loopback:** `http://127.0.0.1:8090` (isolated bridge network `chessmind_default` on `ssh fares`, zero impact on `erpnext`, `vaultwarden`, `ohda`)

### 1.2 Authentication & Multi-Account Isolation
- **Primary Auth (`v2.2.0`):** `Authorization: Bearer <session_token>` (`cm_usr_*` for registered accounts, `cm_gst_*` for guest devices) issued by `/v1/auth/register`, `/v1/auth/login`, `/v1/auth/guest`, `/v1/auth/oauth/google`, `/v1/auth/oauth/apple`, `/v1/auth/recover`, and `/v1/auth/password/reset`.
- **Legacy / Service Auth:** `X-ChessMind-Key: <opaque-token>` (constant-time SHA-256 comparison mapped to isolated partitions `u1`, `u2`, `u3`).
- **Unauthenticated Public Routes:** `GET /`, `GET /v1/health`, `GET /v1/release`, `GET /v1/nnue/manifest`, `/download/*`, `GET /auth/lichess`, `GET /v1/auth/providers`, `GET /v1/games/share/{share_id}`, `GET /g/{share_id}`, and auth/recovery `POST` entrypoints (all IP rate-limited).
- **Failure responses:**
  - Missing or empty credentials -> **`401 Unauthorized`** with `error.code = "AUTH_MISSING"`.
  - Unknown, expired, or revoked credentials -> **`403 Forbidden`** (or `401` on login/OAuth) with `error.code = "AUTH_INVALID"` / `"INVALID_CREDENTIALS"`.
- **User Isolation:**
  - `/v1/sync` state is strictly partitioned per `user_id`, with SQLite `BEGIN IMMEDIATE` write serialization so concurrent devices never drop updates.
  - Rate limits are enforced per authenticated `user_id` and per verified client IP (via `CHESSMIND_TRUSTED_PROXIES`).

### 1.3 Correlation & Wire JSON Conventions
- **Correlation header:** Clients may send optional `X-Request-Id` (`1..128` chars). If omitted, the server generates a unique ID (e.g., `req_<uuid>`). Every response echoes `X-Request-Id` in HTTP headers, and all error payloads set `error.request_id` to that same value.
- **Wire JSON naming:** Strictly **`snake_case`** property names for all request and response objects.
- **Enum encoding:** Strictly **lowercase string enums** (never integer enums) on the wire (e.g., `"mistake"`, `"walnut_ivory"`, `"brilliant"`, `"beginner"`).
- **Date & time formats:**
  - Timestamps: ISO-8601 UTC (`YYYY-MM-DDTHH:MM:SSZ`, OpenAPI `format: date-time`).
  - Calendar dates: `YYYY-MM-DD` (OpenAPI `format: date`) for `last_trained_date`, `trained_dates[]`, `daily_activity` keys, `daily_checklist.date`, and `date_utc`.
  - Lotus SRS due time: `next_due_utc` as integer Unix epoch seconds (`>= 0`) for exact Lotus / MAUI parity.

---

## 2. Standard Error Payload, Timeouts & Offline-First Policy

### 2.1 Unified Error Envelope
All non-2xx responses return `Content-Type: application/json` with this exact structure:

```json
{
  "error": {
    "code": "ENGINE_BUSY",
    "message": "Engine worker pool is at capacity; please retry shortly.",
    "details": { "active_analyses": 2, "queue_depth": 6 },
    "request_id": "req_01J...",
    "retry_after_ms": 1500
  }
}
```

| Error `code` | HTTP Status | Description & Trigger |
|---|---|---|
| `AUTH_MISSING` | `401` | `X-ChessMind-Key` header is missing or empty |
| `AUTH_INVALID` | `403` | `X-ChessMind-Key` does not match any active key |
| `VALIDATION_ERROR` | `400` / `422` | Malformed JSON (`400`), or schema/bounds/parameter rule violation (`422`, e.g., `min_elo > max_elo`, missing XOR field `moves_uci`/`pgn`) |
| `INVALID_FEN` | `422` | Syntactically or legally invalid chess FEN |
| `INVALID_PGN` | `422` | Unparseable PGN or illegal move sequence in `pgn`/`moves_uci` |
| `TOO_MANY_PIECES` | `422` | `GET /v1/syzygy/probe` position contains `> 7` pieces |
| `NOT_FOUND` | `404` | Legal `<= 7`-piece position missing from upstream Syzygy tablebase, or unknown resource |
| `RATE_LIMITED` | `429` | Per-key rate limit exceeded |
| `ENGINE_BUSY` | `503` | Stockfish bounded queue full or engine worker restarting |
| `ENGINE_TIMEOUT` | `504` | Engine search or upstream Syzygy request exceeded server deadline |
| `UPSTREAM_ERROR` | `502` / `503` | Upstream Lichess tablebase/daily-puzzle failure |
| `INTERNAL_ERROR` | `500` | Unexpected server or SQLite failure |

**Mandatory `429` / `503` / `504` Retry Headers:**
- Every `429`, `503`, and `504` response **MUST** populate `error.retry_after_ms` (non-null integer `>= 0`) **AND** set the standard HTTP `Retry-After` header in integer seconds (`max(1, ceil(retry_after_ms / 1000))`).

### 2.2 Server Resource Envelope, Deadlines & Client Retry Policies
- **Server Hardware & Container Limits (`ssh fares`):**
  - Host CPU: Intel `Core m3-7Y30` (2 physical cores / 4 hardware threads), shared host RAM (~3.2–3.3 GiB free alongside `erpnext`, `vaultwarden`, `ohda`).
  - Docker limits: `mem_limit: 1280m`, Stockfish 17 NNUE bounded via `asyncio.Semaphore(2)`, `Threads=1`, `Hash=64` MB per worker, bounded wait queue.

| Operation | Server Processing Deadline | Client HTTP Timeout | Client Retry / Backoff & Offline-First Fallback |
|---|---|---|---|
| `GET /v1/health` | `1s` | `3s` | 1 retry after `500ms`; mark cloud status offline if unreachable |
| `GET /v1/puzzles/query`, `GET /v1/puzzles/daily`, `GET /v1/openings/search` | `3s` | `6s` | 1 retry on `5xx`/timeout (`500ms` + jitter); fallback to local compact offline slices (`puzzles_cc0`, `eco_openings`, `opening_shards`, cached daily puzzle) |
| `GET /v1/syzygy/probe` | `5s` (`4.5s` upstream + SQLite cache) | `7s` | 1 retry on `503`/`504`; offline fallback displays local engine evaluation (`> 7` pieces never sent to server) |
| `POST /v1/engine/analyze`, `POST /v1/engine/playout`, `POST /v1/engine/bot` | `8s` (queue wait + search) | `12s` | On `429`/`503`, respect `retry_after_ms` (max 1 retry if `<= 3000ms`); immediate fallback to local engine (`ChessMind.Core` C# Bitboard on MAUI, `libmultistockfish_light.so` / `LocalDartEngineService` on Flutter) |
| `POST /v1/engine/game` | `30s` (bounded multi-ply) | `40s` | No automatic retry on `504`; prompt/retry with `sample_rate >= 2` or local engine fallback |
| `POST /v1/sync`, `GET /v1/sync` | `5s` | `10s` | Idempotent! Exponential backoff `1s -> 3s -> 9s` (+ jitter) on `429`/`503`/network failure; persist local dirty flag and flush when back online |

---

## 3. Endpoint Specifications (All 11 Operations)

### 3.1 `GET /v1/health` (Unauthenticated)
- **Auth:** None (`security: []`).
- **Response `200 OK` (`HealthResponse`):**
  ```json
  {
    "status": "ok",
    "version": "1.0.0",
    "stockfish_ready": true,
    "stockfish_version": "Stockfish 17 NNUE",
    "puzzles_count": 155240,
    "openings_count": 320000,
    "syzygy_cached_count": 1240,
    "active_analyses": 0,
    "max_concurrent_analyses": 2,
    "server_time_utc": "2026-12-01T08:30:00Z"
  }
  ```
- **Degraded behavior:** If SQLite is healthy while Stockfish is restarting, return `200` with `status: "degraded"` and `stockfish_ready: false`. If SQLite itself is unreachable, return `503` (`ErrorEnvelope`).

---

### 3.2 `POST /v1/engine/analyze` (Auth Required)
- **Request (`EngineAnalyzeRequest`):**
  - `fen`: `string`, required, length `15..128`, valid FEN (`422 INVALID_FEN` otherwise).
  - `depth`: `integer | null`, optional, `1..18`, default `12`.
  - `movetime_ms`: `integer | null`, optional, `50..5000`, default `1200`.
  - `multipv`: `integer | null`, optional, `1..5`, default `1`.
- **White-Perspective Score Guarantee:** `eval_cp` and `mate_in` (both top-level and inside `lines[]`) are **always normalized to White's perspective** (`+` favors White, `-` favors Black, regardless of side-to-move in `fen`).
- **Response `200 OK` (`EngineAnalyzeResponse`):**
  ```json
  {
    "fen": "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1",
    "depth": 12,
    "eval_cp": 28,
    "mate_in": null,
    "best_move_uci": "e7e5",
    "pv": ["e7e5", "g1f3", "b8c6"],
    "lines": [
      { "rank": 1, "eval_cp": 28, "mate_in": null, "pv": ["e7e5", "g1f3", "b8c6"], "depth": 12 }
    ],
    "cached": false,
    "elapsed_ms": 185
  }
  ```
- **Errors:** `400`, `401`, `403`, `422` (`VALIDATION_ERROR`, `INVALID_FEN`), `429`, `503`, `504`.

---

### 3.3 `POST /v1/engine/game` (Auth Required)
- **Request (`EngineGameRequest`):**
  - **XOR Input:** Provide **exactly one** of:
    - `moves_uci`: `string[]`, `1..300` legal UCI moves from `initial_fen` (length `4..5` per move).
    - `pgn`: `string`, `1..32768` chars, valid PGN with `1..300` plies (`422 INVALID_PGN` if unparseable or `> 300` plies).
    - Providing both non-null, neither, or only a null value (`{"moves_uci": null}` / `{"pgn": null}`) returns `422 VALIDATION_ERROR`.
  - `initial_fen`: `string | null`, optional, `15..128` chars (default standard startpos).
  - `depth`: `integer | null`, optional, `1..14`, default `10`.
  - `movetime_ms`: `integer | null`, optional per sampled ply, `50..500`, default `120`.
  - `sample_rate`: `integer | null`, optional, `1..5`, default `1`.
- **Response `200 OK` (`EngineGameResponse`):**
  - `white_name`, `black_name`, `result` (`"1-0" | "0-1" | "1/2-1/2" | "*"`), `initial_fen`, `initial_eval` (`{ eval_cp, mate_in, best_move_uci, depth }`).
  - `plies[]` (`AnalyzedPly`): `ply` (`>=1`), `san`, `uci`, `fen_before`, `fen_after`, `mover_side` (`"w" | "b"`), `eval_before_cp`, `mate_before`, `eval_after_cp`, `mate_after`, `best_move_uci`, `centipawn_loss` (`>=0`), `classification` (`MoveClassification`), `sampled` (`bool`).
  - **`MoveClassification` enum (7 values):** `"brilliant"`, `"best"`, `"book"`, `"good"`, `"inaccuracy"`, `"mistake"`, `"blunder"`.
  - Accuracies (`0..100`): `accuracy_white`, `accuracy_black`, plus optional phase accuracies (`white_opening_accuracy`, `white_middlegame_accuracy`, `white_endgame_accuracy`, `black_opening_accuracy`, `black_middlegame_accuracy`, `black_endgame_accuracy`, nullable).
  - `first_theory_deviation`: `{ ply, expected_uci, played_uci, line_name } | null`.
  - `elapsed_ms`: `integer`.
- **Errors:** `400`, `401`, `403`, `422` (`VALIDATION_ERROR`, `INVALID_FEN`, `INVALID_PGN`), `429`, `503`, `504`.

---

### 3.4 `POST /v1/engine/playout` (Auth Required)
- **Request (`EnginePlayoutRequest`):**
  - `fen`: `string`, required, `15..128`.
  - `skill_level`: `integer | null`, optional, `0..20`, default `20`.
  - `movetime_ms`: `integer | null`, optional, `50..3000`, default `400`.
  - `explain`: `boolean | null`, optional, default `false`.
  - `mode`: `string | null`, optional, enum `["free", "advantage", "equal", "survive_25"]`, default `"free"`.
- **Response `200 OK` (`EnginePlayoutResponse`):**
  - `move_uci`, `move_san`, `eval_cp` (White-perspective), `mate_in` (White-perspective), `pv[]`, `elapsed_ms`.
  - `explanation_key`: `ExplanationKey | null` (guaranteed non-null when `explain=true`). Canonical values:
    `"checkmate"`, `"missed_forced_mate"`, `"allowed_forced_mate"`, `"hanging_piece"`, `"fork_attack"`, `"win_material"`, `"forcing_check"`, `"king_safety_castle"`, `"best_central_control"`, `"development"`, `"endgame_opposition"`, `"passed_pawn_push"`, `"positional_control"`, `"solid_capture"`, `"opening_book"`.
  - `explanation_params`: `{ best_san?, best_uci?, target_square?, piece_role?, cp_loss?, mate_in? } | null` for client-side AR/EN localization.
- **Errors:** `400`, `401`, `403`, `422` (`VALIDATION_ERROR`, `INVALID_FEN`), `429`, `503`, `504`.

---

### 3.5 `POST /v1/engine/bot` (Auth Required)
- **Request (`EngineBotRequest`):**
  - `fen`: `string`, required, `15..128`.
  - `elo`: `integer`, **required**, `400..2850`.
  - `movetime_ms`: `integer | null`, optional, `50..3000` (if omitted, server derives a difficulty-scaled movetime `120..1100` ms from `elo`).
- **Elo Calibration Algorithm (Mandatory Behavior):**
  - **`elo < 1320`** (below Stockfish's `UCI_Elo` floor of `1320`): Server configures Stockfish `Skill Level` (`round((elo - 400) / 100)`, clamped `0..10`) with **`MultiPV = 4`** and selects from candidate moves using **Boltzmann softmax sampling** (`temperature = max(18.0, (2050 - elo) * 0.11)`), filtering catastrophic blunders `> 350 cp` relative to best line when `elo >= 1100`.
  - **`elo >= 1320`**: Server configures `UCI_LimitStrength = true` and `UCI_Elo = clamp(elo, 1320, 2850)` (with full strength `Skill Level = 20` when `elo == 2850`).
- **Response `200 OK` (`EngineBotResponse`):**
  - `move_uci`, `move_san`, `eval_cp` (White-perspective), `mate_in` (White-perspective), `applied_elo`, `elapsed_ms`.
- **Errors:** `400`, `401`, `403`, `422` (`VALIDATION_ERROR`, `INVALID_FEN`), `429`, `503`, `504`.

---

### 3.6 `GET /v1/puzzles/query` (Auth Required)
- **Query Parameters:**
  - `theme`: `string?`, `maxLength: 256`. Single theme or comma-separated list across the 36-theme taxonomy. Multiple comma-separated `theme` tokens combine via **`OR` (union)** — i.e., a puzzle matches if its `themes[]` intersects **any** expanded canonical slug in the union of all tokens (required because all 145,240 Lotus puzzles originate from single-theme CSVs). Server **MUST** accept both camelCase (`discoveredAttack`, `backRankMate`, `xRayAttack`, `mateIn1`) and snake_case (`discovered_attack`, `back_rank`, `x_ray_attack`, `mate`) aliases and normalize/expand server-side per the canonical table below.
  - `min_elo`: `integer?`, `200..3200`, default `200`.
  - `max_elo`: `integer?`, `200..3200`, default `3200` (server enforces `min_elo <= max_elo`, else `422 VALIDATION_ERROR`).
  - `q`: `string?`, `maxLength: 100` (FTS5 search across puzzle ID, themes, tags).
  - `limit`: `integer?`, `1..100`, default `20`.
  - `offset`: `integer?`, `0..250000`, default `0`.
  - `seed`: `integer?` (optional deterministic ordering seed).
- **FROZEN CANONICAL PUZZLE MOVE RULE:**
  - **`fen` is ALWAYS the board position BEFORE `moves_uci[0]` (the opponent's setup move).**
  - **`moves_uci[0]` is played automatically to present the puzzle to the user; `moves_uci[1..]` is the alternating player/opponent solution.**
  - `moves_uci` always has `minItems: 2`.
- **`PuzzleItem.source` enum (3 values):** `"lotus"`, `"lichess"`, `"curated"`.
- **Canonical 36-Theme Taxonomy, Alias Map & Query Expansion (M1.3 / M2 / M3 / M4):**
  - Stored `PuzzleItem.themes[]` and `DailyPuzzleResponse.puzzle.themes[]` tags in SQLite and API responses contain **only** canonical lowercase `snake_case` slugs from the 36-theme set below (plus `mate_in1`..`mate_in3` normalized consistently; `mate_in_1`..`mate_in_3` are also accepted on input). Non-taxonomy Lichess phase/length tags (such as `"middlegame"`, `"short"`, `"crushing"`) are stripped/excluded or mapped to canonical slugs during ETL and daily-puzzle ingestion.
  - On `GET /v1/puzzles/query?theme=...`, the server splits on `,`, trims whitespace, converts camelCase (`([a-z0-9])([A-Z])` -> `$1_$2`) to lowercase `snake_case`, expands aliases/parent groups per the table below, and matches puzzles using **`OR` (union)** across all resulting canonical slugs:

| # | Canonical Slug | Lotus (24) | MAUI (24) | Flutter (24) | Accepted Input Aliases & Query Expansion |
|---|---|---|---|---|---|
| 1 | `advanced_pawn` | `advanced_pawn` | `advancedPawn` | — | `advanced_pawn`, `advancedPawn` -> `{advanced_pawn, promotion}` |
| 2 | `attraction` | — | — | `attraction` | `attraction` |
| 3 | `back_rank` | — | `backRank` | — | `back_rank`, `backRank`, `back_rank_mate`, `backRankMate` -> `{back_rank, back_rank_mate}` |
| 4 | `back_rank_mate` | — | — | `backRankMate` | `back_rank_mate`, `backRankMate`, `back_rank`, `backRank` -> `{back_rank_mate, back_rank}` |
| 5 | `bishop_endgame` | `bishop_endgame` | `bishopEndgame` | — | `bishop_endgame`, `bishopEndgame` |
| 6 | `capturing_defender` | `capturing_defender` | `capturingDefender` | — | `capturing_defender`, `capturingDefender` |
| 7 | `clearance` | `clearance` | `clearance` | `clearance` | `clearance` |
| 8 | `deflection` | `deflection` | `deflection` | `deflection` | `deflection` |
| 9 | `discovered_attack` | `discovered_attack` | `discoveredAttack` | `discoveredAttack` | `discovered_attack`, `discoveredAttack` |
| 10 | `double_check` | `double_check` | `doubleCheck` | `doubleCheck` | `double_check`, `doubleCheck` |
| 11 | `endgame` | — | `endgame` | `endgame` | `endgame` -> `{endgame, pawn_endgame, knight_endgame, bishop_endgame, rook_endgame, queen_endgame, queen_rook_endgame}` |
| 12 | `exposed_king` | `exposed_king` | `exposedKing` | — | `exposed_king`, `exposedKing` |
| 13 | `fork` | `fork` | `fork` | `fork` | `fork` |
| 14 | `hanging_piece` | — | — | `hangingPiece` | `hanging_piece`, `hangingPiece` |
| 15 | `interference` | — | — | `interference` | `interference` |
| 16 | `intermezzo` | `intermezzo` | `intermezzo` | — | `intermezzo` |
| 17 | `kingside_attack` | `kingside_attack` | `kingsideAttack` | `kingsideAttack` | `kingside_attack`, `kingsideAttack` |
| 18 | `knight_endgame` | `knight_endgame` | — | — | `knight_endgame`, `knightEndgame` |
| 19 | `mate` | `mate` | — | — | `mate` -> `{mate, mate_in1, mate_in2, mate_in3, back_rank, back_rank_mate, smothered_mate}` |
| 20 | `mate_in1` | — | `mateIn1` | `mateIn1` | `mate_in1`, `mateIn1`, `mate_in_1` |
| 21 | `mate_in2` | — | `mateIn2` | `mateIn2` | `mate_in2`, `mateIn2`, `mate_in_2` |
| 22 | `mate_in3` | — | `mateIn3` | `mateIn3` | `mate_in3`, `mateIn3`, `mate_in_3` |
| 23 | `opening` | — | — | `opening` | `opening` |
| 24 | `pawn_endgame` | `pawn_endgame` | — | — | `pawn_endgame`, `pawnEndgame` |
| 25 | `pin` | `pin` | `pin` | `pin` | `pin` |
| 26 | `promotion` | — | — | `promotion` | `promotion` -> `{promotion, advanced_pawn}` |
| 27 | `queen_endgame` | `queen_endgame` | — | — | `queen_endgame`, `queenEndgame` |
| 28 | `queen_rook_endgame` | `queen_rook_endgame` | — | — | `queen_rook_endgame`, `queenRookEndgame` |
| 29 | `quiet_move` | `quiet_move` | `quietMove` | `quietMove` | `quiet_move`, `quietMove` |
| 30 | `rook_endgame` | `rook_endgame` | `rookEndgame` | — | `rook_endgame`, `rookEndgame` |
| 31 | `sacrifice` | `sacrifice` | `sacrifice` | `sacrifice` | `sacrifice` |
| 32 | `skewer` | `skewer` | `skewer` | `skewer` | `skewer` |
| 33 | `smothered_mate` | — | — | `smotheredMate` | `smothered_mate`, `smotheredMate` |
| 34 | `trapped_piece` | `trapped_piece` | `trappedPiece` | `trappedPiece` | `trapped_piece`, `trappedPiece` |
| 35 | `x_ray_attack` | `x_ray_attack` | `xRayAttack` | `xRayAttack` | `x_ray_attack`, `xRayAttack` |
| 36 | `zugzwang` | `zugzwang` | `zugzwang` | `zugzwang` | `zugzwang` |
- **Response `200 OK` (`PuzzleQueryResponse`):**
  ```json
  {
    "total": 4566,
    "limit": 20,
    "offset": 0,
    "items": [
      {
        "id": "lotus_fork_1000_0042",
        "fen": "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3",
        "rating": 1119,
        "moves_uci": ["f1b5", "a7a6", "b5a4"],
        "themes": ["fork", "opening"],
        "source": "lotus"
      }
    ]
  }
  ```
- **Errors:** `401`, `403`, `422`, `429`, `500`.

---

### 3.7 `GET /v1/puzzles/daily` (Auth Required)
- **Frozen Move Rule:** Identical to `/v1/puzzles/query`: `puzzle.fen` is the board **BEFORE** `puzzle.moves_uci[0]` (setup move), and `puzzle.moves_uci[1..]` is the solution! When sourced from Lichess Daily Puzzle API, the server converts Lichess's PGN/initial ply so `moves_uci[0]` is the opponent's last setup move before the player moves.
- **Response `200 OK` (`DailyPuzzleResponse`):**
  ```json
  {
    "date_utc": "2026-12-01",
    "puzzle": {
      "id": "lichess_daily_2026_12_01",
      "fen": "...",
      "rating": 1520,
      "moves_uci": ["g3e2", "f3e2", "g1e1"],
      "themes": ["pin", "fork"],
      "source": "lichess"
    },
    "source": "lichess"
  }
  ```
- **`source` enum:** `"lichess" | "local_fallback"` (cached per UTC date in SQLite so offline/upstream outages still return a deterministic puzzle).
- **Errors:** `401`, `403`, `429`, `500`, `503`.

---

### 3.8 `GET /v1/openings/search` (Auth Required)
- **Query Parameters:**
  - `q`: `string?`, `maxLength: 120` (FTS5 search across `eco`, `name_en`, `name_ar`).
  - `fen`: `string?`, `15..128` chars (server validates FEN and normalizes to the 4-field key `board turn castling ep`).
  - `moves_uci`: `string?`, `maxLength: 512` (space-separated UCI moves from standard startpos).
  - `elo_band`: `EloBand?`, enum `["all", "under1400", "1400_1900", "1900_plus"]`, default `"all"`.
  - `limit`: `integer?`, `1..100`, default `25`.
  - `offset`: `integer?`, `0..1000000`, default `0`.
- **Response `200 OK` (`OpeningSearchResponse`):**
  ```json
  {
    "total": 142,
    "limit": 25,
    "offset": 0,
    "items": [
      {
        "fen": "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq -",
        "eco": "C20",
        "name_en": "King's Pawn Game",
        "name_ar": "افتتاح بيدق الملك",
        "elo_band": "1400_1900",
        "white_wins": 141800,
        "draws": 68900,
        "black_wins": 125300,
        "total_games": 336000,
        "avg_elo": 1655,
        "moves_uci": ["e2e4", "e7e5"],
        "top_moves": [
          {
            "uci": "g1f3",
            "san": "Nf3",
            "white_wins": 104200,
            "draws": 53100,
            "black_wins": 91400,
            "total_games": 248700,
            "avg_elo": 1680
          }
        ]
      }
    ]
  }
  ```
- **Errors:** `401`, `403`, `422` (`VALIDATION_ERROR`, `INVALID_FEN`), `429`, `500`.

---

### 3.9 `GET /v1/syzygy/probe` (Auth Required)
- **Query Parameters:**
  - `fen`: `string`, required, `15..128` chars. Must be valid chess FEN (`422 INVALID_FEN`) and contain **`<= 7` total pieces** (`422 TOO_MANY_PIECES` if `> 7`).
- **Response `200 OK` (`SyzygyProbeResponse`):**
  ```json
  {
    "fen": "8/8/8/8/8/4K3/4P3/4k3 w - - 0 1",
    "category": "win",
    "dtz": 15,
    "dtm": 27,
    "best_move_uci": "e3d4",
    "moves": [
      { "uci": "e3d4", "san": "Kd4", "category": "loss", "dtz": -14, "dtm": -26 }
    ],
    "cached": true
  }
  ```
- **`category` enum:** `"win"`, `"maybe-win"`, `"cursed-win"`, `"draw"`, `"blessed-loss"`, `"maybe-loss"`, `"loss"`, `"unknown"`.
- **Caching:** Cache hits are served directly from SQLite `syzygy_cache`; cache misses query `https://tablebase.lichess.ovh/standard?fen=...` with a `4.5s` timeout and persist the result in SQLite.
- **Errors:** `401`, `403`, `404` (`NOT_FOUND`), `422` (`INVALID_FEN`, `TOO_MANY_PIECES`), `429`, `502`/`503` (`UPSTREAM_ERROR`), `504` (`ENGINE_TIMEOUT`).

---

### 3.10 `POST /v1/sync` (Auth Required)
- **Request (`SyncPushRequest`):**
  - `schema_version`: `integer` (`1`), default `1`.
  - `client_app`: `"maui" | "flutter"`, required.
  - `device_id`: `string`, required (`1..128`).
  - `platform`: `"android" | "ios" | "windows" | "macos" | "linux"`, required.
  - `client_updated_at`: `string` (`date-time`), required.
  - `state`: `SyncState` (complete unified user state; see Section 4).
- **Response `200 OK` (`SyncPushResponse`):**
  - `schema_version`: `1`
  - `server_updated_at`: `string` (`date-time`)
  - `state`: `SyncState` (deterministically merged authoritative state)
  - `conflict_resolutions`: `ConflictResolution[]` (`{ field, winner, reason, server_value, client_value }`)
    - `winner` enum: `"server" | "client" | "merged"`
    - `reason` enum (10 values): `"monotonic_max"`, `"set_union"`, `"per_date_max"`, `"lww_newer_timestamp"`, `"lww_tie_breaker"`, `"streak_newer_date"`, `"clock_skew_clamped"`, `"tombstone_applied"`, `"cap_evicted"`, `"rule_precedence"`
- **Errors:** `400`, `401`, `403`, `422`, `429`, `500`.

---

### 3.11 `GET /v1/sync` (Auth Required)
- **Response `200 OK` (`SyncGetResponse`):**
  - `schema_version`: `1`
  - `initialized`: `boolean` (`false` when this `X-ChessMind-Key` has never pushed sync state yet)
  - `server_updated_at`: `string | null` (`date-time`)
  - `state`: `SyncState` (latest merged state, or canonical empty/default `SyncState` when `initialized: false`)
- **Errors:** `401`, `403`, `429`, `500`.

---

## 4. Unified `/v1/sync` Schema & Deterministic Merge Rules

### 4.1 Complete `SyncState` Schema (MAUI V10 <-> Flutter v6.0)

| Field | Wire Type | Semantics & Compatibility |
|---|---|---|
| `xp` | `integer` (`>= 0`) | Total player XP across lessons, puzzles, and training |
| `streak_score` | `integer` (`>= 0`) | Forgiving daily streak (`+1` active day, `-1` missed day, min `0`) |
| `last_trained_date` | `string \| null` (`YYYY-MM-DD`) | Client local calendar date of last recorded training activity |
| `trained_dates` | `string[]` (`YYYY-MM-DD`) | Active training dates, sorted ascending, capped to latest `90` days |
| `daily_activity` | `object<string, integer>` | Map of `YYYY-MM-DD -> activity_count` (`>= 0`) |
| `daily_checklist` | `DailyChecklist` | `{ date, opening_done, puzzle_done, play_done }` |
| `learned_lines` | `object<string, LearnedLineProgress>` | Map keyed by `line_id`. Carries **both** Lotus 0–10 SRS (`mastery_points` 0..10, `streak`, `next_due_utc` unix sec, `mistake_count`, `bucket` 0..2, `mastered`) **and** Flutter SM-2 (`repetitions`, `interval_days`, `ease_factor`, `total_reviews`, `correct_reviews`), plus `note` (`string \| null`), optional `lotus_updated_at` (`date-time \| null`), optional `sm2_updated_at` (`date-time \| null`), `updated_at`, `deleted` |
| `repertoire_ids` | `string[]` | Active opening line IDs in user's repertoire |
| `custom_lines` | `CustomOpeningLine[]` | User-created/imported opening lines (`id`, `eco`, `name_ar`, `name_en`, `player_side` `"w"\|"b"`, `category` `"open" \| "semi_open" \| "closed" \| "indian" \| "flank" \| "custom"`, `moves_uci[]`, `moves_san[]`, `idea_ar`, `idea_en`, `key_trap_ar`, `key_trap_en`, `difficulty` 1..3, `is_custom`, `updated_at`, `deleted`) |
| `custom_repertoire_moves` | `object<string, CustomMoveChoice>` | Map keyed by 2-field FEN `"{board} {side}"`: `{ fen_key, chosen_uci, chosen_san, original_uci, course_id, saved_at, deleted }` |
| `line_notes` | `object<string, LineNoteEntry>` | Map of `line_id -> { text, updated_at, deleted }` (independent of `learned_lines.updated_at`, mirrored to `learned_lines[line_id].note`) |
| `mistake_cards` | `object<string, MistakeCard>` | **Single canonical key format: `"{4field_fen}\|{best_move_uci.lower()}"`** where `4field_fen` is `"{board} {turn} {castling} {ep}"` (never SHA-256, never 6-field FEN, never random client `Guid`!). Server normalizes incoming map keys to this exact canonical format. Fields: `id`, `source_title`, `fen`, `best_move_uci`, `played_uci`, `played_san`, `best_san`, `explanation_ar`, `explanation_en`, `centipawn_loss`, `bucket` (`"mistake" \| "unsure" \| "mastered"`), `repetitions`, `added_at`, `updated_at`, `deleted` |
| `course_progress` | `CourseProgress` | `{ completed_lessons[], completed_checkpoints[], completed_foundations[], completed_cups[], lesson_steps{}, updated_at }`. Supports **both** legacy `ch1_l1`..`ch14_l3` / `ch_4` and Lotus `beginner_*` / `endgame_*` IDs |
| `endgame_progress` | `object<string, EndgameProgressItem>` | Map keyed by canonical endgame ID (preserving all 28 MAUI + 60+ Flutter/canonical IDs): `{ mastered: bool, attempts: int, updated_at }` |
| `solved_puzzles` | `string[]` | Deduplicated puzzle IDs solved by the user |
| `profile_stats` | `ProfileStats` | `{ puzzle_elo (400..2800), puzzle_elo_updated_at, puzzle_streak, best_streak, puzzle_rush_best, best_vision_score, games_reviewed_count, flash_reviews_completed, opening_xp, theme_stats{ theme: { attempts, solved } }, online_profile? (platform: "lichess" \| "chesscom"), saved_games[] (result: "1-0" \| "0-1" \| "1/2-1/2" \| "*", mode: "local" \| "ai" \| "lichess" \| "chesscom", required non-null updated_at) }` |
| `settings` | `UserSettings` | Portable UI & preferences (`additionalProperties: false` -> `422` on extra keys): `updated_at`, `locale` (`"ar" \| "en"`), `theme_preference` (`"dark" \| "light" \| "system"`), `board_theme` (`"walnut_ivory" \| "royal_obsidian" \| "lotus_warm" \| "classic_green" \| "lotus_slate" \| "classic_wood" \| "ocean_blue" \| "royal_amethyst" \| "olive" \| "wood2" \| "marble"`), `piece_style` (`"classic_staunton" \| "chessnut" \| "lotus_amber" \| "neo_modern" \| "cburnett" \| "staunty" \| "merida" \| "california" \| "maestro"`), `text_size` (`"normal" \| "large" \| "extra_large"`), `preferred_focus` (`"openings" \| "endgames" \| "foundations"`), `active_online_platform` (`"" \| "lichess" \| "chesscom"`), `lichess_username`, `chesscom_username`, `ai_provider` (`"none" \| "gemini" \| "openai" \| "claude" \| "custom_openai_compatible"`), `ai_model`, `ai_custom_endpoint`, and boolean/hour flags. **Explicitly excludes secrets/local paths** (`lichess_api_token`, `ai_api_key`, `has_ai_key`, `external_uci_*`) |
| `rank_progress` | `RankProgress` | `{ current_rank ("beginner" \| "novice" \| "apprentice" \| "adept" \| "graduate" \| "expert" \| "master" \| "grandmaster" \| "legend"), rank_index (0..8), passed_rank_tests, completed_cups[], updated_at }` |
| `player_card_rarity` | `PlayerCardRarity` | `{ tier_key ("base" \| "bronze" \| "silver" \| "gold" \| "blooming" \| "prismatic"), tier_index (0..5), updated_at }` |
| `training_plan` | `TrainingPlan` | `{ preferred_focus ("openings" \| "endgames" \| "foundations"), effective_elo (400..2800), skill_tier ("beginner" \| "improver" \| "intermediate" \| "club" \| "advanced" \| "master"), focus_domain ("opening" \| "tactics" \| "endgame" \| "conversion" \| "balanced"), daily_puzzle_goal (1..100), target_daily_minutes (5..240), target_daily_lessons (1..20), projected_elo_90d (400..3000), updated_at }` |
| `placement_result` | `PlacementResult` | `{ completed, score (0..5\|null), max_score (5), estimated_elo (400..2800\|null), starting_section, completed_at }` |
| `boss_progress` | `object<string, BossStageProgress>` | Monotonic per-stage map (`hex_king`, `alien_pawn`, `arcane_boss`, `alien_ufo`, `the_wall`): `{ unlocked, easy_won, medium_won, hard_won, best_turns }` |

### 4.2 Deterministic Per-Field Merge Rules (`POST /v1/sync`)

1. **Clock-Skew Clamping (Applied First):**
   - Before evaluating timestamps, clamp every incoming `date-time` timestamp (`client_updated_at`, `updated_at`, `lotus_updated_at`, `sm2_updated_at`, `saved_at`, `added_at`, `played_at`, `puzzle_elo_updated_at`, `synced_at`, `completed_at`) to `min(timestamp, server_now + 5 minutes)`.
   - If any timestamp was clamped, append `{ field, winner: "server", reason: "clock_skew_clamped", server_value, client_value }` to `conflict_resolutions[]`.
2. **Monotonic `max(server, client)` Counters:**
   - Applies to: `xp`, `profile_stats.best_streak`, `profile_stats.puzzle_rush_best`, `profile_stats.best_vision_score`, `profile_stats.games_reviewed_count`, `profile_stats.flash_reviews_completed`, `profile_stats.opening_xp`, `rank_progress.passed_rank_tests`.
   - Never regresses when an offline device syncs stale totals. If `client < server`, record `winner: "server"`, `reason: "monotonic_max"` in `conflict_resolutions[]`.
   - `profile_stats.theme_stats[theme]`: normalize keys to the canonical 36-theme `snake_case` slugs from Section 3.6 (folding any camelCase aliases onto the canonical key via `attempts = max(...)`, `solved = min(attempts, max(...))`), then merge `attempts = max(s.attempts, c.attempts)`, `solved = min(attempts, max(s.solved, c.solved))`.
3. **Sorted Set Unions (`server ∪ client`):**
   - Applies to: `solved_puzzles[]`, `repertoire_ids[]`, `course_progress.completed_lessons[]`, `course_progress.completed_checkpoints[]`, `course_progress.completed_foundations[]`, `course_progress.completed_cups[]`, `rank_progress.completed_cups[]`, `trained_dates[]` (lexicographically sorted ascending; **first** compute `unclamped_union` for Rule 5 `streak_score`, **then** if `len(unclamped_union) > 90` keep the newest `90` entries in the persisted `trained_dates[]` output and emit `reason: "cap_evicted"`).
   - `course_progress.lesson_steps[lesson_id]`: `max(server_step, client_step)` (treat omitted `lesson_steps` as `{}`), and `course_progress.updated_at = max(server.updated_at, client.updated_at)` (clamped).
   - `endgame_progress[id]`: `mastered = s.mastered || c.mastered`, `attempts = max(s.attempts, c.attempts)` (treat omitted optional `attempts` as `1`), `updated_at = max(s.updated_at, c.updated_at)`.
4. **Per-Date `max`:**
   - `daily_activity[date]`: `max(server[date], client[date])` for every `YYYY-MM-DD` key (`reason: "per_date_max"`).
5. **Streak & Daily Checklist:**
   - Compute `unclamped_union = sorted(set(server.trained_dates) | set(client.trained_dates))` (ordered ascending, `YYYY-MM-DD`, **prior** to Rule 3's 90-entry eviction cap).
   - `last_trained_date = max(d for d in [server.last_trained_date, client.last_trained_date, unclamped_union[-1] if unclamped_union else null] if d is not null)` (lexicographical `YYYY-MM-DD`, or `null` if all are `null`/empty).
     - Emit `ConflictResolution` for `last_trained_date` only if `last_trained_date != server.last_trained_date` or `last_trained_date != client.last_trained_date`: `winner: "server" | "client"`, `reason: "streak_newer_date"` when `server.last_trained_date != client.last_trained_date` and `last_trained_date` equals that side's value; otherwise `winner: "merged"`, `reason: "rule_precedence"`.
   - `streak_score` (commutative, retry-idempotent, preserving `> 90`-day and V9-migrated streaks via per-side bounded projection **before** Rule 3's 90-entry eviction cap):
     - Define `recompute_forgiving(dates)` over ascending unique `YYYY-MM-DD` dates: `score = 0`; for each date `d`, if `prev_d` exists set `score = max(0, score - max(0, (d - prev_d).days - 1))`, then `score += 1`.
     - Define `project_side(side, unclamped_union)` for each side in `(server, client)`:
       1. Let `side_dates = sorted(set(side.trained_dates))` and `eff_last = max(d for d in [side.last_trained_date, side_dates[-1] if side_dates else null] if d is not null)` (or `null` if both are empty/`null`).
       2. If `eff_last is null`, return `recompute_forgiving(unclamped_union)`.
       3. **Bounded within-window gap-fill (`[min_d, eff_last]`):** If `side_dates` is non-empty, let `min_d = side_dates[0]`, `s_win = [d for d in side_dates if d <= eff_last]`, and `u_win = [d for d in unclamped_union if min_d <= d <= eff_last]`, and set `score = side.streak_score + max(0, recompute_forgiving(u_win) - recompute_forgiving(s_win))` (restricting gap-fill to `>= min_d` prevents double-counting pre-window dates already evicted by the 90-entry cap); otherwise (`side_dates` empty, e.g., V9 fallback with `side.last_trained_date != null`), set `score = side.streak_score`.
       4. **Forward extension (`> eff_last`):** Set `prev_d = date(eff_last)`. For each `d_str` in `unclamped_union` with `d_str > eff_last`: `missed = max(0, (date(d_str) - prev_d).days - 1)`, `score = max(0, score - missed) + 1`, `prev_d = date(d_str)`.
       5. Return `score`.
     - Set `streak_score = max(recompute_forgiving(unclamped_union), project_side(server, unclamped_union), project_side(client, unclamped_union))`.
     - Emit `ConflictResolution` for `streak_score` only when `not (streak_score == server.streak_score == client.streak_score)`:
       - If `streak_score != server.streak_score` and `streak_score != client.streak_score`: `winner: "merged"`, `reason: "rule_precedence"`.
       - Else (`win` is the unique side whose `streak_score` equals the merged `streak_score`): `reason: "monotonic_max"` if `server.last_trained_date == client.last_trained_date`; `reason: "streak_newer_date"` if `win.last_trained_date == last_trained_date`; otherwise `reason: "rule_precedence"`.
   - `daily_checklist`: if `date` differs, take the checklist with the newer `date` (`reason: "lww_newer_timestamp"`); if `date` is equal, boolean OR (`opening_done`, `puzzle_done`, `play_done`) and emit `reason: "rule_precedence"` (`winner: "merged"`) if either side gained a flag.
6. **Per-Key LWW Maps, Cross-App Field Preservation & Tombstones:**
   - **`learned_lines[line_id]`**:
     - First check `deleted: true` tombstone using clamped `updated_at` (tie-break on equal `updated_at`: `server_wins`; if `deleted: true` wins by `updated_at` or tie, retain tombstone 90 days without resurrecting, `reason: "tombstone_applied"`).
     - **Monotonic counters**: `total_reviews = max(s.total_reviews, c.total_reviews)`, `correct_reviews = min(total_reviews, max(s.correct_reviews, c.correct_reviews))`, `mistake_count = max(s.mistake_count, c.mistake_count)`.
     - **Lotus 0–10 SRS group** (`mastery_points`, `streak`, `bucket`, `mastered`, `lotus_updated_at`): Choose from the side with newer `lotus_updated_at ?? updated_at` (the Lotus winner retains its `lotus_updated_at`; tie-break: `mastered` true > false, higher `mastery_points`, higher `streak`, server wins) — **except** a pure-Flutter SM-2 payload (`lotus_updated_at == null` and default uninitialized Lotus values `mastery_points == 0 && streak == 0 && bucket == 0 && !mastered`) MUST NOT overwrite a populated Lotus peer record (`mastery_points > 0 || streak > 0 || bucket > 0 || mastered || lotus_updated_at != null`).
     - **Flutter SM-2 group** (`repetitions`, `interval_days`, `ease_factor`, `sm2_updated_at`): Choose from the side with newer `sm2_updated_at ?? updated_at` (the SM-2 winner retains its `sm2_updated_at`; tie-break: higher `repetitions`, server wins) — **except** a pure-MAUI Lotus payload (`sm2_updated_at == null` and default uninitialized SM-2 values `repetitions == 0 && interval_days == 0 && total_reviews == 0`) MUST NOT overwrite a populated SM-2 peer record (`repetitions > 0 || interval_days > 0 || sm2_updated_at != null`).
     - **`updated_at` & `next_due_utc`**: Set `updated_at = max(server.updated_at, client.updated_at)` (clamped), and take `next_due_utc` from the SRS subsystem with the newer timestamp (`max(lotus_updated_at, sm2_updated_at)` or `updated_at`; on `lotus_updated_at == sm2_updated_at`, prefer server's active subsystem, or `max` if same side).
     - **Client preservation obligation**: Both MAUI V10 and Flutter v6.0 MUST preserve peer-populated SRS fields from the latest synced snapshot when pushing updates.
     - **`note`**: Derived/mirrored from `line_notes[line_id]` (see `line_notes` rule below).
   - **`mistake_cards`**:
     - Server normalizes every incoming key to the single canonical format `"{4field_fen}|{best_move_uci.lower()}"` (`board turn castling ep`, stripping halfmove/fullmove clocks; never SHA-256, never 6-field FEN, never random client `Guid`). If key normalization occurred, emit `reason: "rule_precedence"`. Intra-payload canonical-key collisions fold using the same LWW/tie-break rule before merging with server.
     - Compare clamped `updated_at`; tie-break: higher `bucket` (`"mastered" > "unsure" > "mistake"`), then higher `repetitions`, then `server_wins`. `deleted: true` tombstones win if newer (`reason: "tombstone_applied"`, retained 90 days).
     - Cap retained active cards at `120` ordered by deterministic sort `(bucket != "mastered" DESC, updated_at DESC, added_at DESC, canonical_key ASC)` (tombstones retained 90 days separately); emit `reason: "cap_evicted"` for evicted entries.
   - **`custom_repertoire_moves[fen_key]`**: per-key LWW by `saved_at` (`tie-break: server_wins` on equal `saved_at`); `deleted: true` tombstone wins if newer (`reason: "tombstone_applied"`).
   - **`line_notes[line_id]`**:
     - Stored as `LineNoteEntry` (`{ text, updated_at, deleted }`), merged **independently** by clamped `LineNoteEntry.updated_at` (decoupled from `learned_lines[line_id].updated_at`).
     - Tie-break on equal `updated_at`: active (`deleted: false`) non-empty `text` over empty/deleted, then server wins. Newer `deleted: true` tombstone wins (`reason: "tombstone_applied"`, retained 90 days).
     - **Clean Mirroring**: After merging `line_notes` and `learned_lines`, if `learned_lines[line_id]` exists, server sets `learned_lines[line_id].note` to `line_notes[line_id].text` when active and non-empty, or `null` when missing/deleted/empty. (Only when **neither `server.line_notes` nor `client.line_notes` already has an entry for `line_id`**, if a side's legacy payload populates `learned_lines[line_id].note` with non-empty text, server seeds that side's `line_notes[line_id] = { text, updated_at: learned_lines[line_id].updated_at, deleted: false }` per-side before merging `line_notes` and mirroring — preventing a stale client from resurrecting a server-side `deleted: true` tombstone.)
   - **`custom_lines[]`**: keyed union by `id` with per-item LWW on `updated_at` (`tie-break: server_wins` on equal `updated_at`; `deleted: true` tombstones retained 90 days; cap active lines at `80` ordered by `(updated_at DESC, id ASC)`, emitting `reason: "cap_evicted"`).
   - **`profile_stats.saved_games[]`**: keyed union by `id` with per-item LWW on **required non-null** `updated_at` (`tie-break: server_wins` on equal `updated_at`; `deleted: true` tombstone supported and retained 90 days so deleted games cannot resurrect; active games ordered by `(played_at DESC, updated_at DESC, id ASC)`, capped at `100` server-side emitting `reason: "cap_evicted"`).
7. **Timestamped Sub-Object LWW & Monotonic Rank/Rarity:**
   - **`profile_stats.puzzle_elo` (+ `puzzle_streak`)**: LWW by `puzzle_elo_updated_at` (fallback `client_updated_at` vs `server_updated_at` when `puzzle_elo_updated_at` is `null`, persisting the winning effective timestamp as `merged.profile_stats.puzzle_elo_updated_at`; tie-break `server_wins`). Clamped `400..2800`.
   - **`profile_stats.online_profile`**: LWW by `synced_at` (non-null beats null on tie).
   - **`settings`**: LWW by `settings.updated_at` (tie-break `server_wins`). Server **strictly rejects (`422 VALIDATION_ERROR`)** any unexpected additional properties (`additionalProperties: false`), including local secrets (`lichess_api_token`, `ai_api_key`, `has_ai_key`, `external_uci_*`).
   - **`rank_progress`**: `rank_index = max(server.rank_index, client.rank_index)` (`0..8`), keeping `current_rank` aligned to the canonical `LotusRankKey` for that max index (`0:beginner, 1:novice, 2:apprentice, 3:adept, 4:graduate, 5:expert, 6:master, 7:grandmaster, 8:legend`); `passed_rank_tests = max(server, client)`; `completed_cups = sorted_union(server, client)`; `updated_at = max(server.updated_at, client.updated_at)`. Emits `monotonic_max` / `set_union` if overridden.
   - **`player_card_rarity`**: `tier_index = max(server.tier_index, client.tier_index)` (`0..5`), keeping `tier_key` aligned to the canonical `PlayerRarityTier` for that max index (`0:base, 1:bronze, 2:silver, 3:gold, 4:blooming, 5:prismatic`); `updated_at = max(server.updated_at, client.updated_at)`. Emits `monotonic_max` if overridden.
   - **`training_plan`**: sub-object LWW by `updated_at` (tie-break `server_wins`).
   - **`placement_result`**: `completed: true` beats `completed: false` (emitting `reason: "rule_precedence"`); if both `completed: true`, non-null `completed_at` beats `null`, else LWW by `completed_at` (tie-break `server_wins`).
   - **`boss_progress[stage_id]`**: boolean OR on `unlocked`, `easy_won`, `medium_won`, `hard_won`, monotonic minimum positive `best_turns`, and sequential stage-unlock enforcement (`easy_won` on stage $N$ unlocks stage $N+1$).
8. **Conflict Audit Trail (`conflict_resolutions[]`):**
   - Every overridden scalar/sub-object or non-trivial merge emits `{ field, winner: "server"|"client"|"merged", reason, server_value, client_value }`.
   - Closed `reason` enum (10 values): `"monotonic_max"`, `"set_union"`, `"per_date_max"`, `"lww_newer_timestamp"`, `"lww_tie_breaker"`, `"streak_newer_date"`, `"clock_skew_clamped"`, `"tombstone_applied"`, `"cap_evicted"`, `"rule_precedence"`.

---

## 5. Client Mapping Appendix (`ChessMindMaui` V9/V10 & `chessmind` Flutter v5.0/v6.0)

### 5.1 `ChessMindMaui` (`cm_*` Preferences & C# Enums -> `/v1/sync`)

| MAUI `Preferences` Key / Property | C# Type / Enum | Canonical `/v1/sync` Path & Wire Encoding |
|---|---|---|
| `cm_opening_xp` (`OpeningXp`) | `int` | `state.xp` & `state.profile_stats.opening_xp` |
| `cm_daily_streak` (`DailyStreak`) | `int` | `state.streak_score` |
| `cm_daily_last_streak_date` | `string` (`yyyy-MM-dd`) | `state.last_trained_date` |
| `cm_trained_dates_json` (`TrainedDates`) | `HashSet<string>` | `state.trained_dates[]` |
| `cm_daily_activity_json` (`DailyActivityCounts`) | `Dictionary<string, int>` | `state.daily_activity` |
| `cm_daily_date`, `cm_daily_opening_done`, `cm_daily_puzzle_done`, `cm_daily_play_done` | `string`, `bool` x3 | `state.daily_checklist.{date, opening_done, puzzle_done, play_done}` |
| `cm_line_mastery_json` (`LineMastery`) + `cm_opening_srs_utc` + `cm_mastered_openings` | `Dictionary<string, MasteryProgress>` | `state.learned_lines[line_id]` (`points -> mastery_points`, `streak`, `next_due_utc`, `mistake_count`, `bucket`, `mastered`) |
| `cm_mastered_openings` | `HashSet<string>` | Also included in `state.repertoire_ids[]` & `learned_lines[id].mastered = true` |
| `cm_custom_eco_lines_json` (`CustomEcoLines`) | `List<EcoOpeningLine>` | `state.custom_lines[]` (`Side.White -> "w"`, `Side.Black -> "b"`, `"semiOpen" -> "semi_open"`) |
| `cm_custom_repertoire_json` (`CustomRepertoireMoves`) | `Dictionary<string, CustomMoveChoice>` | `state.custom_repertoire_moves[fen_key]` |
| `cm_line_notes_json` (`LineNotes`) | `Dictionary<string, string>` (+ local edit timestamps) | `state.line_notes[line_id]` (`{ text, updated_at, deleted }` mirrored to `learned_lines[line_id].note`) |
| `cm_mistake_cards_json` (`MistakeCards`) | `List<PersonalMistakeCard>` (`MistakeBucket`: `0,1,2`) | `state.mistake_cards[norm_key]` (`Mistake=0 -> "mistake"`, `Unsure=1 -> "unsure"`, `Mastered=2 -> "mastered"`) |
| `cm_completed_course_lessons`, `cm_completed_checkpoints`, `cm_completed_foundations`, `cm_completed_cups` | `HashSet<string>` x4 | `state.course_progress.{completed_lessons, completed_checkpoints, completed_foundations, completed_cups}` |
| `cm_mastered_endgames` | `HashSet<string>` | `state.endgame_progress[id] = { mastered: true, attempts: 1, updated_at }` |
| `cm_solved_puzzles` | `HashSet<string>` | `state.solved_puzzles[]` |
| `cm_puzzle_elo`, `cm_puzzle_streak`, `cm_best_streak`, `cm_best_rush_score`, `cm_best_vision_score`, `cm_games_reviewed_count`, `cm_theme_stats_json`, `cm_online_profile_json`, `cm_saved_games` | `int` / `Dictionary` / `List` | `state.profile_stats.*` |
| `cm_passed_rank_tests` + `LotusRankCatalog` | `int` + derived | `state.rank_progress.{current_rank, rank_index, passed_rank_tests, completed_cups}` |
| `PlayerRarityCalculator` | derived (`0..5`) | `state.player_card_rarity.{tier_key, tier_index}` |
| `cm_preferred_focus` + `SkillCalibrator` | `UserFocusOption` + derived | `state.training_plan.*` (`UserFocusOption`: `Openings->openings`, `Endgames->endgames`, `Foundations->foundations`; `ChessSkillTier`: lowercase) |
| `cm_proficiency_score` | `int?` (`-1` = null) | `state.placement_result` (`score`, `completed: score != null`) |
| `cm_is_arabic` | `bool` | `state.settings.locale` (`true -> "ar"`, `false -> "en"`) |
| `cm_theme_pref` (`AppThemePreference`) | `Dark=0, Light=1, System=2` | `state.settings.theme_preference` (`"dark"`, `"light"`, `"system"`) |
| `cm_board_theme` (`BoardThemeOption`) | `RoyalObsidian..RoyalAmethyst` + V10 `WalnutIvory` | `state.settings.board_theme` (`"royal_obsidian"`, `"lotus_warm"`, `"classic_green"`, `"lotus_slate"`, `"classic_wood"`, `"ocean_blue"`, `"royal_amethyst"`, `"walnut_ivory"`) |
| `cm_piece_style` (`PieceStyleOption`) | `ClassicStaunton..NeoModern` | `state.settings.piece_style` (`"classic_staunton"`, `"chessnut"`, `"lotus_amber"`, `"neo_modern"`) |
| `cm_text_size` (`TextSizeOption`) | `Normal=0, Large=1, ExtraLarge=2` | `state.settings.text_size` (`"normal"`, `"large"`, `"extra_large"`) |
| `cm_ai_provider` (`ExternalAiProvider`) | `None..CustomOpenAiCompatible` | `state.settings.ai_provider` (`"none"`, `"gemini"`, `"openai"`, `"claude"`, `"custom_openai_compatible"`) |
| `cm_active_platform`, `cm_chesscom_user`, `cm_lichess_user`, `cm_ai_model`, `cm_ai_endpoint`, booleans, `cm_daily_reminder_hour` | `string`, `bool`, `int` | `state.settings.*` (lowercase platform `"lichess"\|"chesscom"\|""`) |
| **EXCLUDED (Local Only):** `SecureStorage` AI key, `cm_ai_has_key`, `cm_external_uci_path`, `cm_external_uci_enabled`, `cm_external_uci_threads`, `cm_cached_online_games_json` | local secrets / desktop binary / ephemeral cache | **NEVER transmitted on `/v1/sync`** |

### 5.2 `chessmind` Flutter (`SharedPreferences` & Dart Enums -> `/v1/sync`)

| Flutter `SharedPreferences` Key / Field | Dart Type / Enum | Canonical `/v1/sync` Path & Wire Encoding |
|---|---|---|
| `stats_xp` | `int` | `state.xp` |
| `stats_daily_activity` | `Map<String, int>` | `state.daily_activity` (also populates `trained_dates[]`, `last_trained_date`, `streak_score` in v6.0) |
| `openings_sm2_cards` (`FlashCardProgress`) | `Map<String, FlashCardProgress>` | `state.learned_lines[line_id]` (`repetitions`, `interval_days`, `ease_factor`, `total_reviews`, `correct_reviews`, `next_due_utc`, plus v6.0 Lotus `mastery_points` 0..10 / `streak` / `bucket`) |
| `openings_repertoire_ids` | `List<String>` | `state.repertoire_ids[]` |
| `openings_custom_lines` (`OpeningLine`) | `List<OpeningLine>` | `state.custom_lines[]` (`'semiOpen' -> "semi_open"`, `side: 'w'\|'b'`) |
| `stats_lessons_done`, `stats_checkpoints_done` | `List<String>` | `state.course_progress.completed_lessons[]`, `completed_checkpoints[]` |
| `stats_endgames_done` | `List<String>` | `state.endgame_progress[id] = { mastered: true, attempts: 1, updated_at }` |
| `stats_puzzles_solved` | `List<String>` | `state.solved_puzzles[]` |
| `stats_puzzle_elo`, `stats_puzzle_streak`, `stats_best_streak`, `stats_puzzle_rush_best`, `stats_games_reviewed`, `stats_flash_reviews`, `stats_saved_games` | `int` / `List<SavedGame>` | `state.profile_stats.*` (`mode: 'chess.com' -> "chesscom"`; `played_at` & required non-null `updated_at` MUST be serialized in UTC ISO-8601 with trailing `Z` via `DateTime.now().toUtc().toIso8601String()`, never naive local time) |
| `settings_locale` | `'ar' \| 'en'` | `state.settings.locale` |
| `settings_theme` (`ThemeMode`) | `system=0, light=1, dark=2` | `state.settings.theme_preference` (`"system"`, `"light"`, `"dark"`) |
| `settings_board` (`BoardThemeOption`) | `green, brown, blue, olive, wood2, marble` (+ v6 `walnut_ivory`) | `state.settings.board_theme` (`"classic_green"`, `"classic_wood"`, `"ocean_blue"`, `"olive"`, `"wood2"`, `"marble"`, `"walnut_ivory"` — or exact slug with fallback) |
| `settings_piece` (`PieceSetOption`) | `cburnett, staunty, merida, chessnut, california, maestro` | `state.settings.piece_style` (`"cburnett"`, `"staunty"`, `"merida"`, `"chessnut"`, `"california"`, `"maestro"`) |
| `settings_sound`, `settings_haptics`, `settings_coords`, `settings_eval_bar`, `settings_voice_coach`, `settings_voice_auto_read`, `settings_cloud_eval`, `settings_lichess_user`, `settings_chesscom_user` | `bool` / `String` | `state.settings.*` |
| **v6.0 Ported Smart Features:** `mistake_cards`, `rank_progress`, `player_card_rarity`, `training_plan`, `placement_result`, `daily_checklist`, `best_vision_score`, `opening_xp`, `theme_stats`, `completed_foundations`, `completed_cups`, `custom_repertoire_moves`, `line_notes`, `daily_reminder_*`, `ai_provider/model/endpoint` | v6.0 models | Maps 1:1 to the corresponding `state.*` fields above |
| **EXCLUDED (Local Only):** `settings_lichess_token` (`lichessApiToken`), v6.0 BYOK AI API key in secure storage | local secrets | **NEVER transmitted on `/v1/sync`** |

### 5.3 `ChessCoachExplainer.ConceptTags` <-> `ExplanationKey` Mapping

| MAUI `ChessCoachExplainer.ConceptTags` (`ChessCoachExplainer.cs`) | Server `ExplanationKey` (`openapi.json`) | Notes |
|---|---|---|
| `"opening_book"` | `"opening_book"` | Book move in opening database |
| `"missed_mate"` | `"missed_forced_mate"` | Missed forced checkmate |
| `"walked_into_mate"` | `"allowed_forced_mate"` | Move allows forced checkmate |
| `"hanging_piece"` | `"hanging_piece"` | Left piece undefended/under-defended |
| `"fork"` | `"fork_attack"` | Double attack / fork |
| `"winning_capture"` | `"win_material"` | Captures undefended or higher-value piece |
| `"forcing_check"` | `"forcing_check"` | Forcing check seizing initiative |
| `"development"` | `"development"` | Healthy piece development |
| `"king_safety"` | `"king_safety_castle"` | Timely castling / king safety |
| `"endgame_technique"` | `"endgame_opposition"` | Endgame king activity & opposition |
| `"positional_control"` | `"positional_control"` | Solid coordination & key squares |

---

## 6. Post-Audit Security & Parity Updates (`2026-12`)

- **Authentication & Secrets:**
  - `POST /v1/auth/guest` issues `device_secret` on first device registration and verifies `device_secret` on repeat idempotent lookups (`403 DEVICE_SECRET_MISMATCH` on spoofed/mismatched collision). Passwords require `min_length=8`; OAuth email collision with an unverified account returns `409 EMAIL_REQUIRES_LOGIN`; `/v1/sync` malformed containers return `422 INVALID_SYNC_STATE`.
  - WebSocket `/v1/mp/ws/{game_id}` and `/v1/mp/lobby/ws` authenticate via **`Authorization: Bearer`** or first-frame `{"type":"auth","token":"<session_token>"}` (never `?token=` in query parameters), enforcing Origin checks, 5s handshake timeout, 16 KB max frame size, and 30 msg / 10s rate limits.
  - Recovery codes (`CM-XXXX-XXXX-XXXX`) use salted SHA-256 hashes (`s256$...`) with 5-attempt / 15-minute lockout; password reset emails dispatch non-blocking in `BackgroundTasks` with 60s cooldown.
- **Multiplayer & Engine:**
  - `EngineGameResponse` normalizes `mate_in == 0` checkmate evaluations cleanly, and `POST /v1/engine/game` exposes `initial_eval`, 6 phase accuracies, and `first_theory_deviation`.
  - Multiplayer enforces 45s move-1 abort timeout, 15m waiting-room expiry, symmetric Black increment (`pre_plies >= 2`), insufficient-material draw on flag, `len(moves_uci) >= 2` gating before recording rated Elo / weekly wins, max 3 outgoing challenges, `server_time_ms` clock sync, and `offer_rematch` / `accept_rematch` -> `rematch_started`.
- **OpenAPI Schema Export:** Run `python server/scripts/export_openapi.py` to regenerate [`openapi.json`](./openapi.json) from FastAPI.

---

## 7. Full `v2.2.0` / `v9.2.1` Endpoint Directory & Security Controls

### 7.1 Additional Route Groups (Beyond Section 3 Core 11)
| Group | Endpoints | Notes |
|---|---|---|
| **Auth & Accounts** | `POST /v1/auth/guest`, `POST /v1/auth/register`, `POST /v1/auth/login`, `GET /v1/auth/me`, `PATCH /v1/auth/profile`, `POST /v1/auth/change-password`, `POST /v1/auth/password/change`, `POST /v1/auth/recover`, `POST /v1/auth/password/forgot`, `POST /v1/auth/password/reset`, `GET /v1/auth/providers`, `POST /v1/auth/oauth/google`, `POST /v1/auth/oauth/apple`, `POST /v1/auth/logout`, `DELETE /v1/account`, `GET /auth/lichess` | Nonce verification enforced on Google/Apple tokens whenever present; PBKDF2 hashing deferred until after recovery/reset code verification; `dev_code` gated to local/dev non-SMTP only; `/auth/lichess` sets `Cache-Control: no-store`. |
| **AI Coach** | `POST /v1/ai/coach`, `POST /v1/ai/coach/stream` | Daily quotas per user/guest/IP with automatic refund on upstream errors; SSE streaming strips `<think>` blocks and caches normalized answers. |
| **Multiplayer** | `POST /v1/mp/rooms`, `POST /v1/mp/rooms/{room_code}/join`, `POST /v1/mp/queue/join`, `GET /v1/mp/queue/status`, `POST /v1/mp/queue/leave`, `GET /v1/mp/games/{game_id}`, `POST /v1/mp/games/{game_id}/action`, `GET /v1/mp/active`, `GET /v1/mp/history`, `GET /v1/mp/online`, `WS /v1/mp/lobby/ws`, `WS /v1/mp/ws/{game_id}` | `join_room` checks both joiner (`ALREADY_IN_GAME`) and host (`CREATOR_BUSY`); per-user WS cap (4 lobby / 4 game); 2s bounded `send_text` timeout; fair disconnect-grace deadline comparison; waiting-room expiry notifies & closes sockets. |
| **Social, Clubs & Friend Play** | `GET /v1/social/users/search`, `GET /v1/social/friends`, `POST /v1/social/friends/request`, `POST /v1/social/friends/{friendship_id}/respond`, `DELETE /v1/social/friends/{friend_user_id}`, `GET /v1/social/friends/{friend_user_id}/profile`, `GET /v1/social/leaderboard`, `GET /v1/social/clubs`, `POST /v1/social/clubs`, `GET /v1/social/clubs/{club_id}`, `POST /v1/social/clubs/{club_id}/join`, `POST /v1/social/clubs/{club_id}/leave`, `POST /v1/social/clubs/{club_id}/messages`, `GET /v1/social/boss-challenges`, `POST /v1/social/boss-challenges`, `POST /v1/social/boss-challenges/{challenge_id}/attempt`, `GET /v1/social/puzzle-shares`, `POST /v1/social/puzzle-shares`, `POST /v1/social/puzzle-shares/{share_id}/solve` | SQL-bounded leaderboard queries (`LIMIT` + targeted viewer rank); bounded stale-pruning on club chat rate limiter. |
| **Shared Games** | `POST /v1/games/share`, `GET /v1/games/share/{share_id}`, `GET /g/{share_id}` | PGN parsing & HTML rendering run off-loop; `GET /g/{share_id}` enforces IP rate limiting. |
| **Releases & NNUE** | `GET /`, `GET /v1/release`, `GET /download/chessmind-latest.apk`, `GET /download/chessmind-full.apk`, `GET /download/chessmind-lite.apk`, `GET /download/chessmind-arm32.apk`, `GET /v1/nnue/manifest`, `GET /download/nnue/nn-1a298aa575a0.nnue` | Release metadata automatically selects the newer `version_code` between `/data/release_meta.json` and bundled `/app/release_meta.json`. |

### 7.2 Production CORS & Proxy Hardening (`P2`)
- **CORS & WebSocket Origin:** Production defaults to `CHESSMIND_ALLOW_LOCALHOST_CORS=false` (only `CHESSMIND_CORS_ORIGINS`, default `https://chess.digitbox.tech`). Local development (`server/run_local.ps1`) sets `CHESSMIND_ALLOW_LOCALHOST_CORS=true`.
- **Trusted Proxies:** `X-Forwarded-For` is parsed right-to-left stopping at the first untrusted hop; if all hops are trusted proxies, the server falls back to `peer_host` rather than trusting the leftmost header entry.


