# Boss Battles: design, balance and engineering review

Date: 2026-12-10. Read-only review of `chessmind/lib/features/boss_battles/**`, `native/chessmind_rs/src/boss_engine.rs`, `shared/boss_battles/parity_vectors.json`, `test/boss_battles_test.dart`, `core/storage/app_storage.dart` (rewards), `core/router/app_router.dart` and the docs.
Empirical work used a scratch copy of the pure-Dart engine (`boss_engine_dart.dart` + `boss_models.dart`, no Flutter imports) compiled AOT on a 12-thread Windows desktop. Harness: `scratchpad/boss_harness/` (`bin/sim.dart`, `bin/forced.dart`, `bin/profile.dart`, `bin/detail.dart`, `agg.py`; raw results in `out/`, `out4/`).

**How to read this.** The player is **White** and controls the boss (plus a White king). The **bot is Black** and plays a full 16-piece army. Difficulty only changes the Black bot. Every stage is won by checkmating the Black king and lost if the White king is checkmated. Draws come from stalemate, threefold repetition (the hash includes cooldowns and energy), or only kings left. A turn-1 checkmate by White is filtered out.

---

## 1. Rules sheet as the code implements them (not the docs)

Display names: hex_king = **Gambit / الدّاهية**, alien_pawn = **Locust / الجراد**, arcane_boss = **Alchemist / الخيميائي**, alien_ufo = **Shepherd / الرّاعي**, the_wall = **Juggernaut / الكاسح**.

Cooldown semantics: a cooldown of N is set when the ability is used and goes down by 1 on each later White turn. A "cd 3" ability can therefore be used again on the 4th White turn after use. The UI counter shows the remaining N.

### 1.1 Gambit (hex_king)
- **Setup:** White K e1, Gambit e2 with a **2-HP shield**. Black has the standard army.
- **Movement:** Gambit moves or captures 1 or 2 squares in any of the 8 directions and **jumps over** pieces. It attacks the same pattern, so its checks cannot be blocked.
- **Queen Leap** (toggle, cd 2; cd 1 once kills ≥ 4): move or capture 3 to 7 squares in a line, jumping over pieces.
- **Gravity Pull** (cd 3, shared `specialCd`): pick a Black non-king within Chebyshev distance 4. It is pulled up to 2 squares toward Gambit and **frozen for 1 Black turn**. Alternative use ("Guard"): teleport Gambit to an empty square next to the White king.
- **Summons:** every 2 White kills spawns a Hex Knight, then Bishop, then Rook, then Queen (cycling). Hex sliders x-ray through all pieces, and the Hex Knight moves as knight plus king. The spawn square is the nearest empty square to the **capture square**, not to Gambit or the king.
- **Nova:** with ≥ 5 kills, each Gambit move freezes all adjacent Black non-kings for 1 turn.
- **Shields (all stages):** a Black piece that "captures" a shielded White piece removes 1 HP and stays on its own square, so Black loses the tempo. If Black would still be in check, the shielded piece **recoils** to the nearest square from which it gives no check. If no such square exists, the capture goes through.

### 1.2 Locust (alien_pawn)
- **Setup:** K e1, Alien Pawns on d2 and e2.
- **Movement:** Alien Pawns push 1 (2 from rank 2) and capture diagonally forward. There is no en passant. On rank 8 they become an **Alien Beast** (queen movement).
- **Cloning:** a push clones +1 pawn beside it (right side first). A pawn capture spawns up to +2 pawns. The cap is **14 aliens**. When a Beast moves it leaves a pawn on the square it left.
- **Hive March** (cd 3): every alien that can step forward does so, except steps that would expose the White king. Pawns reaching rank 8 become Beasts.
- **Instant Mutate:** every 3 kills grants 1 charge. A charge turns any alien pawn into a Beast and uses the turn.

### 1.3 Alchemist (arcane_boss)
- **Setup:** K e1, Arcane on e2 (queen plus knight movement, an "Amazon") with a **1-HP shield and 5 energy on all difficulties**. Energy caps at 20.
- **Energy income:** captures give 1 for a pawn, 3 for a knight or bishop, 5 for a rook, 9 for a queen.
- **Frost Lock** (5 energy): freeze any Black non-king for 2 Black turns. With ≥ 3 kills it also freezes one adjacent Black piece.
- **Arcane Blast** (10 energy): centred on any square the Arcane could move to. It destroys every Black non-king in the 3×3 area, counts as kills and refunds energy by the value of what it destroyed.
- **Rune Shield** (12 energy): 1 HP, does not stack.

### 1.4 Shepherd (alien_ufo)
- **Setup:** K e1, UFO on e2.
- **Movement:** the UFO combines queen rays, a grasshopper hurdle (it lands on the square directly behind the first piece it meets) and a knight-rider (repeated knight jumps in one direction).
- **Tractor Beam:** moving onto a Black N, B, R or Q is not a capture. The UFO stays put and the target becomes a **Cow** (moves one square like a king) with a countdown of 2. While the UFO is alive, the Cow is removed after 2 Black turns. These abductions are not counted as captures in the summary.
- **Warp Swap** (cd 3): swap places with any Cow, or teleport next to the White king.
- **Mothership** (once per game): if White is checkmated while the UFO is alive, the UFO is sacrificed, the king moves to e2 (or the nearest safe square) and up to 3 White rooks spawn.

