---
status: accepted
---

# Offline-First Boss Battles Progression Integrated with UserStats and Cloud Sync

Boss Battles stage unlocks and 3-star mastery records (15 stars total across 5 stages) are stored offline-first inside `UserStats`, award standard ChessMind XP, count toward `Streak Score`, surface a star mastery badge on `Player Card`, and synchronize across devices for `ChessMind Account` holders via `server/app/sync_merge.py` using monotonic best-star merge semantics (max stars per stage, union of unlocked stages). `Guest Session` players keep full local progression with zero login friction and seamlessly merge upon sign-in.

## Considered Options

- Isolated local-only arcade progression without XP, Streak, or cloud sync (rejected: disconnects Boss Battles from ChessMind's core habit loop and risks losing player stars across devices).

## Consequences

- `app_storage_models.dart` (`UserStats`) and `server/app/sync_merge.py` must add a backward-compatible `bossProgress` map (defaulting to empty for older clients/snapshots).
- First-time star XP awards `+100 XP` (Easy), `+200 XP` (Medium), and `+350 XP` (Hard) — `3,250 XP` across all 15 stars — while replays grant `+15 XP` capped at 3 replays per day (and the first daily Boss Battle counts toward `Streak Score`), preventing trivial `Rank` farming.
