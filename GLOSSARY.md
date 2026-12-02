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