### 1.5 Juggernaut (the_wall)
- **Setup:** K e1 and an 8-square Wall filling rank 2. The Wall has **6 shared HP** and gains +2 HP once at turn 4.
- **Wall hits:** a Black piece capturing any Wall square removes 1 HP and bounces back. Knights jump over the Wall. At 0 HP the Wall disappears.
- **Advance:** push every piece in front of the Wall up one rank (the Wall stops at rank 7). A piece pushed off rank 8 is crushed. The push is blocked if the Black king would be crushed.
- **Retreat:** the mirror move. It is blocked by the White king.
- **Summon Spear Knight:** place one on any empty square directly in front of the Wall. Spear Knights move and capture **straight ahead** 1 or 3 squares. From turn 8 a summon creates two. From turn 12 they spawn with a 1-HP shield and a diagonal capture. A Spear Knight reaching rank 8 becomes a **Royal Lancer** (moves 1 or 3 squares orthogonally).
- **Dead summon:** with the Wall on rank 7 you can summon onto rank 8, and that Spear Knight can never move.

### 1.6 One-line summaries
| Boss | Rule summary |
|---|---|
| Gambit | 2-HP shielded jumper (1–2 squares) with Queen Leap (3–7), Gravity Pull/teleport, x-ray summons every 2 kills, freeze nova at 5 kills. |
| Locust | Two cloning pawns: +1 per push, +2 per capture, cap 14. Hive March (cd 3) advances all; a mutate charge every 3 kills; rank 8 makes a queen-like Beast. |
| Alchemist | Shielded Amazon (Q+N) with an energy economy: Frost 5, 3×3 Blast 10 (refunds), Shield 12. Starts with 5 energy and a shield. |
| Shepherd | Queen + hurdle + knight-rider UFO. Moving onto a piece turns it into a Cow that vanishes in 2 turns; Warp Swap; one-time Mothership rescue. |
| Juggernaut | 8-wide 6-HP wall that pushes and crushes, summons straight-moving Spear Knights (×2 at T8, shielded at T12) that promote to Lancers. |

---

## 2. Measured balance

### 2.1 Method
- **Black bot:** the shipped `BossEngineDart.pickBestMove(state, diff, budgetMs: 180)`, exactly as the controller calls it. Depth caps are Easy 2, Medium 3, Hard 4, with a 180 ms clamp. Iterative deepening stops once 70% of the cap is used. This is the code path for **Web, and for any native build where the Rust symbols are missing**. Android and iOS use the Rust twin, which searches deeper (see §3).
- **White player models:**
  - `random`: picks uniformly among legal actions. A floor for "button masher".
  - `greedy`: casual player. Takes a mate-in-1, otherwise maximises material after Black's best capture reply, with small noise.
  - `search2`: a solid tactical player. 2-ply negamax with the engine's Medium evaluation, choosing randomly among moves within 15 cp of the best.
- **Volume:** 540 games (12 per cell), 11 games in parallel, capped at 240 plies (120 turns).
- **Caveat:** parallel load slightly reduces the depth the bot reaches. The single-process profile in §3 is the clean measurement.

### 2.2 Win rates for the White player (W / L / D %, median turns of White wins)

| Boss | Diff | random | greedy (casual) | search2 (solid) | Bot depth reached (search2 games) |
|---|---|---|---|---|---|
| Gambit | Easy | 16/58/16 (8% unfinished) | **100/0/0 · 2 turns** | **100/0/0 · 2** | d2 100% |
| Gambit | Medium | 0/75/25 | **100/0/0 · 2** | **100/0/0 · 2** | d2 50%, d3 50% |
| Gambit | Hard | 0/83/16 | **100/0/0 · 2** | **100/0/0 · 2** | d2 33%, d3 66% |
| Locust | Easy | 8/33/58 | 91/8/0 · 7 | 91/8/0 · 7 | d2 |
| Locust | Medium | 0/50/50 | 83/0/16 · 11 | 58/16/25 · 8 | d2 92% |
| Locust | Hard | 8/58/33 | **100/0/0 · 12.5** | 58/41/0 · 6 | d2 78%, d3 18% |
| Alchemist | Easy | 0/66/33 | 66/25/8 · 3 | **100/0/0 · 3** | d2 |
| Alchemist | Medium | 8/66/25 | 75/8/16 · 14 | **100/0/0 · 3** | d2 41%, d3 50% |
| Alchemist | Hard | 0/83/16 | **91/8/0 · 9** | 75/8/16 · 4 | d2 100% |
| Shepherd | Easy | 0/50/50 | **100/0/0 · 2** | **100/0/0 · 2** | d2 |
| Shepherd | Medium | 8/16/75 | 58/0/41 · 9 | 83/0/16 · 16 | d2 44%, d3 43% |
| Shepherd | Hard | 0/91/8 | 33/16/50 · 9 | 41/33/25 · 8 | d2 85% |
| Juggernaut | Easy | **50/8/16** (25% unfinished) | 58/16/25 · 10 | 66/0/33 · 6.5 | d2 |
| Juggernaut | Medium | 33/0/41 (25% unf.) | 50/16/33 · 37.5 | 50/8/33 · 35 | d2 74%, d3 24% |
| Juggernaut | Hard | 25/58/16 | **8/83/8** · 15 | 33/33/16 · 11 | d2 43%, d3 45% |

