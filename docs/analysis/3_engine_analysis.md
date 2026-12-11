# 3. Engines & Analysis — ChessMind vs Lotus Chess 4.0.6 (competitive teardown)

Scope: on-device engine, server engine, cloud eval, caches, game review (classification, accuracy, phases, highlights), move explanation, human-like opponents / playouts, game import, overall analysis ("systems"), stats tab.
Method: Lotus = string evidence from `libapp.so`, `libmako_sf.so`, `liblotus_ffi.so`, `libposition_cache.so`, DEX, `en.json` (line numbers below refer to the scratchpad `lotus_*_strings.txt` files). ChessMind = code read at HEAD + working tree (2026-12-10). Repo untouched (read-only).

Severity: **Critical / High / Med / Low**. Priority: **P0** (before next release) / **P1** (next cycle) / **P2**. Effort: **S** (≤1 d) / **M** (2–5 d) / **L** (1–3 wk).

---

## 0. Evidence corrections to the brief

* `liblotus_ffi.so` is **not** the move explainer. Its exports are `lc_abi_version, lc_new, lc_input, lc_in_buf, lc_out, lc_tick, lc_next_deadline, lc_view, lc_pgn, lc_free` (ffi_strings 481–490) and its error table is an online-play protocol ("hello required", "token expired", "takeback not available", "not watchable", "SeekList seq gap"… ffi_strings 360–361, 427). It is Lotus's Rust **online game client state machine**. Explanation lives in Dart (`explain_service.dart`, `explain_ffi.dart`, `move_explainer.dart`) plus server endpoints `card-text/v1/game` and `explanations/v1/feedback` (libapp 28659, 28663). What `explain_ffi.dart` binds to is not provable from strings (`evaluateExpression` appears in both Rust libs and looks like a toolchain artefact).
* `libposition_cache.so` is a Rust, file-backed, RW-locked KV store: `pc_open/pc_get/pc_put/pc_game/pc_rows/pc_stats/pc_clear/pc_free` (poscache 307–314), `src/cache.rs`, `pread64/pwrite64/ftruncate64`, JSON field names `depth pv fen k legal nodes now lines sf source cp mate line_depth` (poscache 229, 245+). So each cached position stores **multiple lines, the engine ("sf"), a source tag, node count and timestamp**, and there is a per-game index (`pc_game`, `pc_rows`). Dart side: "position cache: deep_evals copied in" (libapp 35916).
* `libmako_sf.so` = Stockfish (19, libapp 11059 "Stockfish 19"; NUMA/`LazyNumaReplicatedSystemWide` symbols = SF ≥17) wrapped in a **C ABI, not UCI text**: `mako_create/mako_go/mako_pause/mako_ponderhit/mako_perft/mako_legal_moves/mako_set_event_sink/mako_session_begin/mako_session_destroy_older/mako_load_network_fd|file|mem/mako_device_policy_get` (mako 16157–16208), validated config `threads 0..64`, `hash_mb 0..512`, `info_throttle_ms`, `multipv 1..256` (16158–16183), typed errors `MAKO_E_OOM, MAKO_E_BUSY, MAKO_E_UNSUPPORTED_CPU, MAKO_E_NET_LOAD` (8086–8095), UCI options incl. `UCI_ShowWDL`, `Syzygy*` (9504–9507, 9740–9742).

---

## 1. On-device engine (Lotus `device_engine` + mako vs ChessMind `lib/core/engine/**`)

### 1.1 Lotus approach
* Native C-ABI Stockfish 19 with structured event callbacks (`InfoShort/InfoFull/InfoIteration` std::function sinks, mako 8378–8391) → no stdout text parsing, throttled info (`info_throttle_ms`).
* NNUE loaded **by file descriptor / mmap** (`mako_load_network_fd: cannot map the descriptor`, 16187–16188) → zero-copy from the APK/asset, no 2–3× RAM peak.
* Engine runtime in Dart: `EngineConfig(threads:…)`, `EngineLease`, `EnginePriority`, `EngineSource`, `EngineBusyException`, `EngineOutOfMemoryException`, `EngineDisposedException`, `EngineStreamQuery`, `engineMb`, `enginesFor` (libapp 4813–4844, 25157, 25164). = a leased, prioritised, memory-budgeted engine pool.
* Device policy: `DevicePerformance`, `DevicePolicy`, `deviceFactor`, `device_power_channel` (libapp 4416–4417, 24532, 24540); DEX reads `isLowRamDevice`, `totalMem`, `isPowerSaveMode`, `batteryLevel`, `BATTERY_CHANGED` (dex 33950, 39531, 33975, 29405, 3448); native `mako_device_policy_get`.

