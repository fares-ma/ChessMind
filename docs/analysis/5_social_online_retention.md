# 5 — Social, Online Play, Live Events, Account, Notifications & Retention
ChessMind (Flutter `chessmind/` + FastAPI `server/`) vs. Lotus Chess 4.0.6. Teardown date: 2026-12-10. Repo was only read, not changed.

**Evidence sources**
- Lotus: `lotus_en_flat.json` (1,365 UI strings; 266 `online_*`, 37 `live_event_*`, 31 `group_*`, 30 `account_*`, 14 `approve_*`, 12 `weekly_challenge_*`), `lotus_libapp_strings.txt` (Dart file paths under `package:chess_learning/`, API paths, URLs), `lotus_dex_strings.txt` (Android FCM classes), `re/base/assets/flutter_assets/assets/player_card/` (bands_gold/silver/rainbow, clouds, grain, petals .webp).
- "inferred" means the behaviour was reconstructed from identifiers or strings, not watched running.
- ChessMind references are `file:line` at the working-tree state (uncommitted changes included).

**Corrections to `docs/QA_AUDIT_2026-12-10.md` §2**
- **Takeback is not implemented online.** `server/app/multiplayer.py:1068-1290` handles only `claim_timeout, move, resign, abort, offer_draw, accept_draw, decline_draw, offer_rematch, accept_rematch`.
- **Player-card sharing does exist.** `core/services/share_card_service.dart` is used from `profile_screen.dart:30-48`, `review_screen.dart:83` and `boss_summary_dialog.dart:62`, with native `sharePng` in `MainActivity.kt:190`.

---

## 0. Executive scorecard

| Sub-area | Lotus depth | ChessMind now | Gap |
|---|---|---|---|
| Groups | Deep: ~30 files, perks, auto-feed, medals, weekly challenges, tournament strip | "Clubs" = name + text chat + member list; private clubs cannot be joined | 🔴 Large |
| Live events | Full broadcast product: rounds, standings, knockout, chat with moderation, AI commentary, video stream | None | 🔴 Missing |
| Online play: core | Pools with wait estimates, region RTT, rated/provisional, open/handle/link challenges, claim victory, quick chat, block/report, fair-play bans | WebSocket rooms, FIFO queue, Elo K=32, draw/abort/rematch | 🟠 Medium (core OK, server-authoritative) |
| Online play: safety | Birth year, parental consent, kids play by link only, profile hidden under 16, chat rate limit, reports, abuse and fair-play closures | None | 🔴 Missing (P0 for a kids-heavy audience) |
| Account | Email with verification, password policy, Apple/Google, biometric, browser QR approve, account switch, large-data sync, delete | Email + recovery code, server OAuth (client buttons hidden), sync, delete | 🟠 |
| Notifications | FCM push (play, groups), local reminders, deal pushes | Local daily reminder + coach-analysis local push; no remote push | 🟠 |
| Retention loops | Streak score + calendar, what's new, rate-us, invite-a-friend with attribution, share game/puzzle/highlights, deep links | Streak score + recovery, share PNG cards; no deep links, invites, what's new or rate-us | 🟠 |
| Stats / card / rarity | Rivals, opening performance, peak, rarity frame, rank progression | Profile stats, 6-tier rarity, ranks/badges, share card | 🟢 Near parity; naming risk |

---

## A. Groups / Clubs

### A1. Lotus approach (evidence)
- **Files.** `logic/groups/`: `group.dart, groups_api.dart, group_creation_view.dart, group_invite_sheet.dart, group_settings_view.dart, group_feed.dart, group_feed_widget.dart, post_card.dart, post_handler.dart, link_post.dart, game_post_selection.dart, game_access.dart, group_medal.dart, group_achievement.dart, group_perks_view.dart, group_weekly_challenge*.dart (4), leaderboard/{group_standings, group_stats_type, leaderboard_table, stats_type_toggle}.dart, rating_harvester.dart, trigger_card.dart, upcoming_tournament_strip.dart, home_groups.dart, groupe_cache.dart, group_announcement_link.dart`.
- **API.** `groups/create`, `groups/join`, `groups/linked_secret/`, `groups/user/groups`, `groups/weekly_challenge/calendar`.
- **Interfaces.** `interfaces/group_link.dart`, `invite_to_group.dart`.
- **Join and admin.** Joining is by secret link (`group_invite_share_message = "Join my group {group} on Lotus Chess"`, `group_share_hint = "Paste a link"`). Admin rights come from an **admin code** (`group_admin_code_hint`, `admin_access_unlocked`, `invalid_admin_code`, `_revalidateStoredAdminCode`, `hasStoredAdminCode`). Inferred: groups are bound to a secret, not to a user account, so admin rights move between devices by code.
- **Admin actions.** Rename (`group_name_changed_success`), remove member (`remove_from_the_group`), delete group, leave group, per-group notification toggle (`group_notifications`).
- **Perks grow with member count** (`group_perks_info = "Grow your group. Get free stuff. For all members."`): unlock the feed, then weekly challenges, then 2x daily analyses, 2x puzzles, 2x opening positions, 3x analyses, and a special app icon. This is a viral loop tied to the paywall.
- **Feed.** Lotus auto-posts highlights ("Lotus shares your crushing lines and most impressive wins in the group"). Members can also post a game manually (`post_game`, `select_group`, `game_shared_success`), post links, and see announcement cards. The intro screen has 3 cards (celebrate, motivation, share). The feed is gated: "Invite at least 1 friend to share your highlights".
- **Leaderboard** by `GroupStatsType`: Medals, Rating, Streak, Opening Rank, Puzzles (`group_stats_*`). Inferred: `rating_harvester.dart` pulls members' external Lichess/Chess.com ratings for the Rating column.
- **Weekly challenges** (rotate on a server calendar): Most Puzzles Solved, Most Blitz Games Won, Most Rapid Games Won, Most New Lines Learned. Each has a call to action (Solve Puzzles / Play Blitz / ...). Winners earn **medals** (`group_medal.dart`).
- **Upcoming tournament strip.** `https://lichess.org/api/tournament/` and `https://tournament.lotus-chess.com/tournaments`. Inferred: Lichess arenas or team tournaments are shown in the group.

### A2. ChessMind now
- **Server**
  - Tables `clubs`, `club_members(role)`, `club_messages`: `server/app/db.py:422-446`.
  - Endpoints `GET/POST /v1/social/clubs`, `/{id}`, `/join`, `/leave`, `/messages`: `server/app/main.py:1703-1745`.
  - Create: `db.py:2532`. List (public clubs plus own): `db.py:2571`. Detail (100 members, last 40 messages): `db.py:2611`. Join: `db.py:2693`. Leave, with ownership passing to the oldest member: `db.py:2719`. Post (truncated to 400 chars): `db.py:2760-2790`.
- **Client**
  - `features/social/social_controller.dart:184-256`.
  - `social_screen.dart:539-715`: clubs tab, "Club Feed" text box at `:594-620`, create dialog at `:77-140`.
- **Leaderboards** are global only: `online_elo | puzzle_elo | xp | weekly_wins` (`db.py:2399-2530`). There are no club or friends-scoped boards.