Every draw was by repetition. There were no stalemates, no engine exceptions and no `null` bot replies in 540 games.

**What happens when Hard actually reaches its intended depth.** I reran Black at a fixed depth 4 with no time cap, standing in for Rust on a fast phone (6 games per cell):

| Boss (Hard, depth 4) | greedy W/L/D | search2 W/L/D | Bot think avg / max |
|---|---|---|---|
| Gambit | 100/0/0 (2 turns) | 100/0/0 (2 turns) | 0.5–0.8 s / 1.2 s |
| Locust | 0/100/0 | 16/83/0 | 1.4–1.6 s / 8.8 s |
| Alchemist | 16/83/0 | 0/100/0 | 2.8–3.0 s / 10.4 s |
| Shepherd | 0/66/33 | 0/80/20 | 1.9 s / 9.5 s |
| Juggernaut | 0/50/50 | 66/33/0 (34.5 turns) | 1.7 s / 8.1 s |

### 2.3 Findings

1. **Gambit has a forced checkmate in two moves on every difficulty (P0).**
   - `bin/forced.dart` searched the start position exhaustively and found a forced mate in 2: Queen Leap e2xe7+, then whatever Black plays, mate next move.
   - Example line: …Nxe7 bounces off the 2-HP shield, Gambit recoils to d6, then Gxd7#. The second kill summons a Hex Knight next to d7, which seals the net.
   - Because the mate is forced, **no search depth can fix it.** Rust Hard at depth 6 loses the same way.
   - All 72 greedy and search2 games on this boss ended in 2 turns. That is 650 XP and 3 stars in about 6 moves.
   - Contributing rules: Queen Leap may capture with check on turn 2; the shield recoil gives Gambit a free reposition; summons spawn next to the capture square.
2. **Alchemist is won in a median of 3–4 turns at every difficulty** against the shipped Dart bot (100% for search2 on Easy and Medium).
   - Typical line: Arcane e2–e6, then a knight-jump capture on d8, then the shield bounce, then mate on c7.
   - Cause: the free shield plus 5 starting energy on all tiers. Design note Q10 says "free starting Shield on Easy only".
   - This is not a forced mate (none exists within 3 moves), so a deeper bot does defend: depth 4 drops search2 to 0%.
3. **Shepherd on Easy is won in 2 turns.** Tractor Beam h8 on move 1, the Easy bot answers …e5, then UFO xe5#. The line is deterministic, so every Easy game is identical.
4. **The difficulty curve is inverted or flat.**
   - Locust and Alchemist are as easy or easier on Hard than on Medium for a casual player (greedy: Locust 83%→100%, Alchemist 75%→91%).
   - Root cause in `_evaluate`: the "hanging piece" term (Black pieces attacked by White lose a quarter of their value) is in the `else if (diff == medium)` branch only. Hard gets stage-specific terms but **no threat awareness**.
   - Hard also rarely finishes depth 4 within 180 ms (see §3), so in practice it searches at Medium depth with a worse evaluation.
5. **Stage order does not escalate.**
   - For a casual player: stage 1 is 100% at all tiers, stage 2 is about 90%, stage 3 is 66–91%, stage 4 falls from 100% to 33%, stage 5 falls from 58% to 8%.
   - Juggernaut Hard is the only real wall (a casual player loses 83%), while a random clicker beats Juggernaut Easy 50% of the time.
6. **Hard's strength depends on hardware.**
   - The same "Hard" ranges from beatable in 3 turns (Dart within 180 ms, about depth 2–3) to near-unbeatable for a casual player (depth 4: 0–16% wins).
   - So a star is worth something different on Web, on a low-end Android phone and on a flagship running Rust (depth 6 + transposition table + quiescence).
7. **The games repeat.**
   - The bot is fully deterministic. Easy returned the same move twice at all 19 probe positions.
   - With search2 as White, the first 60 characters of the move log were identical in 12 of 12 games for Shepherd at all tiers and Alchemist on Easy, and took only 3–5 distinct forms for Gambit, Locust and Alchemist.
   - Once a winning line is found it can be replayed and shared (for example on YouTube), which makes stars worthless.
8. **Repetition draws are common** in casual play: 16–75% of random and greedy games. The Dart search has no repetition awareness; Rust treats repetition as 0. Players who shuffle get "Battle Drawn" and no explanation of how to avoid it.
9. **Ability usage by solid play** (share of White actions):
   - Gambit: Queen Leap 50% (because of the 2-move mate).
   - Locust: Hive March and Mutate are used in under 6% of actions. Plain pawn pushes dominate because cloning on every push already gives the value Hive March is meant to provide.
   - Alchemist: Frost 5–15%; Blast fires rarely (12 blasts across 108 games); Shield was **never** cast.
   - Shepherd: Tractor Beam 11–22%; Warp Swap 0–4%; Mothership fired 8 times.
   - Juggernaut: Summon 20–52%, Advance 3–30%, Retreat 0–10%.
   - Rune Shield, Warp Swap and Retreat are effectively dead buttons, and Hive March is a weak one.