### 1.2 ChessMind now
* `StockfishEngineService` over `multistockfish ^0.7.1` (pubspec) — UCI text over a stdout stream, one serial `Future` queue (`chess_engine_service.dart:901-911`), no priorities, no cancellation of queued work.
* Threads/hash: `processorCount>=6 ? 2 : 1` threads, 32/24 MB hash (`:800-801`). No RAM, power-save, thermal or battery input anywhere (grep: only `processorCount`).
* Big NNUE tried first if bundled/downloaded (`:806-837`), else Light (`:840-860`). NNUE is copied to disk (`nnue_asset_loader_io.dart`), SHA-256 now verified (`:104-130`).
* Bots: `<1320` Elo → MultiPV-6 Boltzmann; `>=1320` → `UCI_LimitStrength`+`UCI_Elo` with `go depth N movetime M` (`:1152-1216`).
* `HybridChessEngineService` (`:1585-1747`): Rust persistent cache → optional server → local. Rust cache is consulted **only in `evaluate`** (`:1626-1637`); `evaluateMultiPv` bypasses it entirely (`:1686-1721`).
* Mate-0 normalisation fixed (`:1375-1378`, `:1531-1534`); terminal checkmate handled (`:981-991`).

### 1.3 Gaps / defects
| # | Sev | Where | Finding |
|---|---|---|---|
| E1 | High | `chess_engine_service.dart:1686-1721` | MultiPV (used by every review ply, review panel, bots <1320) never reads or writes the persistent Rust cache → re-reviewing a game recomputes everything; only a 512-entry in-memory LRU helps. |
| E2 | High | `:901-911`, all callers | Single FIFO queue, no priority/lease: a review (N × 140 ms jobs), AutoBlunder deep scan (`auto_blunder_service.dart:668-679`), live eval bar (`play_controller.dart:1111-1128`) and coach double-eval (`:653-677`) all interleave with the bot move. No `stop` of superseded jobs (only timeouts). |
| E3 | High | `:791-867`, `nnue_asset_loader_io.dart` | No device budget: a 2–3 GB phone will load the 94 MB Big NNUE if present (QA M21 RAM peak), threads fixed by core count only, nothing reacts to power-save/thermal. Engine provider is global and never released (`:1796-1806`) → ~100 MB resident for the whole session. |
| E4 | Med | `:722`, `:774-789` | Any exception flips `_useFallback=true` for the whole session (QA M16) → silent drop to a depth-≤4 Dart engine (`:358`) that then feeds review/coach. User is not told. |
| E5 | Med | `:1004`, `:1082` | Cache keys use the full FEN incl. half/full-move counters → transpositions/repetitions miss (Rust cache correctly uses FEN-4, `pos_cache.rs:48`). |
| E6 | Med | `:1606` | Display name hard-codes "Stockfish 17 Cloud"; server Dockerfile falls back to Debian `stockfish` (older) without checksum → real version unknown; client SF19 and server SF17 evals are mixed in one cache (`game_review_service.dart:876-887`). |
| E7 | Low | `main.dart:155-157` | Rust cache flush (rewrite + `sync_all` of up to 32 768 entries, `pos_cache.rs:262-330`) runs synchronously on the UI isolate on every `inactive` (notification shade, permission dialog). |

### 1.4 Pro (beyond Lotus)
* **EngineBudget** computed once from `ActivityManager.isLowRamDevice/totalMem`, big-core count, `PowerManager.isPowerSaveMode`, `getCurrentThermalStatus` (API 29+), battery % → `{threads, hashMb, net: big|small, reviewMsPerPly, liveEvalHz}`; recomputed on `onTrimMemory`/thermal callbacks.
* **Priority scheduler with leases**: `interactive (bot/hint) > live-eval > review > background`; a higher-priority request sends `stop` to the running low-priority search and re-queues it (resume from cache). Expose "engine busy, analysing other game" like Lotus.
* **Zero-copy NNUE**: keep `.nnue` uncompressed in the APK (`noCompress`) and pass an fd/offset (needs a small fork of the plugin or own FFI, which you already have in `chessmind_rs`), or default low-RAM devices to the small net.
* **Idle release**: dispose Stockfish after 3 min with no engine work; re-init lazily (<300 ms with small net).
* Long term: replace UCI-text bridge by a C-ABI wrapper (like mako) inside `chessmind_rs` → structured info events, WDL (`UCI_ShowWDL`) for better win% than a cp sigmoid.

---

## 2. Server / cloud analysis (Lotus `server_analysis_result`, `cloud_eval_api`, `deep_evals` vs ChessMind `server/app/engine_pool.py`, `cloud_eval_service.dart`)

### 2.1 Lotus approach
* Three sources unified behind `EngineSource`: device, **own server** (`stockfish_server_analysis` = "{engine} Server Analysis", `ServerAnalysisResult.fromJson`, endpoints `analysis/single`, `analysis/batch` "Expected a JSON list from analysis/batch", libapp 21003–21006, 5030), **cloud evals** via their own proxy `cloudeval/v1/cloud_batch` and `evals/v1/batch|evals` (28660–28662) plus Lichess API.
* `DeepEvals` / `HiveDeepEvalStore` / `/deep_evals_imported` (4322–4323, 6105, 1536) = **pre-computed deep evaluations shipped/imported** and copied into the position cache.
* Quotas as a product lever: `daily_analysis`, `online_free_analysis_count` "Free analysis {count}/{total}", `paywall_title_analysis`, group perk "2x more free daily analyses", `local_analysis_counts` (libapp 23748, 31427; en.json).