### A3. Gaps and defects
| # | Sev | Finding |
|---|---|---|
| G1 | 🔴 High (functional) | **Private clubs cannot be joined by anyone.** `join_club` raises "Cannot join a private club without an invitation" (`db.py:2709`), but no invite, link or code mechanism exists. |
| G2 | 🔴 High (safety) | **Club chat has no moderation at all.** There is no delete, kick, ban or mute, no report, no profanity filter, and no per-user rate limit: `check_ip_rate_limit` is only called on auth routes (`main.py:280,299,332`). Guests (unlimited, anonymous) can post. Anyone can create a public club and chat with minors. |
| G3 | 🟠 Med | **Deleting an account deletes every club it owns, with all members and messages** (`db.py:1636-1644`). The leave flow at `:2719` transfers ownership instead. A teacher deleting their account wipes the school club. |
| G4 | 🟠 Med | **Club creation has no limit** per user, and names have no uniqueness or profanity check. This invites spam and impersonation ("Egyptian Chess Federation"). |
| G5 | 🟠 Med | **Club data is not live.** Messages arrive only on a manual refresh of the detail call (no WebSocket or polling). There are no read receipts, unread counts or notifications. |
| G6 | 🟠 Med | **No auto-feed, weekly challenges, medals, perks, group leaderboard by stat type, or tournament strip.** The core Lotus engagement loop is missing. |
| G7 | 🟠 Med | **Social endpoints block the event loop.** They are `async def` but call synchronous SQLite directly (`main.py:1666-1745`; `get_leaderboard` is the only one wrapped in `to_thread`). Under load this stalls the same event loop that runs live-game clocks and WebSockets. |
| G8 | 🟢 Low | **UI strings are hard-coded `isAr ? :` ternaries** throughout `social_screen.dart`, not l10n. This blocks a third language. |

### A4. "Pro" improvements beyond Lotus (Arabic-first, free)
1. **Free perks that reward growth.** Lotus's member-count perks are a paywall lever. ChessMind can make them cosmetic and community perks instead: a club crest frame at 5 members, a club board theme at 10, club tournaments at 15, a coach dashboard at 20, a custom app icon at 30.
2. **School and academy clubs.**
   - Club types `school | academy | family | friends`.
   - Roles `owner/admin/coach/member/student`.
   - **Class join codes** (6 chars, rotate) and a roster CSV import.
   - **Homework assignments**: a puzzle set, opening lines or a boss stage with a due date. Completion is tracked server-side.
   - A teacher dashboard with weekly progress per student and an exportable report.
   - Lotus has none of this. It matters for the Egyptian, Saudi and UAE school-chess programmes.
3. **Coach–student mode.** A coach can see a student's mistake flashcards and coach report (with the student's consent), pin lines to study, and leave annotated comments on games.
4. **Arabic-native safe chat.** In kid clubs the default is **preset reactions and phrases only** ("أحسنت", "مباراة جيدة", "بالتوفيق", "شكراً"). Free text is only for verified adults, with an AR/EN profanity filter that handles Arabizi and diacritics.
5. **Seasonal events.**
   - **Ramadan Nights league:** after-Iftar arenas, a suhoor puzzle of the night, Hijri-calendar weekly challenges.
   - **Eid cup**; **National Day** team battles (Egypt vs KSA vs UAE clubs).
   - Schedules avoid Jumu'ah prayer time.
6. **Club vs club team battles.** A weekly score is computed from server-verified events: puzzles solved, rated wins, lines learned.

### A5. Tasks
| ID | Pri | Effort | Files | Acceptance criteria |
|---|---|---|---|---|
| T-G1 | P0 | M | `db.py` (new `club_invites(code, club_id, created_by, expires_at, max_uses, uses)`), `main.py` (`POST /v1/social/clubs/{id}/invites`, `POST /v1/social/clubs/join-by-code`), `social_controller.dart`, `social_screen.dart` | A private club can be joined only with a valid, unexpired code. Codes can be revoked. A 10-attempt/hour/user brute-force limit returns 429. Tests cover private join with and without a code. |
| T-G2 | P0 | M | `db.py` (`club_members.role` ∈ owner/admin/coach/member, `club_bans`, `club_messages.deleted_at`), `main.py` (kick/ban/mute/delete-message/set-role), `social_screen.dart` | Only owner or admin can kick, ban or delete. A banned user cannot rejoin. Deleted messages show "removed by moderator". Server test matrix covers each role × action. |
| T-G3 | P0 | S | `db.py` / new `server/app/moderation.py` (AR/EN wordlist + normalisation: strip tashkeel/tatweel, Arabizi digits 3/7/5, homoglyphs), `post_club_message`, `create_club` | Messages: 1 per 5 s and 60 per hour per user (429 `SLOW_DOWN`). Blocked words are rejected with `MESSAGE_NOT_ALLOWED`. Club names go through the same filter. Unit tests use 30 AR/EN samples. |
| T-G4 | P1 | S | `db.py:1636-1644` | Account deletion transfers ownership to the oldest admin, then the oldest member. A club is deleted only when it has no members left. Test included. |
| T-G5 | P1 | L | `db.py` (`club_posts(type: highlight\|game\|link\|announcement\|text)`), `main.py`, new `features/social/club_feed_*.dart` | The server auto-posts: rated win vs a higher-rated opponent, new rank or rarity tier, a 7/30-day streak, a boss defeated, a 100-puzzle milestone. "Post game to club" opens the review link. The feed is paginated (cursor). Opt-out toggle per user. |
| T-G6 | P1 | M | `db.py` (`club_weekly_challenges`, `club_medals`), scheduler in `main.py` lifespan | 4 challenge types (puzzles solved, blitz wins, rapid wins, new lines learned) rotate weekly on Saturday 00:00 Asia/Riyadh. Metrics come **only from server-verified events**, never from the client sync blob (QA S6 and §10.4). Top 3 get gold/silver/bronze medals. |
| T-G7 | P1 | M | `db.get_leaderboard` + new `scope=club:{id}\|friends` and `stat=rating\|puzzles\|streak\|xp\|lines\|medals` | Club and friends boards return within 50 ms for 500 members. Ranks are stable. `is_me` is highlighted. |
| T-G8 | P1 | S | `main.py:1666-1745` | All social handlers are either `def` (threadpool) or wrap DB calls in `asyncio.to_thread`. Load test: 200 req/s on `/v1/social/*` adds ≤20 ms to WS move latency. |
| T-G9 | P2 | L | new `features/social/school/*`, `db.py` (`club_assignments`, `assignment_progress`) | A coach creates an assignment (puzzle IDs, line IDs, boss stage) with a due date. Students see it on Home. The coach sees a completion grid. Export to CSV. |
| T-G10 | P2 | M | Club perks config `server/app/club_perks.py` + client badge/theme unlocks | Perks unlock at member thresholds, are purely cosmetic or community features, and are evaluated server-side. |

---

## B. Live events and tournaments