---

## 3. Engine and AI quality

| Aspect | Dart (`boss_engine_dart.dart`, Web/fallback) | Rust (`boss_engine.rs`, Android/iOS/Windows) |
|---|---|---|
| Search | Plain alpha-beta negamax with iterative deepening. No transposition table, no quiescence, no repetition check, no killer/history ordering. The root is not reordered by the previous best move. | Negamax + 16K-entry TT + quiescence (Hard only, 3 plies) + repetition = 0 + PV move first at the root. |
| Depth cap E/M/H | **2 / 3 / 4** | **2 / 4 / 6** (matches design Q14) |
| Time cap | `clamp(25, 220)`; checked at every node | `clamp(25, 180)`; checked every 512 nodes |
| Evaluation | Material (Easy uses de-valued boss pieces) + centralisation. Medium adds the "attacked piece" penalty. Hard adds stage terms but not the threat term. | Identical evaluation |
| Easy "blunder" | On even turn numbers only, if the 2nd-best root move is within 90 cp of the best, play it | Same |
| Parity tests | 33 rules vectors. **No AI vectors**, so the search divergence is untested. | Same |

**Time to reach each depth** (single process, Dart AOT on desktop, positions from real games; `profile.txt`). Values are depth 2 / depth 3 / depth 4:

| Boss | Medium d2 / d3 / d4 | Hard d2 / d3 / d4 |
|---|---|---|
| Gambit | 4–85 ms / 38–862 ms / 0.3–4.9 s | 3–40 ms / 43–943 ms / 0.2–3.5 s |
| Locust | 3–8 / 77–138 / 276–780 ms | 3–57 / 66–108 / 231–689 ms |
| Alchemist | 7–17 / 161–321 / 820–1048 ms | 4–17 / 132–213 / 618–1134 ms |
| Shepherd | 4–40 / 83–201 / 311–2567 ms | 2–14 / 71–206 / 432–1684 ms |
| Juggernaut | 10–25 / 130–236 / 981–1751 ms | 5–9 / 108–146 / 574–907 ms |

What this means:
- The 180 ms budget and the "stop at 70% of the cap" rule mean the Dart bot **only completes depth 3 on a fast desktop**. A partially searched depth is thrown away.
- On a low-end phone running Dart (the fallback path) or on Web WASM, which are typically 3–8× slower, **Medium and Hard collapse to depth 2**. Hard is then Easy minus the blunder, and the tiers barely differ.
- Rust has the same 180 ms cap but is faster and has a transposition table, so it is probably 2–3 plies deeper.
- The result is that Android and Web give **different difficulties under the same star label**. The design doc promises "~2000+ ELO ability-aware"; that is not what the Dart path delivers.

**Performance hot spots:**
- `legalActionsFast` copies the whole board and runs a 64×64 `isSquareAttacked` check for **every** pseudo-move.
- `legalActionsDetailed` runs a full reply generation per White action to set `causesStalemate`. On desktop JIT that costs up to 76 ms; on Web it runs on the UI thread.
- On Web, `pickBestMove` also runs on the main thread (the `kIsWeb` branch skips `runCompute`), so the UI freezes for about 200 ms on every bot turn.
- Suggested fixes: incremental attack maps, or only computing stalemate flags lazily for the selected piece.

**Robustness (controller, `boss_controller.dart:698-758`):**
- `_runBotReply` has **no try/catch**. If the Rust FFI, JSON parsing or the isolate throws, `isBotThinking` stays true forever and the game soft-locks.
- The fallback `BossEngineDart.applyAction(current, const BossAction())` can never succeed: from = -1 is never a legal action. That makes it dead code.
- The last-resort fallback `current.copyWith(turn: BossSide.white)` **gives White a second consecutive move** and corrupts the game. It should set a terminal outcome or surface an error instead.

**Difficulty believability:**
- Easy does not make human-like mistakes. It plays a near-best move every turn, and at most swaps to the 2nd-best within 90 cp on even turns.
- Real human-like Easy behaviour would be things like: overlooking a threat to its own piece with some probability, missing captures by the boss's special movement, or choosing from the top 5 moves by softmax with temperature.
- Hard is not "ability-aware" in any meaningful sense at depth 2–3. It still walks into Queen Leap and shield-recoil tactics.

**Rules issues confirmed in code:**
- **Spear Knight summoned on rank 8 is dead.** Summoning is allowed when the front rank is 7 (`frontRank <= 7`), Spear Knights only move forward, and they are not auto-promoted.
- **Hex summons spawn next to the capture square** (`origin = to`), often inside the enemy camp. This is part of the 2-move mate. The briefing calls the summon a "guard", which implies it appears near the king.
- **Check highlight is driven only by `'check'` events** (`_isSideInCheck` scans `recentEvents`). After Undo, `recentEvents` is cleared, so a king that is still in check loses its red glow.
- **Rune Shield and the starting shield behave the same**, but the HUD shows "Shield 1" with no explanation of how the bounce works.

