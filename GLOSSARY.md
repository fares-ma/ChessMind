# ChessMind

An interactive bilingual (Arabic and English) chess training, coaching, and game-review platform spanning mobile/tablet clients and a central chess intelligence server.

## Accounts & Identity

**ChessMind Account**:
A registered player identity authenticated by email and password that owns and synchronizes training progress, ratings, streaks, and saved games across multiple devices.
_Avoid_: Server key, sync key, API user, online account

**Guest Session**:
An automatic, zero-setup player identity created on first launch that works offline and connects directly to the platform without requiring registration.
_Avoid_: Anonymous key, local-only profile, unconfigured state

**Linked Chess Handle**:
A public username on an external chess site (Lichess or Chess.com) attached to a player's profile to import games, analyze opening performance, and compute their rarity card.
_Avoid_: Login account, chess password, OAuth login

## Coaching & Play Modes

**Move Coach**:
The built-in chess instructor that classifies every move's quality and explains its tactical or positional idea directly on the board without external configuration.
_Avoid_: AI chat, external coach

**Coaching Mode**:
A live play mode where the Move Coach evaluates each move immediately on the board with quality badges, short explanations, and continuation arrows.
_Avoid_: Assisted play, hint mode

**Match Mode**:
A distraction-free competitive game mode against a bot with all live coaching hidden until automatic post-game review begins.
_Avoid_: Silent mode, raw play

**Flash Positions**:
Rapid pattern-recognition drills where a player identifies the critical tactical or positional idea under short time pressure.
_Avoid_: Speed puzzles, quick quiz

**Playout**:
An interactive sparring drill where the player converts or holds a specific advantage from a curated middlegame or endgame position against optimal resistance.
_Avoid_: Practice game, custom FEN bot

**Player Card**:
A collectible profile summary displaying a player's rarity tier, strengths, streak, and aggregate ratings from their training and Linked Chess Handles.
_Avoid_: User badge, stats header

**BYOK LLM Key**:
An optional player-supplied credential for a third-party language model used solely for open-ended conversational Q&A in advanced settings.
_Avoid_: Server API key, sync token, ChessMind key

## Curriculum & Progression

**Rank**:
One of ten progressive mastery tiers (`Starter`, `Beginner`, `Novice`, `Apprentice`, `Graduate`, `Adept`, `Expert`, `Master`, `Grandmaster`, `Legend`) earned through training XP and displayed on the Learning Path and Profile.
_Avoid_: Piece rank, Pawn tier, Elo badge

**Learning Path**:
A winding visual sequence of interactive lessons and practice drills representing a player's progression through a training pillar (Foundations, Openings, or Endgames).
_Avoid_: Course list, dashboard feed, module accordion

**Section**:
A themed chapter within a Learning Path grouped beneath a full-width colored header banner.
_Avoid_: Stage card, unit box

**Move Classification**:
The seven-tier post-game move quality taxonomy (`Your Theory`, `Only Move`, `Best Move`, `Good Move`, `Inaccuracy`, `Mistake`, `Blunder`).
_Avoid_: Centipawn bucket, brilliant tag

## Packaging, Engine & Deep Training

**Full Edition**:
The `arm64-v8a` Android distribution (`full` flavor) bundling Stockfish 19 Big NNUE (`93.95 MB`), offline databases, and humanized MultiPV play under `com.chessmind.chessmind`.
_Avoid_: Pro APK, desktop build

**Lite Edition**:
The compact Android distribution (`lite` flavor, `arm64-v8a` / `armeabi-v7a`) excluding the Big NNUE network (~45–55 MB) while keeping Stockfish Light NNUE, all offline databases, and identical package signing for seamless upgrades.
_Avoid_: Demo build, reduced app

**Human-Like Bot**:
An AI opponent powered by Stockfish MultiPV combined with ChessMind's Elo-banded `BinaryOpeningBook` (`U14`, `Mid`, `Hi`, `All`) and rating-scaled move & time-pressure heuristics (0 MB extra runtime overhead, matching Lotus Chess 4.0.6's architecture).
_Avoid_: Maia-2 runtime, ONNX bot

**Dynamic Opening Course**:
An offline interactive repertoire course synthesized either from the player's own recent games (**Built From Your Games**) or from `BinaryOpeningBook` human move frequencies (`Top 30–100` practical positions per opening), supporting White/Black filtering and user-preferred move overrides.
_Avoid_: Static JSON chapter, cloud-only tree

**Today's Workout**:
The compact daily habit card pinned at the top of `Learn` surfacing the next unfinished mission step and triggering real completion upon finishing the underlying drill, review, or lesson, paired with **Streak Score** recovery.
_Avoid_: Passive checklist

**Syzygy Tablebase**:
Seven-piece theoretical endgame oracle (`WDL`/`DTZ`) probed during canonical endgames and post-game review to surface exact winning/drawing status and flag theoretical result drops.
_Avoid_: Heuristic-only endgame guess

**Game Highlight**:
An automatically extracted pivotal tactical turn, brilliant sacrifice, or decisive blunder moment from a reviewed game, renderable as a shareable summary card or PNG snapshot.
_Avoid_: Raw PGN snippet, engine log

**Streak Score**:
The forgiving daily consistency counter (`+1` on active days, `-1` per missed day down to `0`, with optional yesterday recovery), paired with milestone celebrations.
_Avoid_: Punishing reset counter

**Mistake Bucket**:
The spaced-repetition flashcard queue fed by player errors from game review and opening drills, categorized across confidence states (`New`, `Unsure`, `Mistake`, `Mastered`).
_Avoid_: Static quiz list

## Boss Battles

**Boss Battle**:
A single-player asymmetric match where the player controls one custom **Boss Piece** (alone or paired with the white king) against a full standard 16-piece black army until legal checkmate.
_Avoid_: Boss Mode, Arcade Match, Custom Bot Game

**Boss Piece**:
The custom-movement, ability-bearing white piece controlled by the player in a Boss Battle stage.
_Avoid_: Hero Piece, Super Piece, Fairy Piece

**Boss Board**:
The dedicated custom-rule board interface that renders non-standard pieces, multi-square entities, status overlays, and area-of-effect previews while inheriting ChessMind board themes.
_Avoid_: Modified chessground, Custom board overlay

**Boss Engine**:
The dedicated asymmetric rules validator and Alpha-Beta opponent AI for Boss Battles, running natively in Rust (`chessmind_rs`) with a Dart fallback on Web.
_Avoid_: Hacked Stockfish, Fairy engine, Proxy FEN bot

**Boss Difficulty Tier**:
One of three opponent intelligence levels in Boss Battles: **Blind Bot** (Easy — ignores custom abilities), **Tactical Bot** (Medium — avoids obvious ability hazards), and **Ability-Aware Bot** (Hard — plans around cooldowns, clones, shields, and king pressure).
_Avoid_: Stockfish ELO level, Skill slider

**Turn Economy**:
The Boss Battle rule that activating an active ability consumes the player's entire turn, whereas passive abilities trigger automatically without spending an extra turn.
_Avoid_: Free cast, Action points

**Status Effect**:
A standardized temporary or persistent modifier attached to a piece on the Boss Board, including **Frozen**, **Cow**, and **Shield / HP**.
_Avoid_: Buff, Debuff, Special flag

**Boss Battle Summary**:
The dedicated post-match overview card displaying turns survived, captures, abilities used, and earned stars, replacing standard Stockfish game review for asymmetric Boss Battles.
_Avoid_: Engine review, Centipawn report