### B1. Lotus approach (evidence)
- **Files.** `live_event/`: `live_event_api, banner, boards, chat, config, intro, link, models, player, preview, rounds, share, source, store, strings, tabs, video, view`.
- **Event config, streams and bios** come from Lotus infrastructure (`/streaming/assets/…/event.json`, `bios.json`, a live-state endpoint and stream channels). Hosts:
  - `https://live.lotus-chess-edge.net/api/streaming/live/{channels,state?room=main-event.total-chess-wc2026,stream}`
  - `https://streaming.lotus-chess.com/…/total-chess-wc2026/event.json`
- **Game data** comes from **Lichess broadcasts**: `/api/broadcast/round/`, `/api/streaming/lichess/round?id=`, `/api/streaming/lichess/games?round=`, plus the string "Games via Lichess broadcasts".
- **UI**
  - Tabs: Overview / Explanation / Chat / Stream.
  - Rounds and "Choose a round"; `live_event_group_n`; Standings / Results / Rules; a knockout note ("The knockout pairings follow the group stage"); player bio and photo credit.
  - Engine toggle and engine lines (`live_event_engine_on`, `live_event_engine_lines`).
  - "Watch on YouTube" (`https://www.youtube.com/watch?v=`).
- **AI commentary.** Endpoints `/v1/commentary/game/`, `/v1/commentary/watch?`; UI labels "We are generating the commentary…" and `live_event_by_model = "by {model}"`. Classes `CommentaryLine`, `CommentaryPly`.
- **Chat**
  - Sign in to write; choose a chat name (3–20 letters, digits or underscores; "name taken").
  - `slow_down` rate limit; "A moderator muted you"; "The chat is off right now"; "not reachable".
  - Classes `EventChatComposer`, `ChatMessage`.
- **Other.** Lotus Grand Prix string (`lotus_grand_prix`). Inferred: Lotus runs branded events and uses Lichess as the move-data backbone.

### B2. ChessMind now
Nothing. There is no `tournament`, `broadcast` or `arena` feature code (grep only finds engine and WebSocket plumbing). `features/account/chess_accounts_service.dart` imports games but does not show events.

### B3. Gaps
| # | Sev | Finding |
|---|---|---|
| L1 | 🟠 Med (product) | No live events, tournament viewing, or arena participation. This is Lotus's 4.0 headline retention feature around major events. |
| L2 | — | Risk to avoid when building it: an event chat without moderation would repeat G2 at larger scale. Ship read-only first. |

### B4. "Pro" improvements
- **Arabic-first broadcasts.** Curate Arab and MENA events from the public Lichess Broadcast API: the Arab Championship, Egyptian, Saudi and UAE championships, the Olympiad with Arab teams, and Arab GMs' games. Lotus is English-centric.
- **Arabic AI commentary.** Fusha text generated server-side, cached per ply and labelled "by {model}". Optionally read aloud with the existing Arabic voice pack (v8.9), giving a **spoken Arabic commentary mode**, which Lotus lacks.
- **"Guess the move" during broadcasts.** Predict the GM's next move; points feed a club weekly challenge. A live retention hook.
- **Community arenas in ChessMind.** Server-run arenas (Swiss for schools, Arena for Ramadan Nights) reuse the existing `MultiplayerHub`. Lichess team arenas are only shown as an external strip, with attribution.
- **Low-bandwidth mode.** Moves only, no video, for weak mobile data.

### B5. Tasks
| ID | Pri | Effort | Files | Acceptance criteria |
|---|---|---|---|---|
| T-L1 | P1 | L | new `server/app/live_events.py` (proxy and cache of the Lichess broadcast round PGN stream, with ETag and a 5 s cache), `main.py` `GET /v1/events`, `/v1/events/{id}/rounds/{r}`; new `features/live_events/{events_list,event_view,boards,standings}.dart` | Events list, then rounds, then boards with a mini-board, clocks and a local Stockfish eval bar. Standings are computed from results. Lichess attribution is visible. Lichess API rate limits are respected (one upstream stream per round, shared across clients). |
| T-L2 | P1 | M | `live_events.py` commentary worker using the existing `external_ai_coach` server path; client "Commentary" tab | Commentary is generated once per critical ply and cached. Labelled "by {model}". Arabic by default. The AI quota is enforced (QA S9). |
| T-L3 | P2 | M | WebSocket `/v1/events/{id}/chat` + `moderation.py` | Registered users aged 16+ only. 1 message per 5 s. Moderator mute and chat-off switch. Report button. Kid accounts see preset reactions only. |
| T-L4 | P2 | L | `multiplayer.py` arena/swiss pairing module + `features/tournaments/*` | Server-run Swiss with 5–7 rounds and Arena (berserk optional). Standings and tiebreaks (Buchholz). Club-only tournaments. Ramadan schedule template. |
| T-L5 | P2 | S | `features/social/upcoming_strip.dart` | Home and club show the next 3 events or arenas, and the event the user's club has joined. |

---

## C. Online play

### C1. Lotus approach (evidence)
- **Architecture.** `play_online/client/{game_server_client, lotus_client, lotus_wiring, account_wire, http_account_service, online_account, online_games_store, online_games_sync, pool_table_sync, pool_waits, push_token_sender, region_rtt}.dart`.
- **API.** `/api/account`, `/api/account/handle`, `/api/account/handle-check`, `/api/account/blocks`, `/api/account/export`, `/api/account/onboard`, `/api/challenge/open`, `/api/challenge/{token}`, `/api/challenge/{token}/cancel`, `/api/games/user/{handle}`, `/api/players/search`, `/api/rel/block/{handle}`, `/api/report`, `/api/user/{handle}/rating-history`, `/api/push/token`, `api/pools`, `/api/auth/play-token`, `/v1/watch`.
- **Handles.**
  - 3–20 characters, Latin letters and digits, `_`/`-` only between letters, at least 1 letter.
  - Reserved and offensive names are blocked; "This name is taken" uses live availability.
  - "Your player name can never be changed", except capitalisation, at most once a day.
  - Under 16, "Your profile is hidden from other players until you turn 16".
- **Age and consent.** `online_what_year_were_you_born`, `online_ask_a_parent_or_guardian`, the checkbox "I am this player's parent or guardian…", `online_kids_play_by_link`, `online_not_available_for_young_players`. "Only play people you know." is shown on incoming challenges.
- **Pools and wait times.** Bullet/Blitz/Rapid/Classical, with "How the times work" and range text. `PoolTable` is synced from the server. Wait estimates: "under {s} s", "about {m} min", "{m}+ min". "Challenge isn't available in your region". `RegionRtt` measures latency to regions (inferred: it picks the nearest game server).
- **Challenges.**
  - Open challenge any player can take.
  - Link challenge ("link valid for", "The link works once").
  - Challenge by handle, with a 5-minute renew ("Renew it? {handle} then has 5 minutes to accept").
  - Limits: 10 open challenges and 100 blocks; "Too many requests today".
- **In-game.**
  - Draw offer; takeback request ("Takeback not available").
  - Abort before the first move, with auto-abort and the warning "Aborting often can pause your online play".
  - Opponent left: "Opponent left — {s} s", then **Claim victory** or **Call it a draw**.
  - "Offline — your clock keeps running"; "Reconnecting…".
  - Draw countdown "Draw in {n} moves"; a custom 10-move rule.
  - Screen kept awake (`screen_awake.dart`); Zen mode.