---

## 4. UX and feel

- **Entry and discovery:**
  - The signature feature sits behind a 36 dp app-bar `IconButton` (`play_screen.dart:265`) and a tonal button deep inside the new-game sheet.
  - ADR Q3 promised a **featured card** on /play.
  - There is no hero art, no "continue the campaign" prompt and no star progress on the Play tab.
- **Onboarding:**
  - The briefing sheet is text only: 3 cards, auto-shown once per stage.
  - Only Gambit's card says what the win condition is. None says plainly "you are White and control the boss".
  - There is no board diagram, no "try the ability" sandbox and no first-move hint.
  - Copy is dense with numbers ("Queen Leap (2-turn cooldown, 1 after 4 kills), Gravity Pull/Rescue every 3 turns…").
  - The difficulty descriptions are inaccurate. Easy says "Ignores custom abilities", but the search does consider them. Hard says "Fully ability-aware", but it searches at depth 2–3.
- **First frame:** `bossBattleProvider` is a global Notifier and `startBattle` runs in a post-frame callback. The first frame shows the **previous battle**, or the default Gambit/Easy board.
- **Readability of special pieces and statuses:**
  - Badges use `math.max(8, sqSize*0.16–0.21)` px fonts, so 8–9 px on phones.
  - The frozen badge and the Cow timer both sit at top-right and **overlap on a frozen Cow**.
  - The shield badge (top-left) collides with the rank coordinate on the a-file.
  - Frozen state is shown mainly by a light-blue tint, which is colour-only; `colorBlindMode` only swaps the board scheme.
  - The Wall is a single overlay, and HP is shown only in the HUD text.
- **Missing information:**
  - No display of which squares Black attacks (danger squares for the boss).
  - No preview of a Gravity Pull destination.
  - No preview of a Spear Knight's reach.
  - No list of Cows with their countdowns.
- **Ability UI:**
  - Ability buttons are compact (about 50 dp tall, 11.5 px labels) with terse English abbreviations ("Pick Sq").
  - Enabled versus disabled is shown only by 45% opacity.
  - The cooldown count is in the label, but there is no ring or progress indicator, and no tooltip or long-press explanation.
  - Shepherd's dock wastes 2/3 of its width on a static hint.
  - Arcane Blast needs a tap on the target, then a tap on "Cast". That flow is good, but the button changes meaning silently.
- **Juice:**
  - 10 short boss SFX (8–17 KB WAVs) and 4 haptic levels; `reduceVisualEffects` turns off shake and VFX.
  - **No piece-move animation.** Pieces teleport, even though ADR-0007 promised a 140 ms glide.
  - The bot's move is shown only as a last-move tint plus a fixed ≥180 ms delay, so bot replies feel robotic and instant.
  - No victory celebration (confetti, boss defeat animation, or boss "voice lines" in the briefing tone).
- **Summary dialog:**
  - Shows turns, captures, abilities, XP, a share card and next stage.
  - Captures miss Cow abductions and Arcane Blast kills on Black's turn.
  - There is no "how you lost" or "what to try" coaching, no replay, and no challenge goals.
  - The Arabic defeat title "انتهت المعركة" ("the battle ended") is euphemistic, while the share text says "هزيمة" ("defeat").
- **RTL and Arabic:**
  - The board is correctly forced to LTR.
  - Arabic strings mix Latin tokens (HP, AoE, 3×3) and awkward calques: "تجميد محيط" for AoE chill, and "استدعاء حارس" used for a piece that is not a guard.
  - The English abbreviation "Pick Sq" has no clear Arabic counterpart in tone.
  - The names diverge between languages (Gambit ≠ الدّاهية; Shepherd for a UFO). Fine stylistically, but a glossary is needed.
- **Accessibility:**
  - Zero `Semantics` across the board, dock and HUD.
  - Squares are bare `GestureDetector`s with no labels ("e7, Black knight, frozen 2 turns").
  - No keyboard or tap-only alternative is announced.
  - Status is shown by colour and tint only.
  - The 8 px text fails WCAG.
- **Free Play:**
  - The global switch unlocks all stages (the router guard honours it).
  - Results still call `recordBossBattleResult`, so **stars, XP, streak credit and unlock flags are awarded in Free Play**.
  - That bypasses the whole progression system.
- **Progression copy:** Medium and Hard can be picked before Easy is won. That is fine, but the Easy copy says "no Undo for the 2nd star" while Undo is simply unavailable on Medium.

---

## 5. Progression and retention

**Current loop:** 5 stages × 3 stars = 15 stars. First-time stars give +100/+200/+350 XP (3,250 XP total). Replays give +15 XP, at most 3 per day. Winning any tier unlocks the next stage. There is a best-turns field but it is not shown anywhere meaningful.

**Problems:**
- The loop finishes in one sitting. Gambit gives 3 stars in 6 moves.
- There is no reason to come back after 15 stars.
- Nothing ties the mode to ChessMind's training loop (puzzles, openings, endgames).
- There are no social or competitive hooks beyond a share PNG.