### 2.2 ChessMind now
* `/v1/engine/analyze|game|playout|bot` (`main.py:800-825`), pool of `MAX_CONCURRENT_ANALYSES=2` workers, queue 12 (`config.py:61-62`, `engine_pool.py:118-126`), per-position in-mem LRU + DB eval cache (`engine_pool.py:222-290`).
* `analyze_game` holds **one worker for the whole game**, Threads 1, hard 27 s deadline (`:545`, `:574-575`).
* Client cloud review only when the user enables `useCloudServer` (`game_review_service.dart:1127-1159`, depth 12 / 140 ms).
* Lichess cloud-eval used **only** for the 3-line panel in review (`review_screen.dart:331-356`), not for the review itself.

### 2.3 Gaps / defects
| # | Sev | Where | Finding |
|---|---|---|---|
| S1 | High | `main.py:800-825` | No per-user rate limit or quota on engine endpoints (only global queue 12). One authenticated (or guest) client can pin both workers with `/v1/engine/game` (27 s each) → `ENGINE_BUSY` for everyone. |
| S2 | Med | `engine_pool.py:545-575` | Whole-game-per-worker + 27 s deadline: ~>190 plies at 140 ms always 504; no progress, no resumability, no cross-user position sharing at job level. |
| S3 | Med | `engine_pool.py:549`, `:500` | `chess.Board(fen)` without `chess960=True` (QA S18 still open). |
| S4 | Med | `engine_pool.py:663-674` vs `game_review_service.dart:468-493` vs `move_coach.rs:637-658` | Three different classifiers (see §3). Server has no brilliant/great; client maps unknown → `good` (`game_review_service.dart:845-854`). |
| S5 | Med | `server/Dockerfile:13-22` | SF17 avx2 download without SHA, apt fallback silently installs a different SF; version not returned in responses. |
| S6 | Low | `game_review_service.dart:825-884` | Server evals hydrated with **hard-coded depth 12** and written to the Rust cache as depth 12 regardless of real depth. |
| S7 | Low | `engine_pool.py:704-708` | `avg(..., 100.0)` → a side with zero sampled moves gets 100 % (QA). |

### 2.4 Pro
* **Analysis jobs**: `POST /v1/analysis/jobs {pgn|game_id, quality}` → job id; workers pull *positions* (not games) from a queue, dedupe against the DB eval cache across users, stream progress over SSE/WebSocket; client shows "waiting for other game" like Lotus but with ETA.
* **Opening deep-eval pack** (original): pre-compute SF19 depth-30 MultiPV-3 for the ~200 k most frequent positions of your ECO/opening DB, ship as a compressed table (or download on Wi-Fi) → first 10–15 plies of every review are instant and deeper than Lotus's on-device pass.
* Use Lichess `[%eval]` already embedded in imported Lichess PGNs (`evals=true`) and Lichess cloud-eval as free deep sources for review (rate-limited, 429 back-off, negative-cache 404).
* Unlimited local analysis is a **marketing advantage** vs Lotus's paywalled daily analyses — keep server analysis optional and quota'd, local unlimited.

---

## 3. Game review: classification, accuracy, phases, highlights (Lotus `review_builder/review_job/review_presentation/evaluation/game_phase/line_consistency` vs ChessMind `game_review_service.dart`, `review_screen.dart`, `move_coach.rs`, `engine_pool.py`)

### 3.1 Lotus approach
* Labels: `book_move, best_move, good_move, inaccuracy, mistake, blunder, brilliant_move, notable_move, engine_move` (en.json); `accuracy`, `accuracyForPosition`, `your_accuracy`, `progressAccuracy` (libapp 20678–20680, 41009).
* `ReviewJob/ReviewState/ReviewStatus/ReviewBatchQuery/reviewTimeout/reviewsOnOpen` (10108–10127, 37051–37062): a job model with timeout and status, one game at a time (`analysis_waiting_for_other_game`, `analysis_show_running`).
* `LineConsistency` (7105), `deepestLineIn` (24224), `GamePhase` + `phaseLimits` + `gamePhaseStyle` (5688, 35543, 26089), `OpeningAdvantage`/`advantageOutOfOpening`/"Gained an advantage in the {opening} of #{evaluation} pawns# by move #{move}#" (8470, 20878, en.json 382).
* User-visible `analysis_depth` "Depth {depth}" and `analysisDepth` setting (21008, 21013).