- **Quick chat** (`ChatPreset`): Hi / Good luck / Have fun / Good game / Well played / Thanks / Oops. "One message every 5 seconds".
- **Safety.**
  - Report reasons: Engine use, Losing on purpose, Offensive name or behaviour, Something else.
  - Block means "You will not be paired again".
  - `PlayBlock` types: `closedFairPlay`, `closedAbuse`, aborted-games cooldown ("The wait grows with repeats and shrinks after a week…"), "Contest".
- **Rating.** A provisional "?" that "goes after about 12 games" (inferred: Glicko-style rating deviation). Rating history graph. Per-pool ratings (inferred from `PoolClass`).
- **After the game.** Game history, Export as PGN, Export my data, Delete online profile (games stay as "deleted user"), rematch "{pool} rematch with {handle}", watching ("Too many people are watching"), a free analysis of online games daily.

### C2. ChessMind now
- **Server** (`server/app/multiplayer.py`, one process, in-memory hub; Dockerfile `--workers 1`)
  - Constants (`:21-29`): challenge TTL 60 s, disconnect grace 45 s, move-1 abort 45 s, 3 outgoing challenges.
  - Watchdog (`:277-390`): timeouts, auto-abort, and **auto-forfeit as "abandoned" after grace** (`:340-367`).
  - Lobby actions (`:538-702`): challenge / accept / decline / cancel by `user_id`.
  - Rooms by 6-character code (`:704-796`).
  - **FIFO queue keyed by exact time control**, which ignores rating (`:797-872`; opponent pop at `:819`).
  - Game actions (`:1068-1290`): move / resign / abort / draw / rematch.
  - Rating: **Elo K=32, floor 400, every game with ≥2 plies is rated** (`db.py:1830-1842`); there is no rated/casual flag.
- **REST/WS** (`main.py:1297-1548`): rooms, queue, game, history (limit 50), online list, lobby WS, game WS (spectators allowed for non-room games, `:1480-1495`), 30 messages / 10 s per socket.
- **Client.**
  - `features/multiplayer/multiplayer_controller.dart`: lobby WS `:217-256`; reconnect with 5 attempts and exponential backoff capped at 6 s (`:607-626`); saves the finished game with +15 XP via `app_storage.dart:775-778`.
  - `multiplayer_screen.dart`: 4 time controls `1+0, 3+2, 5+0, 10+0` (`:28-31`); friend room code copy; last 6 history games (`:517`); Review button.

### C3. Gaps and defects
| # | Sev | Finding |
|---|---|---|
| O1 | 🔴 High (safety/privacy) | **Every online user's `user_id`, name and Elo is broadcast to every lobby client** (`list_online_players` `:477`, `broadcast_online_list` `:509`), and **anyone can challenge anyone**. There is no age gate, no "only friends", and no block. Minors are discoverable and challengeable by strangers. |
| O2 | 🔴 High (impersonation) | **The display name is client-chosen per request.** The lobby WS uses `?name=` (`main.py:1442`); rooms and queue use `req.display_name` (`main.py:1301,1317,1324`; models `:401-413`). A user can appear as "Magnus" or as another player in each game, and in that game's PGN. There is no unique handle. |
| O3 | 🔴 High (integrity) | **Rating, weekly-wins and XP farming.** Every ≥2-ply game is rated, including friend rooms; rematch is unlimited; guests are unlimited (rated play needs no verified account). Weekly wins count any finished ≥2-ply game (`db.py:2459-2491`). The client grants +15 XP per new online game (`app_storage.dart:778`). Two accounts can resign in a loop to top `weekly_wins`, `online_elo` and `xp`. (Extends QA S7 and §10.4.) |
| O4 | 🔴 High (safety) | **No block, report, fair-play or abuse pipeline** of any kind: no tables, endpoints or UI. |
| O5 | 🟠 Med-High | **Abandonment is decided by a 45 s timer only** (`multiplayer.py:340-367`). The opponent cannot claim victory early or call a draw. Repeat aborters and leavers get no escalating penalty. Lotus has both. |
| O6 | 🟠 Med | **No takeback**, despite QA §2 claiming it. |
| O7 | 🟠 Med | **Reconnect gives up after about 15 s** (5 attempts, `controller:607-610`) while the server grace is 45 s. The lobby socket never reconnects (`onDone` only sets `lobbyConnected=false`, `:245-249`). There is no "resume active game" after the app is killed (no `GET /v1/mp/active`). There is no `AppLifecycle` handling. |
| O8 | 🟠 Med | **Matchmaking ignores rating** (FIFO). With a small user base, a 600 player meets a 2000. There is no rating window or widening, and no wait estimate. |
| O9 | 🟠 Med | **No lag compensation.** Server clocks charge network latency to the mover. MENA mobile RTT is often 150–400 ms, a real penalty in 1+0 and 3+2. Lotus measures `RegionRtt`. |
| O10 | 🟠 Med | **Hub state is in memory with a single worker.** A deploy or restart kills all live games silently, and the hub cannot scale horizontally. |
| O11 | 🟠 Med | **No quick chat**, which is good for kids, but also no presets for adults. Spectating exists server-side but has no UI, and there is no friends' live-games list. |
| O12 | 🟢 Low | Elo K=32 forever with no provisional period; a single rating across all pools; history limited to 50 with no PGN export or "export my data" for online games. |
| O13 | 🟢 Low | Draw offers can be spammed (no cooldown, `:1217`). Challenge spam: after a decline the sender can immediately re-challenge (no per-target cooldown). |

### C4. "Pro" improvements
- **Dual identity.** A unique Latin handle (Lotus rules plus a homoglyph and reserved list) plus an **optional Arabic display name**, filtered and shown alongside. Arabic users want their name in Arabic; uniqueness and safety stay on the handle.
- **Family and kids mode.**
  - Birth year at onboarding. Under 13: link-only play with family or club members, preset Arabic phrases, no public profile, no leaderboards by name (initials only).
  - 13–15: friends and club only.
  - Parent PIN and a parent dashboard (time played, opponents).
- **MENA server placement and lag compensation.** Credit up to 100 ms per move, measured via ping/pong. Show "Your connection: good / weak".
- **Prayer-aware play.** Optional "pause for prayer" in friend/club casual games, valid only for correspondence or daily games. Add a **daily (correspondence) mode** for weak connections and busy schedules.
- **Free cloud analysis of every online game**, which Lotus limits per day. ChessMind already has the server engine pool; use it for online games too.