**Proposed meta-game (layered, all offline-first, syncable through the existing `UserStats` / `sync_merge.py`):**
1. **Boss Mastery ranks** (Bronze → Silver → Gold → Mythic per boss).
   - Each boss gets 3 stars plus **3 challenge seals**. Examples: "Win Hard in ≤ 12 turns", "Win without using Queen Leap", "Win with your shield intact", "Win Juggernaut without the Wall dropping below 3 HP".
   - Seals give cosmetic rewards, not XP, which avoids inflation.
   - The Player Card shows the highest Mastery rank.
2. **Daily Boss** (seeded).
   - One boss per day, chosen by a seed shared by all players, plus 1–2 **modifiers**. Examples: "Black starts with an extra Knight", "Frost costs 4", "Cows abduct in 1 turn", "Wall starts on rank 3", "No castling".
   - Leaderboard by fewest turns, then least time.
   - The rules engine is deterministic, so the server can **replay and verify** submissions with the Rust engine. A Python port is not needed if the server calls the same JSON API through a CLI build of `chessmind_rs`.
3. **Weekly Gauntlet / Boss Rush.**
   - Five bosses back to back on Medium.
   - The White king's "morale" or one shield carries over between fights.
   - Relics are drafted between fights (roguelite layer); see the next item.
   - Score is total turns. Weekly leaderboard plus a cosmetic banner.
4. **Relics earned in Training** (this connects Boss Battles to the learning loop).
   - Solve N themed puzzles to earn a relic.
   - Examples: 10 fork puzzles → *Fork Fang* (Hydra +1 Double Bite). 5 pin puzzles → *Archer's Eye* (+1 Pin Shot range). An endgame lesson → *Lantern* (shows key squares). Opening drills → *Tempo Charm* (first ability cooldown −1).
   - Equip 1 relic per battle. Relic runs are tagged and do not count for stars or leaderboards, which keeps stars pure.
5. **Story or campaign map.**
   - Replace the flat list with a "Realms" path: each boss node is preceded by 2–3 **skill nodes** (curated puzzles or mini-drills that teach the skill the boss tests).
   - The boss is the exam. Losing suggests the matching drill: "You lost Juggernaut by exposing your back rank → 3 back-rank puzzles."
6. **Endless "Siege" mode.** After each Black army is mated, the next army arrives with +1 piece or a modifier. Track the best wave.
7. **Achievements and cosmetics.** Boss-themed piece skins, board themes, profile frames and an animated boss portrait unlocked at Gold Mastery. Achievement examples: "Abduct 50 Cows", "Crush 10 pieces at the edge", "Win with 14 Locusts on the board".
8. **Replays and sharing.** A GIF/MP4 of the winning sequence (the event list already exists) and a "challenge a friend to beat my turn count" deep link.
9. **Anti-memorisation built in.**
   - Seeded per-game randomness in the bot: Easy uses softmax over the top 5 moves; Medium picks among the top 3 within 40 cp; Hard picks among the top 2 within 15 cp.
   - A small per-stage opening book for Black.
   - Daily modifiers.

### 5.1 New boss concepts (each teaches a real chess skill)