### 3.2 ChessMind now
* Local review: per ply `evaluateMultiPv(fenBefore, multiPv:2, depth:9, movetime:140)` (`game_review_service.dart:581-622`, depth/time from `:1166-1167`); evalAfter(i) = evalBefore(i+1) (good: consistent chain).
* Move accuracy = Lichess formula on win% drop (`:451-454`), game accuracy = **arithmetic mean** (`:739-744`); server also arithmetic (`engine_pool.py:704-708`).
* Classification by **centipawns only**: 15/45/110/240 (client `:487-492`), 15/25/80/200 (server `engine_pool.py:663-674`), hybrid win%+cp with `great` (Rust live coach `move_coach.rs:637-658`). `winDrop` parameter is passed but unused in `classify` (`:468-493`).
* Brilliant = best move with ≥220 cp gap to 2nd line after ply 6 (`:484-486`) → every forced recapture is "brilliant" (QA S17, still open).
* Phase accuracy displayed in the summary card is computed in the **widget** with a third formula `100·exp(-0.0038·cpl)` over ply buckets 16/40 and **both colours mixed** (`review_screen.dart:239-261`, used at `:785`); server-provided per-side phase accuracies (`whiteOpeningAccuracy`…) are parsed (`game_review_service.dart:937-942`) but never shown.
* Badges assume user = White unless told (`:747`), and `ReviewController.analyzePgn` never passes `userSide` (`:1163-1176`).
* Any failure (engine, network) → `errorKey: 'invalidPgn'` (`:1185-1188`).
* Highlights/badges with inline AR/EN strings (`:960-1072`).
* No user analysis-depth setting; no persisted review reports (grep: none) → AutoBlunder (`auto_blunder_service.dart:671-679`) and review re-analyse the same games.

### 3.3 Gaps / defects
| # | Sev | Finding |
|---|---|---|
| R1 | High | Phase accuracies mix both players and use a different formula than headline accuracy (`review_screen.dart:239-261`). A user's "Opening 92 %" may be mostly the opponent's moves. |
| R2 | High | Same game → different labels/accuracy depending on path (local / server / live coach). Three classifiers + four accuracy formulas (client headline, client phase, server, Rust coach `accuracy` field). |
| R3 | High | Pure-cp thresholds: +15 → +7 (cpl 800) is a "blunder" although still totally winning; 0.0 → −1.0 (cpl 100) is only "inaccuracy" though it flips the result chances. Chess.com/Lichess both judge on win-% loss. |
| R4 | Med | Brilliant inflation (S17). `isOnlyMove` = brilliant on server path (`:870`). |
| R5 | Med | Arithmetic game accuracy over-rewards long, quiet games; Lichess uses volatility-weighted + harmonic mean. Headline numbers will disagree with what users see on Lichess for the same game → credibility. |
| R6 | Med | 140 ms MultiPV-2 per ply on low-end phones gives depth ~8–10 → noisy "best" detection; no second pass for suspected mistakes (Lotus `line_consistency`). |
| R7 | Med | userSide default White (`:747`), error mislabelled as invalid PGN. |
| R8 | Low | Book detection only `i<12` with binary book, plus "`ply<=4 && cpl<=30` = book" (`:487`) — any 2nd move gets "book". |