### C5. Tasks
| ID | Pri | Effort | Files | Acceptance criteria |
|---|---|---|---|---|
| T-O1 | P0 | M | `db.py` (`users.handle UNIQUE COLLATE NOCASE`, `users.handle_changed_at`, `users.display_name_ar`), `main.py` (`GET /v1/account/handle-check`, `PUT /v1/account/handle`), `moderation.py`, remove `?name=` (`main.py:1442`) and `display_name` from `Mp*Request` (`models.py:397-414`); client handle picker in `multiplayer_screen.dart` | Names in games, PGN, lobby and leaderboards always come from the server-owned handle. Lotus-equivalent rules plus reserved and profanity lists. Change limited to casing only, once per 24 h. Test: a spoofed `name` is ignored. |
| T-O2 | P0 | L | `db.py` (`users.birth_year`, `users.age_band`, `parental_consent_at`), onboarding (`onboarding_and_auth_screen.dart`), `multiplayer.py` gating | Under 13: no lobby listing, no stranger challenges, no free-text chat, link and family/club play only, profile hidden. 13–15: hidden profile, friends and club only. The server enforces it (the client cannot bypass). Tests per age band. |
| T-O3 | P0 | M | `multiplayer.py:477-536` | The online list returns only friends and club-mates (plus a count of others). Challenges are allowed only to friends, club-mates, or via link/handle with the target's opt-in setting "Who can challenge me: everyone / friends / nobody". After a decline, the same target has a 10-minute cooldown. |
| T-O4 | P0 | M | `db.py` (`user_blocks`, `reports(reporter, target, game_id, reason, created_at, status)`), `main.py` (`POST/DELETE /v1/blocks/{uid}`, `POST /v1/reports`), `multiplayer.py` (queue, challenge and friend filters), end-of-game sheet in `multiplayer_screen.dart` | Blocked pairs never meet in queue, challenges, friend requests or club DMs. Up to 100 blocks. Report reasons: engine / sandbagging / offensive / other. An admin CLI `scripts/review_reports.py`. |
| T-O5 | P0 | M | `db.py:1830-1842`, `multiplayer.py` (`LiveGame.rated`), models | Rated only if both players are registered (non-guest), the game is a queue game or a rated-flag challenge, and at least 4 plies were played. The same pair counts for rating at most 3 times per 24 h. Weekly wins and XP count rated games only. Client XP for `online_mp` only if rated. Regression test reproduces the farming loop and asserts no gain. |
| T-O6 | P0 | M | `multiplayer.py:340-367` + new `claim_victory`/`claim_draw` actions; `db.py` `play_penalties(user_id, kind, count, until)`; client banner | After the opponent has been gone 15 s (configurable), the remaining player can claim victory (rated) or a draw. Auto-abort and leave counts escalate cooldowns (5 min → 1 h → 24 h) and decay after 7 clean days. The UI shows "You can play again in…". |
| T-O7 | P1 | M | `multiplayer_controller.dart:552-626`, new `GET /v1/mp/active` | Reconnect keeps trying until server grace runs out, with jittered backoff. The lobby WS auto-reconnects. On app start or resume an active game is restored. The `AppLifecycleState` handler pings and refreshes. Widget test simulates a socket drop. |
| T-O8 | P1 | M | `multiplayer.py:797-872` | Rating-window matching (±100, widening by 50 every 5 s, up to ±400 at 30 s). Pools: 1+0, 2+1, 3+0, 3+2, 5+0, 5+3, 10+0, 10+5, 15+10, 30+0, each with a wait estimate from a rolling median. `GET /v1/mp/pools`. |
| T-O9 | P1 | M | `multiplayer.py` move handling + ping/pong RTT per socket | Lag compensation: subtract min(RTT/2, 100 ms) from the mover's elapsed time. Deterministic unit test with injected RTT. |
| T-O10 | P1 | M | `db.py` (`mp_ratings` → per-pool + Glicko-2 `rd`, `vol`) | Provisional "?" while RD > 110 (about 12 games). Rating history endpoint and chart. Migration keeps the current Elo as the initial rating. |
| T-O11 | P1 | S | `multiplayer.py` (`takeback_offer`/`accept`/`decline`, not in rated games by default), screen buttons | Takeback is allowed in casual and friend games only. One pending offer. Cooldown 1 per 10 plies. |
| T-O12 | P1 | S | `multiplayer.py` (`chat_preset` action with an ID whitelist), client preset sheet (AR + EN) | Only preset IDs are accepted; 1 per 5 s; can be muted per game. Kid accounts get presets only. |
| T-O13 | P2 | M | `multiplayer.py` checkpointing finished/active games to SQLite + restart recovery | After a server restart, active games resume with clocks paused for the outage window. |
| T-O14 | P2 | S | `features/multiplayer/history_screen.dart`, `GET /v1/mp/history?cursor=` | Full paginated history, PGN export via the share sheet, rematch from history, "Analyse" via the server engine pool. |
| T-O15 | P2 | S | Spectate UI + `GET /v1/mp/live?scope=friends\|club` | Watch friends' and club-mates' games. Cap of 50 viewers per game ("Too many watching"). Spectators get no chat. |
| T-O16 | P2 | S | `multiplayer.py:1217` | Draw offer cooldown: one per 10 plies per player. |

---

## D. Account and auth

### D1. Lotus approach (evidence)
- **Files.** `lotus_account/`: `email_auth(_session,_storage)`, `create_account_over_mail`, `login_view`, `oauth_sign_in`, `web_sign_in`, `biometric_login`, `browser_approve`, `account_switch`, `change_password_view`, `delete_account_view`, `password_checklist`, `sign_in_again`, `sync_requests`, `user_syncing`, `progress_owner`, `large_data_syncing/{overall_syncing, repetition_sync, opening_position_state, endgame_level_state, read_write_files}`.
- **Email.** Verification via link ("Check your inbox", "I've verified it", "Resend email confirmation"). Password of at least 10 characters using 3 of 4 classes, with a "Suggest a password" button.
- **Biometric.** "Use {biometry} next time?" — "Your email and password stay on this phone, locked with {biometry}". Android `biometricOrDeviceCredential`.
- **Browser approve.** A QR or code flow on `https://api2.lotus-chess.com/auth/v1/approve`, which shows the browser, location and IP, then Approve/Deny, with expiry and too-many-tries states. `/auth/v1/handoff`.
- **Account switch.** "This account stays on this device. Make it your main account to sync it". Multiple online accounts (`online_accounts.dart`).
- **Delete account.** "Deleting your account does not cancel a subscription"; a separate "Delete online profile" (games stay as "deleted user").

### D2. ChessMind now
- **Server.**
  - Guest, register, login, me, change-password, recover (recovery code), logout, `DELETE /v1/account`, providers, Google/Apple OAuth, password forgot/reset by emailed code (`main.py:278-800`).
  - Register needs only 8 characters (`models.py:280`) and no email verification.
- **Client.**
  - Email login, register and recover with a recovery-code dialog (`onboarding_and_auth_screen.dart:1094-1190, 1475-1530`).
  - Delete account with a confirm dialog (`:1306-1345`).
  - **Google/Apple buttons are hidden** (`_OAuthButtonsRowState.build` returns `SizedBox.shrink()`, `:1555-1558`).
  - `pubspec.yaml` has no `local_auth`, `google_sign_in` or `sign_in_with_apple`.
- **Deletion** anonymises `white_name`/`black_name` in `mp_games` (`db.py:1660-1667`) but **not the stored `pgn` text**, which still contains the handle via `build_pgn()` (`multiplayer.py:176-181`).