**A. Hydra (الهيدرا) — Skill: forks and double attacks**
- **Setup:** White K e1 and a Hydra on g1 (knight movement, 1-HP shield). Standard Black army.
- **Fork Sense (passive):** after the Hydra moves, if it attacks 2 or more Black pieces worth at least 3 each, or the king plus any piece, that is a **Fork**. A Fork earns 1 *Head* (max 3). Easy shows glowing fork squares; Medium and Hard do not.
- **Double Bite** (spend 1 Head): if a Fork from your previous move is still standing, capture **both** forked pieces this turn. The Hydra lands on the more valuable one. The king cannot be bitten; a royal fork instead bites the other piece and keeps the check.
- **Spawn:** every 2nd Head spent summons a normal White Knight next to the White king, so more forking units come into play.
- **Bot design:** Hard gets an evaluation term for "forkable configuration" (two valuable pieces a knight's distance apart, or the king plus a loose piece) and avoids it.
- **Lesson:** spotting knight forks, royal forks and the "loose pieces drop off" principle.
- **Win:** checkmate.

**B. Archer (الرامي) — Skill: pins and skewers**
- **Setup:** White K e1 and an Archer on c1 (bishop movement plus 1-square orthogonal steps, 1-HP shield).
- **Pinning Gaze (passive):** a Black piece absolutely or relatively pinned by the Archer (sitting on the Archer's diagonal in front of a more valuable Black piece or the king) is **Frozen** while the pin holds. This makes pins visible and painful.
- **Skewer Shot** (cd 3): if a Black piece on the Archer's diagonal has a less valuable Black piece behind it, capture the front piece and push the rear piece one square further along the line. This mirrors the skewer.
- **Second Bow:** at 4 kills, a second Archer appears on the opposite-coloured squares (teaches the bishop pair).
- **Bot design:** Hard evaluates "pieces on the Archer's line" and unpins proactively.
- **Lesson:** absolute vs relative pins, skewers, and lining up pieces on the same diagonal.
- **Win:** checkmate.

**C. Twin Towers (البرجان) — Skill: back-rank mates and the two-rook "ladder" mate**
- **Setup:** White K e1 and Towers on a1 and h1 (rooks, 1-HP shield each).
- **Linked Fortification (passive):** while both Towers see each other on an open rank or file, both are shielded (shield regenerates each turn) and the squares between them cannot be crossed by Black sliders. This teaches connected and doubled rooks.
- **Ladder Step** (cd 2): if both Towers are on the same rank, push both forward one rank at once (the lawnmower). They cannot step onto occupied squares.
- **Back-Rank Bounty:** if a Tower gives check on Black's back rank while all of the Black king's escape squares are blocked by Black's own pieces, the check is marked "Back-Rank!" with a slow-motion highlight. Mate there gives a Mastery seal.
- **Bot design:** Easy never makes luft. Hard makes luft (h6/g6) when the back rank is threatened, which teaches that luft is the defence.
- **Lesson:** back-rank weakness, rook on the 7th rank, and the ladder mate.
- **Win:** checkmate.

**D. (Optional endgame boss) Shadow King (ملك الظل) — Skill: opposition and key squares**
- **Setup:** an endgame-sized board. White K plus 3 pawns versus Black K plus 4 pawns.
- **Win condition:** promote any pawn **or** checkmate.
- **Opposition Pressure:** when your king takes the direct opposition and it is Black to move, a "Shove" event explains that the Black king must give way.
- **Lantern ability** (Easy): shows the key squares of the selected pawn.
- **Lesson:** this links the boss mode to the endgame curriculum.

---

## 6. Prioritised improvement plan

Effort: S = under 1 day, M = 1–3 days, L = 1–2 weeks.

### P0: bugs and exploits
| # | Task | Files | Effort | Acceptance criteria |
|---|---|---|---|---|
| 1 | **Close Gambit's forced mate in 2.** Queen Leap may not capture or give check before White turn 4, **or** a Leap may not land adjacent to the Black king. Recoil returns the shielded piece to its origin square instead of a free "nearest non-check" square. Summons spawn next to the White king or Gambit. | `boss_engine_dart.dart` (`_generatePseudo`, `_applyUnchecked` shield branch, `_findShieldRecoilSquare`), `boss_engine.rs` twins, `parity_vectors.json` | M | `forced.dart` finds no forced mate within 3 moves for any boss. New parity vectors cover the recoil and summon origin. A casual-player (greedy) win rate on Gambit Easy is ≤ 85% with a median of ≥ 8 turns. |
| 2 | **Make Free Play award nothing.** Skip `recordBossBattleResult` (or record it with a `practice: true` flag and no XP, stars, unlocks or streak) when the stage was entered through Free Play. Show a "Practice" badge. | `boss_controller.dart`, `boss_map_screen.dart`, `app_storage.dart`, `app_router.dart` | S | A unit test shows that a Free Play win leaves XP, stars and unlocks unchanged. The HUD shows "Practice". |
| 3 | **Harden the bot reply.** Wrap `pickBestMoveAsync` in try/catch with a timeout of 3× the budget. On failure, fall back to Dart in an isolate, and if that also fails, end the game with an error state and offer a rematch. Delete the dead `const BossAction()` path and the `copyWith(turn: white)` double move. | `boss_controller.dart:698-758`, `boss_engine_client.dart` | S | Injecting a throwing engine leaves `isBotThinking=false` within 3 s, and the game never gives White two moves in a row (test). |
| 4 | **Fix the first frame and stale state.** Make `bossBattleProvider` autoDispose or family-keyed by (stage, difficulty), or call `startBattle` synchronously before the first build. Derive the check highlight from `isInCheck(state)`, not from events. | `boss_controller.dart`, `boss_battle_screen.dart`, `boss_board_widget.dart` | S | A widget test shows the first pumped frame has the correct stage and turn 1. After Undo into a check position, the king glows. |
| 5 | **Spear Knight on rank 8:** either disallow summoning there or auto-promote to Royal Lancer. **Count abductions and blasts in summary captures.** | engines + parity vectors; `boss_controller.dart` (`_runBotReply` should diff Black's piece count) | S | Parity vector `wall_summon_rank8_promotes` passes. Summary captures equal the total Black material removed. |

### P1: balance and AI
| # | Task | Files | Effort | Acceptance criteria |
|---|---|---|---|---|
| 6 | **Unify Dart and Rust search, and use a node budget instead of wall-clock.** Port the TT, quiescence and PV ordering to Dart (or drop them from Rust). Search to a fixed **node budget** per tier, so strength is the same on every device. Keep the wall-clock cap only as a safety net. | both engines, `boss_battles_test.dart` | M | New "AI parity" vectors: same state, tier and seed give the same move in Dart and Rust. Hard reaches the same depth on Web and Android. |
| 7 | **Fix the evaluation tiers.** Give Hard the threat (hanging-piece) term plus ability-threat terms: squares reachable by Queen Leap, Tractor Beam, or Blast clusters. Calibrate the target win rates in the next row against the harness players. | `_evaluate` / `evaluate` | M | Target for a casual player: Easy 85–95%, Medium 50–65%, Hard 20–35%, on every boss. Measured on 50+ games per cell with the harness in CI (a nightly job). |
| 8 | **Make Easy human-like and stop memorisation.** Seeded softmax move choice (temperature per tier) and occasional "missed threat" blunders on Easy. Seed from the game id; store the seed in state so replays stay reproducible. | engines, `BossState` (add `seed`) | M | 12 identical White lines produce ≥ 6 distinct Black responses by move 3. Easy blunders a piece in about 1 of 8 games. |
| 9 | **Retune the outliers.** Alchemist: starting shield and 5 energy only on Easy (as Q10 specifies). Shepherd: no Tractor Beam on turn 1, and Cows abduct in 3 turns on Easy. Juggernaut: Hard HP +1, and make the Easy bot attack the Wall less passively. Locust: Hive March cd 2, and make it also clone. | engines, `boss_catalog.dart` copy, docs | M | Win-rate matrix from #7 holds. Every ability is used in ≥ 5% of solid-player games (or is removed). |
| 10 | **Performance.** Incremental attack maps or piece lists in `legalActionsFast`. Compute `causesStalemate` lazily for the selected piece only. On Web, run the bot in a Web Worker (or yield with `Future.delayed`) so the UI thread is not frozen. | `boss_engine_dart.dart`, `boss_engine_client.dart`, `boss_controller.dart` | M | `legalActionsDetailed` ≤ 8 ms worst case on a reference mid-range phone. No frame over 32 ms during the bot turn on Web. |

### P1: UX polish
| # | Task | Files | Effort | Acceptance criteria |
|---|---|---|---|---|
| 11 | **Featured entry card on /play** with hero art, the next boss, stars and a "Continue" button. Replace the 36 dp icon. | `play_screen.dart` | S | The card is ≥ 120 dp tall and is the first item below the board. The tap target is ≥ 48 dp. |
| 12 | **Interactive briefing.** A 3-step guided first turn per boss with an arrow and highlight on the ability. Add a "You play White · Checkmate the Black king" banner. Show live cooldown rings on buttons. Long-press any special piece or status for a tooltip. Fix the inaccurate difficulty text. | `boss_briefing_sheet.dart`, `boss_battle_screen.dart`, `boss_catalog.dart` | M | First-time players do their first ability correctly in ≥ 80% of sessions (analytics event). All copy matches the code. |
| 13 | **Status readability and accessibility.** Badges at least 12 sp with a fixed layout (frozen top-left, timer top-right, shield bottom-left), no overlaps. Icon or pattern overlays for colour-blind players. `Semantics` labels on every square and HUD element. Ability buttons ≥ 48 dp with Arabic-first labels. Piece-move animation (140 ms) and a bot "thinking" pulse of 400–900 ms. | `boss_board_widget.dart`, `boss_battle_screen.dart` | M | TalkBack reads "e7, Black knight, frozen, 2 turns". Golden tests show no badge overlap. WCAG text-size check passes. |

### P2: meta-game
| # | Task | Files | Effort | Acceptance criteria |
|---|---|---|---|---|
| 14 | **Mastery seals + Daily seeded Boss + leaderboard.** Challenge objectives per boss. Daily seed and modifiers. Server-side replay verification with the Rust engine. Turn-count leaderboard. | new `boss_meta/`, `app_storage_models.dart`, `server/app/*`, `sync_merge.py` | L | A Daily Boss is playable offline and syncs. Forged results are rejected by replay validation. Day-7 retention of Boss players is tracked. |
| 15 | **Training ↔ Boss loop.** Relics earned from themed puzzles and lessons, and a skill-node campaign map before each boss. Then ship one new skill boss (Hydra/forks) as the proof. | `boss_map_screen.dart` → campaign map, puzzles and endgame controllers, engines | L | Losing a boss suggests the matching drill. Relic runs are excluded from stars. Hydra passes harness balance targets and has ≥ 10 parity vectors. |

Also worth doing (not in the top 15):
- Sync the docs to the code (or the code to the docs) and mark the docs as "historical".
- A glossary of AR/EN names.
- A "how to avoid repetition" hint when a threefold is near.
- A summary "coach line" generated from the event log.
- A boss defeat animation.

---

## Appendix: reproducing the numbers
- Build: `dart compile exe bin/sim.dart -o sim.exe`.
- Run: `sim.exe <stage> <diff> <random|greedy|search2> <games> <seed> [budgetMs=180] [maxPlies=240] [blackFixedDepth]`.
- Forced-mate probe: `forced.exe <maxMoves> [stage]`. Results: Gambit has a forced mate in 2. Locust, Juggernaut, Alchemist and Shepherd have none within 2 moves; Alchemist and Shepherd also have none within 3.
- Profile: `profile.exe 4`. Output: `profile.txt`.
- Raw results: `out/*.jsonl` (540 games at the shipped settings) and `out4/*.jsonl` (Hard at a fixed depth 4).
- Juggernaut at depth 4 finished after the main tables were drafted; its row is now filled in §2.2. It is the only boss where the solid player still wins most games (66%) against a depth-4 bot, while the casual player wins none.