### 3.4 Pro
* **One spec, three runtimes**: "CM-Eval v1" = win% model (prefer SF WDL when available), move accuracy, game accuracy (volatility-weighted + harmonic), per-side phase split (Lotus-like `phaseLimits`: opening = until both sides have developed/castled or ply 20; endgame = non-pawn material ≤ 13 per Lichess/SF definition), classification on Δwin% with cp guards, `great`(only-move), `brilliant`(sound material sacrifice: SEE<0 and still best ±Δ), `miss` (failed to punish opponent's mistake), `book`. Implement in Rust (`chessmind_rs`) → FFI for Android/iOS, Dart port for web/fallback, Python port for server; **one golden JSON fixture** executed in `cargo test`, `pytest`, `flutter test`.
* **Progressive review**: quick pass (budget ms/ply) → immediate report → background deep pass on plies with Δwin% > 5 % using `searchmoves best played` at the same depth (apples-to-apples), updating labels in place ("refined" badge).
* **Advantage out of opening** per game and per system (eval at end of opening phase), the Lotus "Gained an advantage … by move N" insight, but computed per side and aggregated over the archive.
* Rating-from-accuracy calibrated **per user** from their own rated games (regress accuracy/ACPL + opponent rating → rating) instead of the global ad-hoc curve `estimatePerformanceElo` (`:456-466`).

---

## 4. Move explanation (Lotus `explain_service/move_explainer/card_translation/move_options` vs ChessMind `move_explainer_service.dart`, `move_coach.rs`, AI coach)

### 4.1 Lotus
* `ExplainService`, `ExplainEvals`, `ExplainItem`, `ExplainAnswer`, `Explainer`, `explainedGrade`, `explainFailed`, `AnalysisExplanationPane`, `EvaluationFeedbackWidget` (libapp 5050–5056, 25336–25342, 2497, 4926); server `card-text/v1/game` and `explanations/v1/feedback`; honest fallback copy `explain_engine_info` ("the advantage only shows several moves later"); `MoveOptions`, `goodMaiaMoves` (7901, 28195) = **human-plausible good alternatives** shown as options; `line_book_*` "Tap here to get this line explained".

### 4.2 ChessMind now
* Template sentences per class (`move_explainer_service.dart:18-37`, `:359-668`), static single-position facts: hanging piece (`:197-236`), fork by moved piece (`:254-294`), missed/allowed mate (`:127-140`), plus Rust motif (pin/skewer/sacrifice) appended (`:39-55`). Bidi isolation for Arabic SAN (`:59-66`) — good.
* "Show Why" uses `evalAfter.pv.take(4)` or a fresh depth-10 search (`review_screen.dart:161-193`); Playout lab refutation re-searches **each ply at depth 3** and, if no move, plays **the first legal move** (`playout_and_position_lab_screen.dart:60-92`).
* LLM coach request only carries `fen, question, last_move, best_move, eval_text` (`server/app/models.py:335-341`) → no PV, motifs, or threats → hallucination risk.

### 4.3 Gaps
| # | Sev | Finding |
|---|---|---|
| X1 | Med | Explanations are static: no PV walk ("after …Nxe5 2.dxe5 Qxd1 you lose the queen"), no threat detection (what the opponent now threatens), no "why the best move was better". |
| X2 | Med | Fork detector counts defended equal-value pieces (`:280-283`) → false "fork" claims; hanging test ignores pins/x-rays. Claims are not engine-verified. |
| X3 | Med | Refutation lines inconsistent/weak (depth 3, first-legal fallback). |
| X4 | Low | No explanation feedback loop (Lotus has one); all copy inline AR/EN (no l10n keys like Lotus `card_translation`). |

### 4.4 Pro
* **Grounded explanation engine**: Rust `explain_facts(fen, played, best, pv_played, pv_best)` → JSON facts {material timeline along both PVs, first tactical event, null-move threat, motif verified by SEE, king-safety delta, phase}. Templates render facts via l10n keys; the LLM coach receives the same facts (never raw FEN only) and must cite them. Add 👍/👎 feedback stored server-side to rank templates.
* **Human move options** (beyond Lotus): show "what players at your rating usually play here" vs "best" using the human model of §5.

---

## 5. Human-like opponents & playouts (Lotus `maia_request`, `course/lotus_engine`, `playout_*`, `engine_judgement` vs ChessMind bots)

### 5.1 Lotus
* Maia: `MaiaRequest`, `MaiaResult.fromJson`, `MaiaModel`, `MaiaEngineType`, `MaiaOpponent`, `AnalyzedMaiaMove`, `randomMaiaMove`, `goodMaiaMoves`, model ids `maia_1`, `maia_1_1900`, `maia_3`, `maia_3_600`, `maia3`, "Lc0 with Maia Chess", "Error fetching Maia analysis:", "Cannot choose a Maia move from a finished position." (libapp 2516, 3374, 4882, 6960, 7527–7535, 28195, 31615–31620, 36460). No ONNX/TFLite in DEX → **inference is server-side** (JSON response).
* Playouts: `LotusEngine`, `LotusEngineOpponent`, `StockfishOpponent`, `PlayoutOpponent`, `PlayoutAdvantage`, `PlayoutMode`, `PlayoutPhase`, `PlayoutScore`, `EngineJudgement`, `judgeWrongMove`, "vs. Lotus Engine", "Playout reply failed" (7431–7432, 9203–9221, 4828, 30789).

### 5.2 ChessMind now
* 8 fixed bots (`chess_engine_service.dart:121-214`): <1320 → MultiPV Boltzmann (two near-duplicate implementations: `_selectHumanBoltzmannMove` `:263-317` and `HumanBotMoveSelector` `human_bot_selector.dart`), ≥1320 → `UCI_LimitStrength/UCI_Elo` with depth caps 7–15 and movetime 300–1100 ms (`:1183-1203`); server has a third copy (`engine_pool.py:407-495`). Book sampling for first 2–14 plies (`play_controller.dart:959-970`), fixed 320 ms cadence (`:953`, `:1017-1022`).
* Playout lab: opponent = best move of the user-move evaluation or server `skillLevel:16` (`playout_and_position_lab_screen.dart:244-257`); server `mode` (advantage/equal/survive_25) exists but client never sends it.
* No Maia / no human move model (grep `maia`: none).

### 5.3 Gaps
| # | Sev | Finding |
|---|---|---|
| H1 | High (product) | No human-like model: Boltzmann over SF MultiPV makes "random engine errors", not human errors (humans miss long-range moves, retreats, quiet moves; engines-with-noise drop pieces uniformly). This is Lotus's core claim "For humans. Not engines." |
| H2 | Med | Bot Elo labels are not measured: SF `UCI_Elo` is calibrated at long TC; with depth 7–13 and 300–850 ms caps the 1350–2200 bots are weaker than labelled; <1320 bots use an uncalibrated temperature. |
| H3 | Med | Three divergent selectors (client ×2, server ×1) → server and local bot of the "same" level play differently. |
| H4 | Low | Constant 320 ms reply cadence; no human think-time model; no "engine judgement" grading of playouts (only cp-drop ≥120 warning, `:231-238`). |

### 5.4 Pro (original work)
* **Own human-move model** ("CM-Human"): train small rating-conditioned policy nets (e.g. 6×64 residual or a transformer-lite, ≤5 MB int8) on the Lichess open database (CC0) in 100-Elo buckets 600–2000; export ONNX/TFLite; run on-device (no network, no GPL distribution issue). Maia weights/Lc0 are GPL-3.0 — usable server-side, but shipping them in the app requires care; Maia-2 licence must be verified before use. Target: move-matching ≥ Maia-1 level (~50 %) on held-out games per bucket.
* Hybrid opponent: human policy proposes top-k, SF vetoes only moves below a rating-dependent blunder budget (so a 1000 bot still blunders like a 1000 human, but plausibly).
* Human think-time model (complexity × clock) and "style" knobs (aggressive/solid) per bot persona.
* **Calibration harness** (server CLI): cutechess-style gauntlets of each bot vs anchored SF levels at the app's actual time budget; publish measured Elo ±CI and pin bot configs to it.

---

## 6. Caches (Lotus `position_caches`, `opening_cache`, `libposition_cache` vs ChessMind `pos_cache.rs`, Dart LRUs, server DB cache)

* ChessMind `pos_cache.rs`: FEN-4 FNV-1a 64-bit + secondary hash (`:48-96`), 32 768 entries (`:9`), depth-preferred replace (`:225-229`), single best line + PV, no engine/source/MultiPV/time field, flush on pause/inactive.
* Gaps: no MultiPV (E1), no source tag → SF19-local, SF17-server(depth faked 12) and Dart-fallback entries are indistinguishable; no per-game index (Lotus `pc_game/pc_rows`), so a whole game's review cannot be fetched in one call; no opening cache seeded with deep evals.
* Pro: v3 format `{lines[k], depth, nodes, engine_id, source(device|server|cloud|pack), ts}`, `get_game(game_id)` returning all plies, invalidate by engine_id, background flush off the UI isolate.

---

## 7. Game import (Lotus `request_chesscom/request_lichess/game_downloader/move_archive/played_positions/stored_games/games_key` vs ChessMind `online_import_service.dart`, `chess_accounts_service.dart`)

### 7.1 Lotus
Full archive model: `GameDownloader`, `StoredGames`, `UserGames`, `GamesKey`, `MoveArchive`, `PlayedPositions`, `PlayedOpponents`, `GameMovesFetch`, Lichess `games/export/_ids`, `games/user/`, `tournament/`, `game/export/` (libapp 28672–28677), chess.com `pub/player/`.

### 7.2 ChessMind now
* Lichess: `max`, `pgnInJson`, `opening` only (`online_import_service.dart:209-217`) — no `since`, no `evals`, no `clocks`, no `perfType`.
* Chess.com: last ≤12 monthly archives, non-429 error rethrows and drops what was already collected (`:250-270`).
* Sync limits 50 initial / **10 incremental** without a cursor (`chess_accounts_service.dart:494-495`, `:625-628`) → if the user played 11+ games since last sync, the gap is never filled.
* Persistence: `SavedGame` list **capped at 60** in SharedPreferences JSON (`app_storage.dart:823-833`) — imports can evict the user's own ChessMind games.
* `onlineProfileAnalyticsProvider` `ref.watch(settingsProvider)` (`online_analytics_service.dart:405-421`) → **any** settings change (sound, theme…) refetches profile + 40 games over the network.

### 7.3 Pro
SQLite (drift) archive: `games`, `positions(fen4, game_id, ply, side)`, `evals`; per-platform cursors (`since` ms for Lichess, last archive month + game url for chess.com); import Lichess `[%eval]`/`[%clk]`; time-control and rated filters; "you reached this position N times, scored X %" (Lotus `played_positions`) feeding repertoire and flashcards.

---

## 8. Overall analysis & opening systems (Lotus `overall_analysis_*`, `logic/system/*` vs ChessMind `pgn_analytics.rs`, `online_analytics_service.dart`)

### 8.1 Lotus
"Lotus is analyzing all your games"; systems = `{opening} as {side}` (`system_opening_with_side`), win rate per system, strongest ("carrying your Elo"), weakest ("drags you down"), focus recommendation, **Expected Elo Gain in the next 90 days**, plus generated courses from the user's systems (`system_line_generator`, `system_course_generation_failed`, `openings_intro_built_from_games_description`).

### 8.2 ChessMind now
* Rust `analyze_games_tsv_json` (`pgn_analytics.rs`): strongest/weakest = raw score rate with ≥2 games (`:167-195`), impact = `(wr−0.5)·games·16` (`:251`), **expected gain = 75 + 140·loss_ratio, and 110 when there are 0 games** (`:237-245`) — not data-derived.
* Dart builds the TSV with **ECO hard-coded `'A00'`** (`online_analytics_service.dart:181`) and missing ratings defaulted to 1200 (`:178-179`); Dart fallback (web) uses different rules (wins/games, ±8 impact, no expected gain) (`:238-349`).
* Only last 40 games (`:97`); opening names are full variation strings → fragmentation into many 1-game buckets.

### 8.3 Gaps
| # | Sev | Finding |
|---|---|---|
| O1 | High (trust) | "Expected Elo gain" is a constant-ish heuristic shown as an insight (110 with no games). |
| O2 | Med | No shrinkage/opponent-strength adjustment → a 2-game 100 % opening is "strongest". |
| O3 | Med | ECO lost (`A00`), variations not clustered into systems; web fallback contradicts native. |
| O4 | Med | No time-control separation (Lotus: "Your {time_control} rating"). |

### 8.4 Pro
* System = (side, ECO family/named system, first 6–8 plies cluster) over the whole archive; Bayesian-shrunk score (Beta prior at the user's overall score) and **Elo-adjusted performance** Σ(score − E(opp rating)); Expected gain = Σ_systems share × (target perf − current perf) × K, with a confidence band and the assumption stated in the UI. Add **"advantage out of opening"** (avg eval at end of opening from analyzed games) and "mistake hotspots" per system. Generate repertoire training (existing openings SM-2) from the weakest system.

---

## 9. Stats tab (Lotus `profile/stats/*`, `stats_*` strings)

Lotus: Rating Peaks ("Peak {rating} on {date}"), Your Rivals (≥2 games), Opening Performance with Win rate + **Impact** column, Best/Worst, averages, average opponent, "Above you" (en.json `stats_*`, `rating_peaks`).
ChessMind: rivals/opening stats/best wins/longest streak exist via Rust analytics; **no rating peaks / rating history** (grep: none), no impact column semantics tied to opponent rating, all limited to the last 40 fetched games.
Pro: peaks and curves per time control from Lichess `/api/user/{u}/rating-history` and chess.com per-game ratings from the archive; rival head-to-head with rating at the time; "best wins" weighted by rating gap; all computed locally from the archive (offline).

---

## 10. Task list (file-level)

| ID | Pri | Eff | Task | Files | Acceptance criteria |
|---|---|---|---|---|---|
| T1 | P0 | S | **Review correctness hotfix**: per-side phase accuracy (same formula as headline) and prefer server values; brilliant requires sound material sacrifice; detect `userSide` from linked handles/PGN names; engine failure → distinct `errorKey`; add `great` to `MoveClassification` | `review_screen.dart:239-261,785`; `game_review_service.dart:20-44,468-493,747,1163-1188` | Test: a game where only Black plays the opening shows White opening accuracy independent of Black; forced recapture is never brilliant; user as Black gets badges for Black; engine exception shows "analysis failed", not "invalid PGN". |
| T2 | P0 | L | **CM-Eval v1 unified spec** (win%, move/game accuracy with volatility-weighted+harmonic mean, Δwin% classification incl. great/brilliant/miss/book, phase limits) in Rust + Dart fallback + Python; delete the other formulas | new `native/chessmind_rs/src/eval_spec.rs` (+FFI in `lib.rs`), `lib/core/engine/eval_spec.dart`, `server/app/eval_spec.py`, `shared/contracts/eval_spec_vectors.json`; refactor `game_review_service.dart`, `engine_pool.py:653-708`, `move_coach.rs:637-658`, `review_screen.dart` | ≥40 golden vectors pass identically in `cargo test`, `pytest`, `flutter test`; same PGN reviewed locally/server/live yields identical labels and accuracy ±0.1. |
| T3 | P0 | M | **Persistent analysis store & cache reuse**: MultiPV in Rust cache (v3 format with source/engine_id), `evaluateMultiPv` read/write-through, persist `GameReviewReport` by game id, reuse in AutoBlunder/coach report; import Lichess `[%eval]`; use cloud-eval for opening plies | `pos_cache.rs`, `lib.rs`, `chess_engine_service.dart:1686-1721`, `game_review_service.dart`, `auto_blunder_service.dart:668-679`, `online_import_service.dart:209-217` | Re-opening a reviewed game < 300 ms with 0 engine calls; AutoBlunder on already-reviewed games makes 0 engine calls; cache stats show hit-rate > 60 % on second review. |
| T4 | P1 | M | **Engine scheduler**: priority lanes + leases + `stop` preemption, review job queue ("waiting for other game" + progress), retry native init after fallback with user-visible badge | `chess_engine_service.dart:712-1216`, `game_review_service.dart:1075-1210`, `play_controller.dart` | Bot move p95 ≤ moveTime+150 ms while a review runs; second review queues not cancels; after a transient native failure the next request retries native (QA M16 closed). |
| T5 | P1 | M | **Device budget & battery**: Kotlin channel (low-RAM, totalMem, power-save, thermal, battery) → `EngineBudget`; small net on <3 GB; idle dispose after 3 min; flush cache off UI isolate and only on `paused/detached` | `MainActivity.kt`, new `lib/core/engine/engine_budget.dart`, `chess_engine_service.dart:791-867`, `nnue_asset_loader_io.dart`, `main.dart:154-179` | 2 GB emulator: full review without OOM; power-save mode halves engine CPU time (measured); app background RSS drops by ≥80 MB after idle; no frame > 32 ms on `inactive`. |
| T6 | P1 | L | **Human-like opponent model (original)**: train rating-bucketed policy nets on Lichess DB (CC0), on-device ONNX/TFLite inference, SF blunder-budget veto, human think-time; one shared selector (delete duplicates) | new `native/chessmind_rs/src/human_policy.rs` or `lib/core/engine/human_policy_service.dart`, `play_controller.dart:951-1040`, `human_bot_selector.dart`, `chess_engine_service.dart:263-317`, `engine_pool.py:407-495`; training scripts in `tools/human_model/` | Move-match ≥ 45 % on held-out games per bucket (600–2000); model ≤ 6 MB; inference ≤ 30 ms on a 2019 mid-range phone; blind test: testers can't beat "is it human?" above chance at 1200. |
| T7 | P1 | M | **Bot Elo calibration harness** and re-label bots with measured Elo ± CI at the app's real time budget | `server/tools/calibrate_bots.py`, `chess_engine_service.dart:121-214` | Report per bot (≥400 games each); labels within ±75 Elo of measurement. |
| T8 | P1 | M | **Server analysis jobs & hardening**: position-level job queue with SSE progress, per-user/IP quotas on `/v1/engine/*`, Chess960 flag, pinned SF19 binary with SHA-256, engine version in every response | `server/app/engine_pool.py`, `main.py:800-825`, `config.py`, `models.py`, `server/Dockerfile` | Load test: 10 concurrent users reviewing 120-ply games all complete, none > 60 s; one user cannot exceed quota; 960 game with castling analyses; response contains `engine: "Stockfish 19 <sha>"`. |
| T9 | P1 | L | **Grounded explanation engine v2** (PV walk, threats, SEE-verified motifs, l10n keys) + LLM coach receives facts + feedback endpoint; fix refutation lines (single consistent PV, no first-legal fallback) | `native/chessmind_rs/src/move_coach.rs` (new `explain_facts`), `move_explainer_service.dart`, `review_screen.dart:161-193`, `playout_and_position_lab_screen.dart:60-92`, `server/app/models.py:335-341`, new `/v1/explanations/feedback` | 100 curated positions: ≥90 % of explanations judged correct by a 1800+ reviewer; zero "fork" claims on defended equal-value targets; LLM answers cite facts. |
| T10 | P1 | L | **Game archive + Overall analysis v2**: SQLite archive with cursors (no 60 cap, no 10-game gap), systems clustering, shrinkage + Elo-adjusted performance, honest expected-gain model with CI, advantage-out-of-opening, TC filters; remove `A00`; native/web parity; stop refetch on unrelated settings | `app_storage.dart:799-833`, `chess_accounts_service.dart:494-700`, `online_import_service.dart`, `online_analytics_service.dart:162-421`, `pgn_analytics.rs` | 500-game account imports incrementally; numbers identical native vs web; expected gain shows "not enough data" below 30 games; toggling sound does not trigger network. |
| T11 | P1 | M | **Line consistency / precise CPL**: re-verify plies with Δwin% > 5 % via `go searchmoves <best> <played>` at equal depth; cap by win%; `miss` detection | `game_review_service.dart:581-737`, `chess_engine_service.dart` (add `searchMoves` param) | On a 50-game benchmark, label flips vs a depth-20 reference reduced by ≥50 %; no negative-CPL "best" artefacts. |
| T12 | P2 | M | **Stats tab parity+ & analysis depth setting**: rating peaks/curves per TC, rivals h2h, impact = Elo-adjusted; user depth presets (Fast/Standard/Deep) + source badge (Device/Server/Cloud/Pack, "Depth N") | profile stats screens, `online_analytics_service.dart`, settings, `review_screen.dart:2225` | Peaks match Lichess rating-history for a test account; selecting Deep increases avg depth ≥ +4 and is reflected in the badge. |

Other small items (fold into the above): E5 cache key FEN-4 (T3); S6 real depth from server (T3); S7 accuracy default 100 (T2); X4 l10n of review copy (T9); R8 book heuristic (T2); boss engine determinism & depth mismatch per QA §10.4 (separate Boss track).

---

## 11. Verdict
ChessMind already has the raw ingredients Lotus has (on-device SF19 NNUE, Rust position cache and motif coach, server pool, cloud eval, online import, opening analytics) and offers unlimited local analysis, which Lotus paywalls.
But the analysis layer is not consistent: three classifiers, four accuracy formulas, phase accuracy that mixes both players, inflated "brilliant", and a made-up expected-Elo-gain figure. The engine runtime also has no device budget, priorities or MultiPV caching.
Ship the P0 trio first (T1–T3: correctness, one CM-Eval spec, persistent caching). The "Pro" lead over Lotus comes from T6/T9/T10: an original human-move model, grounded explanations, and opening systems built from the user's whole game archive.