### D3. Gaps
| # | Sev | Finding |
|---|---|---|
| A1 | 🔴 High | **Google and Apple sign-in are not reachable on the client.** iOS App Store guideline 4.8 is a risk once any third-party login ships; also a big friction loss in MENA, where Google sign-in dominates. |
| A2 | 🟠 Med | **No email verification**, and the password policy is weak (8 characters). Account takeover via pre-registration was fixed with a 409, but unverified emails still enable impersonation and spam. |
| A3 | 🟠 Med | **Deletion is incomplete.** No re-authentication; `mp_games.pgn` still carries the deleted user's name; live sockets and games are not closed (QA §10.4); owned clubs are nuked (G3). |
| A4 | 🟢 Low-Med | No biometric quick sign-in, no session list or "sign out other devices", no account switch, no browser QR approve (ChessMind has no web app that needs it yet; P2). |

### D4. "Pro" improvements
- **Phone/WhatsApp OTP sign-in**, optional. Common in MENA and better than email for kids' parents. Cost-gated, so P2.
- A **family account**: a parent manages up to 4 child profiles on one device with per-child age band (ties to T-O2).

### D5. Tasks
| ID | Pri | Effort | Files | Acceptance criteria |
|---|---|---|---|---|
| T-A1 | P0 | M | `pubspec.yaml` (+`google_sign_in`, `sign_in_with_apple`), `onboarding_and_auth_screen.dart:1555`, `app_storage.dart` OAuth calls with guest merge | Both buttons work on Android and iOS. Guest progress merges (QA S19 path). Apple button shown on iOS whenever Google is. Integration test with mocked tokens. |
| T-A2 | P1 | M | `db.py` (`users.email_verified_at`, verification tokens), `main.py` (`POST /v1/auth/email/verify`, resend with rate limit), `models.py:280` min 10 + 3-of-4 classes | Rated play, club creation and event chat require a verified email or OAuth. Password checklist UI in AR/EN. |
| T-A3 | P1 | S | `main.py:445-452`, `db.py:1626-1690` | DELETE requires a fresh password or OAuth re-auth (≤5 min). PGN headers are rewritten to "Deleted player". The hub force-closes sockets and resigns or aborts the active game. Clubs transfer ownership (T-G4). |
| T-A4 | P2 | S | `+local_auth`, `flutter_secure_storage` (already present) | "Use fingerprint / Face ID next time" stores the refresh token, never the password. Falls back to the password after a failure. |
| T-A5 | P2 | S | `GET /v1/auth/sessions`, `DELETE /v1/auth/sessions/{id}`; settings UI | Lists devices (platform, last used, coarse location), revoke one or all. |

---

## E. Notifications

### E1. Lotus approach (evidence)
- **FCM on Android.** `com/google/firebase/messaging/*` in dex; `FirebaseMessagingService`; strings "FCM listeners set up", "No FCM token", `fcmToken`, `fcmRefreshed`.
- **Push token per play account.** `push_token_sender.dart`, `/api/push/token`, "Play online: push token not sent, no FCM token yet".
- **Notification uses.** Group notifications toggle; "Could not update group for game notification"; challenge pushes (inferred).
- **Local notifications.** `flutter_local_notifications` (`AndroidFlutterLocalNotificationsPlugin`); permission rationale "Allow notifications to get training reminders and hear when a deal ends".
- **Commercial pushes.** Deal reminders, win-back pushes (`win_back_push_*`), reverse-trial push. These are paywall mechanics and not relevant for free ChessMind; the analogue is re-engagement pushes.

### E2. ChessMind now
- **Native local notifications only.** `core/services/daily_reminder_service.dart` → `DailyReminderReceiver.kt` (`setInexactRepeating` at `:129`, static text at `:182-191`), `CoachSyncWorker.kt` (background Lichess/Chess.com game check → coach-analysis notification), iOS `AppDelegate.swift` UNUserNotificationCenter.
- **Routing on tap.** A notification tap routes through `consumePendingRoute` (N4 fix pending in the working tree).
- **No remote push.** No `firebase_messaging` and no APNs token registration.

### E3. Gaps
| # | Sev | Finding |
|---|---|---|
| N1 | 🟠 Med | **No remote push.** Challenges, friend requests, club posts, weekly-challenge results, "your opponent is waiting" and event-start alerts cannot reach a closed app. Social features become pull-only, which hurts retention. |
| N2 | 🟠 Med | **The daily reminder is dumb.** Same static text every day; it fires even if the user already trained today; no streak-at-risk logic. |
| N3 | 🟢 Low | No in-app notification centre or inbox, and no per-category toggles. |

### E4. "Pro" improvements
- **Smart local reminders.**
  - Skip the reminder if trained today. "Streak at risk" 2 h before local midnight.
  - Personalised content: due flashcards count, today's puzzle, the boss you are stuck on.
  - **Quiet hours around the five prayer times**, computed on device from the city via an offline prayer-time algorithm with no network call, and Friday-noon silence.
  - In Ramadan, reminders move after Iftar automatically.
- **Privacy-preserving push.** A self-hosted FCM HTTP v1 sender from the existing FastAPI server; no ads SDKs; one-tap opt-out per category.

### E5. Tasks
| ID | Pri | Effort | Files | Acceptance criteria |
|---|---|---|---|---|
| T-N1 | P1 | L | `pubspec` (+`firebase_messaging`), Android `google-services`, iOS APNs entitlement, `db.py` `push_tokens(user_id, token, platform, locale, updated_at)`, `server/app/push.py` (FCM v1) | Events: challenge received, friend request, club mention/post, weekly-challenge result, event starting, opponent waiting (correspondence). Per-category toggles. Delivery within 5 s. Tokens are deleted on logout or account delete. |
| T-N2 | P1 | S | `DailyReminderReceiver.kt:182-191`, iOS equivalent, Flutter writes `flutter.last_trained_date` and `due_cards_count` | If `last_trained_date == today` the notification is suppressed. The body rotates across 10 AR/EN templates using real counts. "Streak at risk" at 21:00 local when streak ≥ 3. |
| T-N3 | P2 | M | `core/services/prayer_quiet_hours.dart` (offline astronomical calc), settings | User picks a city; reminders never fire within ±20 min of a prayer time; Ramadan mode shifts to Iftar + 90 min. Unit tests for Cairo, Riyadh and Dubai on known dates. |
| T-N4 | P2 | S | In-app inbox `features/notifications/inbox_screen.dart` + `GET /v1/notifications` | Last 50 items, unread badge on the Social tab. |

---

## F. Retention loops: streaks, what's new, rate-us, invites, sharing, deep links

### F1. Lotus approach (evidence)
- **Streak.**
  - Files: `logic/training/streak.dart, training_streak.dart, streak_calendar/*` (month, day cell, dotted ring, fill, calendar run), `streak_completion_view.dart`, `widgets/streak_progress.dart`.
  - Rules: score +1 per day trained, −1 per missed day, reset at 0.
  - Messages: "streak was born", "complete yesterday" prompt, "You completed the streak for yesterday!", a week overview, "Learn a new line or solve a puzzle to reach a {count} day streak!".
- **What's new.** `onboarding/whats_new.dart`, with per-version keys `whats_new_3_1_4_*` and `whats_new_4_0_0_*`. Also a new-language prompt.
- **Rate us.** `interfaces/rate_in_app.dart`, `dev.britannio.in_app_review` (`requestReview`), "Enjoy LotusChess? Take a moment to rate us!".
- **Invite a friend.**
  - Files: `interfaces/invite_friend.dart`, `friend_invite_link.dart`, AppsFlyer OneLink `https://lotuschess.onelink.me/QlYj`, `appInviteOneLink`, `deep_link_sub1..4`.
  - Messages: "Thanks for inviting your first friend! Want to bring in another?", "{player} invited you to Lotus Chess".
  - Social preview image: `voice.lotus-chess-edge.net/play/invite_social_preview.png`.
- **Sharing.**
  - Files: `game_link.dart`, `puzzle_link.dart`, `group_link.dart`, `content_link.dart`, `share_origin.dart`, `widgets/share_board_picture.dart`, `/v1/shares`.
  - Toasts: "{player} shared this game with you", "A friend shared this puzzle with you".
  - Targets: player card, highlights.
- **Deep links.** `interfaces/deep_link_service.dart`, `com.llfbandit.app_links`.

### F2. ChessMind now
- **Streak.**
  - Score model: `features/profile/player_rarity.dart:181-267` (+1/−1, recovery once per 7 days).
  - Stored in `core/storage/app_storage.dart:195-270`, using local date `UserStats.dateKey(DateTime.now())`.
  - Shown in the profile; session summary in `core/widgets/session_summary_dialog.dart`.
- **Sharing.**
  - PNG cards via the native share channel: `share_card_service.dart`, Android `MainActivity.kt:190-230`, iOS `AppDelegate.swift:235-265` (`UIActivityViewController`).
  - Game share link `POST /v1/games/share` → `/g/{id}` HTML viewer (`main.py:1620-1665`, `share_viewer.py`).
- **Deep links.** Only `chessmind://auth` (`AndroidManifest.xml:40-45`, iOS `CFBundleURLSchemes`). No https app links; no `/g/`, club, room or invite routes in `go_router`.
- **App updates.** `core/services/app_update_service.dart` (update prompt). There is no what's new, rate-us or invite flow.

### F3. Gaps
| # | Sev | Finding |
|---|---|---|
| R1 | 🟠 Med | **No deep links**, so a shared game, room code or club cannot open the app. Room codes must be copied by hand (`multiplayer_screen.dart:586-630`). The share page has no Open Graph tags and no "Open in app" or store fallback (`share_viewer.py:66-67`). This kills WhatsApp virality, the main MENA channel. |
| R2 | 🟠 Med | **No invite loop** (link, attribution, "invite another", or a reward for both sides). |
| R3 | 🟠 Med | **`POST /v1/games/share` has no per-user limit.** Shares are up to 64 KB of PGN, stored forever, so storage can be abused. |
| R4 | 🟢 Low | No what's new sheet and no in-app review prompt. |
| R5 | 🟢 Low | **Streak features are thin.** No streak calendar visual and no midnight-boundary option: playing at 00:30 after Taraweeh counts as the next day, so the user's day can be lost. |

### F4. "Pro" improvements
- **WhatsApp-first sharing.**
  - A share sheet with WhatsApp and Telegram buttons first.
  - Arabic message templates ("تحداك صديقك في الشطرنج! افتح الرابط:").
  - Rich OG preview images rendered server-side: the board at a key moment plus the player card.
- **Invite rewards with no paywall.** Both players get a cosmetic (a board theme or piece set) and a "Founding member" club badge, after the invitee completes 3 training days, which deters fraud.
- **Streak "day ends at" setting** (default 03:00 local), plus a Hijri date on the streak calendar, a **Ramadan streak shield** (one free recovery per Ramadan week), and a family streak (shared parent–child streak).
- **Rate-us trigger** only after positive moments (boss defeated, 7-day streak, rank-up) and at most once per 90 days. Never after a loss.

### F5. Tasks
| ID | Pri | Effort | Files | Acceptance criteria |
|---|---|---|---|---|
| T-R1 | P1 | M | `AndroidManifest.xml` (autoVerify https intent filter for `/g/*,/c/*,/r/*,/p/*,/i/*`), server `/.well-known/assetlinks.json` and `apple-app-site-association`, iOS associated-domains entitlement, `+app_links` package, `go_router` routes `/g/:id`, `/club/join/:code`, `/room/:code`, `/puzzle/:id`, `/invite/:code` | A link tapped in WhatsApp opens the app at the right screen, or falls back to the web page with store badges. Cold-start and warm-start tests. |
| T-R2 | P1 | S | `share_viewer.py` | OG/Twitter meta (title, description, 1200×630 board PNG rendered server-side and cached), `dir="rtl"` for Arabic, "Open in ChessMind" button, store links. |
| T-R3 | P1 | M | `db.py` (`invites(code, inviter, created_at)`, `users.invited_by`), `main.py` `POST /v1/invites`, reward grant after the invitee has 3 active days (server-verified), client "Invite a friend" in Social and Profile | Invite link created; attribution recorded on register/guest-provision; reward granted once per invitee; self-invite and device reuse rejected. "Invite another" prompt after the first success. |
| T-R4 | P1 | S | `main.py:1620` | Share creation: 30 per user per day, 2,000 per user in total, with LRU pruning of oldest. 429 test. |
| T-R5 | P2 | S | `+in_app_review`, `core/services/rate_prompt_service.dart` | Fires only after one of the positive triggers, ≥7 days since install, ≤1 per 90 days. Never shown to under-13 profiles. |
| T-R6 | P2 | S | `core/services/whats_new_service.dart` + `assets/data/whats_new.json` (AR/EN) | Shown once per version after an update. Dismissable. Deep-links to the new feature. |
| T-R7 | P2 | M | `features/profile/streak_calendar.dart`, `player_rarity.dart`, settings "day ends at" | Month calendar with Hijri sub-labels. Configurable day boundary (00:00–04:00). Tests: training at 00:30 with a 03:00 boundary counts for the previous day. |

---

## G. Stats, player card, ranks and rarity as social signals

### G1. Lotus approach (evidence)
- **Files.** `profile/player_card.dart, rarity.dart, ranks_tab.dart, stats/{profile_stats, profile_stats_tab, best_wins_card, opening_performance, opening_lookback, profile_openings_view}.dart`, `logic/online_user/player_card_stats.dart`.
- **Rarity tiers.** Base, Bronze, Silver, Gold, **Blooming Lotus, Prismatic Lotus, Rainbow Lotus**. Goals: games played, streak days, **Elo improved since joining**. "Your card's frame. Reach every goal for the next one."
- **Card assets.** `bands_gold/silver/rainbow.webp`, `clouds`, `grain`, `petals`.
- **Stats.** Rivals ("Play someone twice to see your record"), opening performance best/worst with "impact", peak rating with date, average opponent, longest win streak, W/D/L.

### G2. ChessMind now
- **Rarity.** `features/profile/player_rarity.dart:74-140` has 6 tiers: Base/Bronze/Silver/Gold/**"Blooming"/"Prismatic"** (Arabic "زمردي متفتح"/"منشوري فاخر"). Goals are games, streak and **mastery**.
- **Card.** `profile_screen.dart` includes `_PlayerCardBandsPainter` (`:783, 1034`) and a share card (`:30-48`). Ranks and badges are in `ranks_and_badges.dart`.

### G3. Gaps
| # | Sev | Finding |
|---|---|---|
| S1 | 🟠 Med (originality/IP) | **Tier names copy Lotus's distinctive naming.** "Blooming" and "Prismatic" mirror "Blooming Lotus" and "Prismatic Lotus", and "card bands" mirror Lotus's `bands_*.webp` concept. Many internal widgets are also named `Lotus*` (`LotusSegmentedTabs`, `LotusElevatedCard`… in `social_screen.dart:9,178,225`). This conflicts with the "ORIGINAL" goal and the QA §1 release blocker. |
| S2 | 🟢 Low | **Rarity and rank are local-only and self-reported**, so as social signals on club boards they can be forged (same class as QA S6). |
| S3 | 🟢 Low | No rivals or head-to-head stats for online games, even though the `mp_games` data exists. |

### G4. Tasks
| ID | Pri | Effort | Files | Acceptance criteria |
|---|---|---|---|---|
| T-S1 | P0 (release hygiene) | S | `player_rarity.dart` names, `core/widgets/lotus_components.dart` → `cm_components.dart` (rename symbols repo-wide) | No "Lotus", "Blooming" or "Prismatic" identifiers or strings remain (`grep -ri lotus lib/` limited to attribution or data-source comments). Use original Arabic-themed tier names, e.g. Pawn → Knight → Bishop → Rook → Queen → King's Crown, or Sand / Copper / Silver / Gold / Pearl / Desert Rose. |
| T-S2 | P1 | M | `GET /v1/players/{handle}/card` (server-computed games, rated peak, streak from server-verified activity days, rarity) | Club boards and public cards show server-derived values only. The client card falls back to local data offline, marked "unverified". |
| T-S3 | P2 | S | `db.py` head-to-head query + `features/profile/rivals_card.dart` | Top 5 rivals (≥2 games) with W/D/L and the last game link. |

---

## H. Cross-cutting

| ID | Pri | Effort | Item | Acceptance criteria |
|---|---|---|---|---|
| T-X1 | P0 | S | **Safety and privacy policy and store forms** (Families / Designed-for-Families on Google Play, Apple Kids category decision, COPPA/GDPR-K, Egypt PDPL Law 151/2020, Saudi PDPL) | A written decision on the minimum age. Data Safety form updated for social and chat. A child-safety contact email. Moderation SLA. |
| T-X2 | P1 | M | **l10n extraction** for `features/social`, `multiplayer`, `auth` (hundreds of `isAr ? :` ternaries) | ARB files; no inline AR/EN strings left in these 3 features. |
| T-X3 | P1 | S | **Abuse telemetry** (privacy-preserving counters: reports per day, blocks, aborted-game rate, chat rejects) at `/v1/admin/metrics` (admin token) | A dashboard query exists; alerts when the report rate exceeds threshold. |
| T-X4 | P2 | L | **Hub scale-out**: Redis pub/sub or a sticky-session design, region deploy (EU-Frankfurt + ME-Bahrain) with region RTT selection | Two workers serve one game with consistent clocks; a client picks the lowest-RTT region. |

---

## TOP 12 prioritized tasks

| # | ID | Pri | Effort | Why first |
|---|---|---|---|---|
| 1 | T-O2 + T-X1 | P0 | L | Age gate, kids mode and parental consent, server-enforced. The audience is kids and schools in MENA; without this, any social feature is a store and legal liability. |
| 2 | T-O3 | P0 | M | Stop broadcasting every online user to everyone. Challenges only from friends, club-mates or a link, with a decline cooldown. |
| 3 | T-O1 | P0 | M | Server-owned unique handles plus an optional Arabic display name with filtering. Removes `?name=` and per-request name impersonation (`main.py:1442`, `models.py:401-413`). |
| 4 | T-O4 + T-G2 + T-G3 | P0 | M–L | Block/report pipeline; club moderation roles (kick/ban/delete); AR/EN profanity filter with Arabizi normalisation; 1 message per 5 s. |
| 5 | T-O5 | P0 | M | Rating integrity: registered-only rated play, ≥4 plies, per-pair daily cap, XP and weekly wins from rated games only. Closes the Elo, weekly-wins and XP farming loop. |
| 6 | T-G1 + T-G4 | P0 | M | Private clubs joinable by invite code (currently impossible, `db.py:2709`); account deletion transfers club ownership instead of wiping school clubs. |
| 7 | T-A1 (+T-A3) | P0 | M | Turn on Google and Apple sign-in on the client (hidden at `onboarding_and_auth_screen.dart:1555`); harden deletion (re-auth, PGN scrub, close live games). |
| 8 | T-O6 + T-O7 | P0/P1 | M | Claim victory or draw on opponent leave; escalating abort penalties; reliable reconnect, lobby auto-reconnect and active-game resume. |
| 9 | T-R1 + T-R2 + T-R3 | P1 | M | Https deep links, OG share pages and a WhatsApp-first invite loop with cosmetic rewards. The main growth engine in MENA. |
| 10 | T-N1 + T-N2 | P1 | L | FCM/APNs push for challenges, friend requests, club posts and weekly results; smart streak-aware local reminder that skips days already trained. |
| 11 | T-G5 + T-G6 + T-G7 | P1 | L | Club 2.0: auto-highlight feed, 4 weekly challenges with medals from server-verified events, club and friends leaderboards by stat type. |
| 12 | T-L1 + T-L2 | P1 | L | Live events v1 on the Lichess Broadcast API with Arabic AI commentary, optionally voiced with the existing Fusha pack. Read-only chat first. |

Just outside the top 12:
- T-O8/T-O9: rating-window pools and lag compensation.
- T-S1: rename Lotus-derived tier and widget names. It is a small task but a release-hygiene must; consider pulling it in alongside QA §1.
- T-G9: school/coach assignments, the strongest differentiator beyond Lotus.
- T-N3: prayer-aware quiet hours.
- T-R7: Ramadan streak features.

## Verdict
1. ChessMind's online core is sound: server-authoritative moves and clocks, rooms, a queue, draw/abort/rematch, friends and basic clubs. The safety, identity and integrity layer is missing entirely: no age gate, no unique handles, no block/report, no chat moderation, a global online-user broadcast, and Elo, weekly-wins and XP that can be farmed.
2. Against Lotus 4.0.6 the social surface is about 35% complete. Groups lack invites, the feed, weekly challenges, medals and perks. There are no live events, no push and no deep links. Takeback, claim victory, pools, provisional ratings, quick chat and history export are absent.
3. Fix safety and integrity first (P0 tasks 1–8). Then build an Arabic-first "Pro" layer Lotus does not have: school and coach clubs with homework, WhatsApp-native invites, Arabic AI-voiced broadcasts, and Ramadan- and prayer-aware events and reminders.
