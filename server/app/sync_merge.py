"""Deterministic 8-rule state merge engine for /v1/sync."""

from __future__ import annotations

from copy import deepcopy
from datetime import date, datetime, timedelta, timezone
import math
from typing import Any

from .db import normalize_theme_token
from .models import ALLOWED_SETTINGS_KEYS, ApiError


BUCKET_RANK = {"mistake": 0, "unsure": 1, "mastered": 2}
CHESSMIND_RANK_KEYS = (
    "beginner",
    "novice",
    "apprentice",
    "adept",
    "graduate",
    "expert",
    "master",
    "grandmaster",
    "legend",
)
RARITY_TIERS = (
    "base",
    "bronze",
    "silver",
    "gold",
    "blooming",
    "prismatic",
)
LEGACY_SETTINGS_KEY_MAP = {
    "active_platform": "active_online_platform",
    "blindfold_puzzles": "blindfold_training",
}
TOMBSTONE_RETENTION_DAYS = 90


def default_sync_state() -> dict[str, Any]:
    return {
        "xp": 0,
        "streak_score": 0,
        "last_trained_date": None,
        "last_streak_recovery_date": None,
        "trained_dates": [],
        "daily_activity": {},
        "preferred_moves": {},
        "accent_theme": "lotusOrange",
        "app_icon": "classic",
        "daily_checklist": {
            "date": None,
            "opening_done": False,
            "puzzle_done": False,
            "play_done": False,
        },
        "learned_lines": {},
        "repertoire_ids": [],
        "custom_lines": [],
        "custom_repertoire_moves": {},
        "line_notes": {},
        "mistake_cards": {},
        "course_progress": {
            "completed_lessons": [],
            "completed_checkpoints": [],
            "completed_foundations": [],
            "completed_cups": [],
            "lesson_steps": {},
            "updated_at": None,
        },
        "endgame_progress": {},
        "boss_progress": {},
        "solved_puzzles": [],
        "profile_stats": {
            "puzzle_elo": 800,
            "puzzle_elo_updated_at": None,
            "puzzle_streak": 0,
            "best_streak": 0,
            "puzzle_rush_best": 0,
            "best_vision_score": 0,
            "games_reviewed_count": 0,
            "flash_reviews_completed": 0,
            "opening_xp": 0,
            "theme_stats": {},
            "online_profile": None,
            "saved_games": [],
        },
        "settings": {
            "updated_at": None,
            "locale": "en",
            "theme_preference": "dark",
            "board_theme": "royal_obsidian",
            "piece_style": "classic_staunton",
            "text_size": "large",
            "sound_enabled": True,
            "haptics_enabled": True,
            "show_coordinates": True,
            "show_eval_bar": True,
            "puzzle_retry_after_mistake": True,
            "voice_coach_enabled": False,
            "voice_auto_read": True,
            "reduce_motion": False,
            "blindfold_training": False,
            "adaptive_puzzles": True,
            "cloud_eval_enabled": True,
            "daily_reminder_enabled": False,
            "daily_reminder_hour": 19,
            "has_completed_onboarding": False,
            "preferred_focus": "openings",
            "active_online_platform": "",
            "lichess_username": "",
            "chesscom_username": "",
            "ai_provider": "none",
            "ai_model": "",
            "ai_custom_endpoint": "",
            "play_mode": "coaching",
            "display_name": "",
        },
        "rank_progress": {
            "current_rank": "beginner",
            "rank_index": 0,
            "passed_rank_tests": 0,
            "completed_cups": [],
            "updated_at": None,
        },
        "player_card_rarity": {
            "tier_key": "base",
            "tier_index": 0,
            "updated_at": None,
        },
        "training_plan": {
            "preferred_focus": "openings",
            "effective_elo": 800,
            "skill_tier": "beginner",
            "focus_domain": "opening",
            "daily_puzzle_goal": 10,
            "target_daily_minutes": 15,
            "target_daily_lessons": 2,
            "projected_elo_90d": 950,
            "updated_at": None,
        },
        "placement_result": {
            "completed": False,
            "score": None,
            "max_score": 5,
            "estimated_elo": 800,
            "starting_section": None,
            "completed_at": None,
        },
    }


def parse_iso_utc(raw: str | None) -> datetime:
    if not raw or not isinstance(raw, str):
        raise ApiError(422, "VALIDATION_ERROR", "Missing or invalid ISO-8601 timestamp.")
    txt = raw.strip()
    if txt.endswith("Z"):
        txt = txt[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(txt)
    except ValueError as exc:
        raise ApiError(422, "VALIDATION_ERROR", f"Invalid timestamp '{raw}': {exc}") from exc
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def try_parse_iso_utc(raw: Any) -> datetime | None:
    if not isinstance(raw, str) or not raw.strip():
        return None
    try:
        return parse_iso_utc(raw)
    except ApiError:
        return None


def fmt_iso(dt: datetime | None) -> str | None:
    if dt is None:
        return None
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _parse_ymd(raw: Any) -> date | None:
    if not isinstance(raw, str):
        return None
    txt = raw.strip()
    if len(txt) != 10:
        return None
    try:
        return date.fromisoformat(txt)
    except ValueError:
        return None


def _recompute_forgiving(dates: list[str]) -> int:
    score = 0
    prev_d: date | None = None
    for d_str in dates:
        d_obj = _parse_ymd(d_str)
        if d_obj is None:
            continue
        if prev_d is not None:
            missed = max(0, (d_obj - prev_d).days - 1)
            score = max(0, score - missed)
        score += 1
        prev_d = d_obj
    return score


def _project_side_streak(side: dict[str, Any], unclamped_union: list[str]) -> int:
    side_dates = sorted({str(x) for x in (side.get("trained_dates") or []) if _parse_ymd(x) is not None})
    side_ltd = side.get("last_trained_date") if _parse_ymd(side.get("last_trained_date")) is not None else None
    eff_candidates = [d for d in (side_ltd, side_dates[-1] if side_dates else None) if d]
    eff_last = max(eff_candidates) if eff_candidates else None
    if eff_last is None:
        return _recompute_forgiving(unclamped_union)

    base_score = max(0, int(side.get("streak_score", 0) or 0))
    if side_dates:
        min_d = side_dates[0]
        s_win = [d for d in side_dates if d <= eff_last]
        u_win = [d for d in unclamped_union if min_d <= d <= eff_last]
        score = base_score + max(0, _recompute_forgiving(u_win) - _recompute_forgiving(s_win))
    else:
        score = base_score

    prev_d = _parse_ymd(eff_last)
    for d_str in unclamped_union:
        if d_str <= eff_last:
            continue
        d_obj = _parse_ymd(d_str)
        if prev_d is None or d_obj is None:
            continue
        missed = max(0, (d_obj - prev_d).days - 1)
        score = max(0, score - missed) + 1
        prev_d = d_obj
    return score


def clamp_ts(
    raw: Any,
    max_dt: datetime,
    fallback_dt: datetime,
    field: str,
    conflicts: list[dict[str, Any]],
) -> datetime:
    parsed = try_parse_iso_utc(raw)
    if parsed is None:
        return fallback_dt
    if parsed > max_dt:
        conflicts.append(
            {
                "field": field,
                "winner": "server",
                "reason": "clock_skew_clamped",
                "server_value": fmt_iso(max_dt),
                "client_value": fmt_iso(parsed),
            }
        )
        return max_dt
    return parsed


def clamp_optional_ts(
    raw: Any,
    max_dt: datetime,
    field: str,
    conflicts: list[dict[str, Any]],
) -> datetime | None:
    parsed = try_parse_iso_utc(raw)
    if parsed is None:
        return None
    if parsed > max_dt:
        conflicts.append(
            {
                "field": field,
                "winner": "server",
                "reason": "clock_skew_clamped",
                "server_value": fmt_iso(max_dt),
                "client_value": fmt_iso(parsed),
            }
        )
        return max_dt
    return parsed


def _deep_fill(
    base: dict[str, Any],
    patch: dict[str, Any] | None,
    *,
    strict: bool = False,
    path: str = "state",
) -> dict[str, Any]:
    out = deepcopy(base)
    if patch is None:
        return out
    if not isinstance(patch, dict):
        if strict:
            raise ApiError(422, "INVALID_SYNC_STATE", f"{path} must be an object.")
        return out
    for k, v in patch.items():
        if v is None:
            continue
        if k in out and isinstance(out[k], dict):
            if not isinstance(v, dict):
                if strict:
                    raise ApiError(422, "INVALID_SYNC_STATE", f"{path}.{k} must be an object.")
                continue
            out[k] = _deep_fill(out[k], v, strict=strict, path=f"{path}.{k}")
        elif k in out and isinstance(out[k], list):
            if not isinstance(v, list):
                if strict:
                    raise ApiError(422, "INVALID_SYNC_STATE", f"{path}.{k} must be an array.")
                continue
            out[k] = deepcopy(v)
        else:
            out[k] = deepcopy(v)
    return out


def _safe_int(
    val: Any,
    default: int = 0,
    *,
    min_val: int = 0,
    max_val: int = 2_000_000_000,
    field: str = "state",
    strict: bool = True,
) -> int:
    if val is None:
        return max(min_val, min(max_val, default))
    if isinstance(val, bool) or not isinstance(val, (int, float)):
        if strict:
            raise ApiError(422, "INVALID_SYNC_STATE", f"{field} must be an integer.")
        return max(min_val, min(max_val, default))
    fval = float(val)
    if not math.isfinite(fval):
        if strict:
            raise ApiError(422, "INVALID_SYNC_STATE", f"{field} must be finite.")
        return max(min_val, min(max_val, default))
    return max(min_val, min(max_val, int(fval)))


def _safe_float(
    val: Any,
    default: float = 0.0,
    *,
    min_val: float = 0.0,
    max_val: float = 1e6,
    field: str = "state",
    strict: bool = True,
) -> float:
    if val is None:
        return max(min_val, min(max_val, default))
    if isinstance(val, bool) or not isinstance(val, (int, float)):
        if strict:
            raise ApiError(422, "INVALID_SYNC_STATE", f"{field} must be a number.")
        return max(min_val, min(max_val, default))
    fval = float(val)
    if not math.isfinite(fval):
        if strict:
            raise ApiError(422, "INVALID_SYNC_STATE", f"{field} must be finite.")
        return max(min_val, min(max_val, default))
    return max(min_val, min(max_val, fval))


def _clamp_learned_line_fields(entry: dict[str, Any], fallback_id: str) -> dict[str, Any]:
    out = deepcopy(entry)
    total_reviews = _safe_int(out.get("total_reviews", 0), 0, field=f"learned_lines.{fallback_id}.total_reviews")
    correct_reviews = min(
        total_reviews,
        _safe_int(out.get("correct_reviews", 0), 0, field=f"learned_lines.{fallback_id}.correct_reviews"),
    )
    out["line_id"] = str(out.get("line_id") or fallback_id)
    out["mastery_points"] = _safe_int(out.get("mastery_points", 0), 0, max_val=10, field=f"learned_lines.{fallback_id}.mastery_points")
    out["streak"] = _safe_int(out.get("streak", 0), 0, field=f"learned_lines.{fallback_id}.streak")
    out["next_due_utc"] = _safe_int(out.get("next_due_utc", 0), 0, field=f"learned_lines.{fallback_id}.next_due_utc")
    out["mistake_count"] = _safe_int(out.get("mistake_count", 0), 0, field=f"learned_lines.{fallback_id}.mistake_count")
    out["bucket"] = _safe_int(out.get("bucket", 0), 0, max_val=2, field=f"learned_lines.{fallback_id}.bucket")
    out["mastered"] = bool(out.get("mastered", False))
    out["repetitions"] = _safe_int(out.get("repetitions", 0), 0, field=f"learned_lines.{fallback_id}.repetitions")
    out["interval_days"] = _safe_int(out.get("interval_days", 0), 0, field=f"learned_lines.{fallback_id}.interval_days")
    out["ease_factor"] = _safe_float(out.get("ease_factor", 2.5), 2.5, min_val=1.3, max_val=10.0, field=f"learned_lines.{fallback_id}.ease_factor")
    out["total_reviews"] = total_reviews
    out["correct_reviews"] = correct_reviews
    out["deleted"] = bool(out.get("deleted", False))
    return out


def _sanitize_legacy_server_settings(raw: dict[str, Any] | None) -> dict[str, Any]:
    cleaned: dict[str, Any] = {}
    if not isinstance(raw, dict):
        return cleaned
    for k, v in raw.items():
        mapped = LEGACY_SETTINGS_KEY_MAP.get(k, k)
        if mapped in ALLOWED_SETTINGS_KEYS:
            if mapped not in cleaned or k == mapped:
                cleaned[mapped] = deepcopy(v)
    return cleaned


def _validate_client_settings(raw_state: dict[str, Any]) -> None:
    if "settings" not in raw_state or raw_state["settings"] is None:
        return
    raw_settings = raw_state["settings"]
    if not isinstance(raw_settings, dict):
        raise ApiError(422, "VALIDATION_ERROR", "state.settings must be an object.")
    extra_keys = sorted(set(raw_settings.keys()) - ALLOWED_SETTINGS_KEYS)
    if extra_keys:
        raise ApiError(
            422,
            "VALIDATION_ERROR",
            f"Unexpected properties in state.settings (additionalProperties: false): {', '.join(extra_keys)}",
            details={"unexpected_keys": extra_keys},
        )


def _canonical_mistake_key(card: dict[str, Any], map_key: str) -> str:
    fen4 = " ".join(str(card.get("fen", "")).strip().split()[:4])
    uci = str(card.get("best_move_uci", "")).strip().lower()
    if fen4 and uci:
        return f"{fen4}|{uci}"
    return map_key


def _is_lotus_populated(entry: dict[str, Any]) -> bool:
    return (
        int(entry.get("mastery_points", 0) or 0) > 0
        or int(entry.get("streak", 0) or 0) > 0
        or int(entry.get("bucket", 0) or 0) > 0
        or bool(entry.get("mastered", False))
        or entry.get("lotus_updated_at") is not None
    )


def _is_sm2_populated(entry: dict[str, Any]) -> bool:
    return (
        int(entry.get("repetitions", 0) or 0) > 0
        or int(entry.get("interval_days", 0) or 0) > 0
        or entry.get("sm2_updated_at") is not None
    )


def _is_pure_flutter_uninit_lotus(entry: dict[str, Any]) -> bool:
    return (
        entry.get("lotus_updated_at") is None
        and int(entry.get("mastery_points", 0) or 0) == 0
        and int(entry.get("streak", 0) or 0) == 0
        and int(entry.get("bucket", 0) or 0) == 0
        and not bool(entry.get("mastered", False))
    )


def _is_pure_maui_uninit_sm2(entry: dict[str, Any]) -> bool:
    return (
        entry.get("sm2_updated_at") is None
        and int(entry.get("repetitions", 0) or 0) == 0
        and int(entry.get("interval_days", 0) or 0) == 0
        and int(entry.get("total_reviews", 0) or 0) == 0
    )


def _coerce_line_note_entry(
    raw: Any,
    *,
    is_client: bool,
    max_dt: datetime,
    fallback_dt: datetime,
    field: str,
    conflicts: list[dict[str, Any]],
) -> tuple[dict[str, Any], datetime]:
    if isinstance(raw, dict):
        text = str(raw.get("text", "") or "")
        deleted = bool(raw.get("deleted", False))
        dt = (
            clamp_ts(raw.get("updated_at"), max_dt, fallback_dt, f"{field}.updated_at", conflicts)
            if is_client
            else (try_parse_iso_utc(raw.get("updated_at")) or fallback_dt)
        )
        return {"text": text, "updated_at": fmt_iso(dt), "deleted": deleted}, dt
    text = str(raw or "")
    return {"text": text, "updated_at": fmt_iso(fallback_dt), "deleted": False}, fallback_dt


def _merge_learned_line_pair(
    lid: str,
    sv: dict[str, Any],
    cv: dict[str, Any],
    *,
    server_dt: datetime,
    clamped_client_dt: datetime,
    max_dt: datetime,
    conflicts: list[dict[str, Any]],
) -> tuple[dict[str, Any], datetime]:
    s_dt = try_parse_iso_utc(sv.get("updated_at")) or server_dt
    c_dt = clamp_ts(cv.get("updated_at"), max_dt, clamped_client_dt, f"learned_lines.{lid}.updated_at", conflicts)
    s_del = bool(sv.get("deleted", False))
    c_del = bool(cv.get("deleted", False))

    # Tombstone check first (tie-break: server_wins)
    if s_del or c_del:
        if c_del and not s_del and c_dt > s_dt:
            out = deepcopy(cv)
            out["updated_at"] = fmt_iso(c_dt)
            out["deleted"] = True
            conflicts.append(
                {
                    "field": f"learned_lines.{lid}",
                    "winner": "client",
                    "reason": "tombstone_applied",
                    "server_value": False,
                    "client_value": True,
                }
            )
            return out, c_dt
        if s_del and not c_del and s_dt >= c_dt:
            out = deepcopy(sv)
            out["updated_at"] = fmt_iso(s_dt)
            out["deleted"] = True
            conflicts.append(
                {
                    "field": f"learned_lines.{lid}",
                    "winner": "server",
                    "reason": "tombstone_applied",
                    "server_value": True,
                    "client_value": False,
                }
            )
            return out, s_dt
        if s_del and c_del:
            winner_obj, winner_dt = (deepcopy(cv), c_dt) if c_dt > s_dt else (deepcopy(sv), s_dt)
            winner_obj["updated_at"] = fmt_iso(winner_dt)
            winner_obj["deleted"] = True
            return winner_obj, winner_dt
        # Active entry is strictly newer than tombstone -> resurrect
        if c_dt > s_dt:
            out = deepcopy(cv)
            out["updated_at"] = fmt_iso(c_dt)
            out["deleted"] = False
            return out, c_dt
        out = deepcopy(sv)
        out["updated_at"] = fmt_iso(s_dt)
        out["deleted"] = False
        return out, s_dt

    # Both active: preserve independent Lotus 0-10 & Flutter SM-2 subsystems + monotonic counters
    total_reviews = max(int(sv.get("total_reviews", 0) or 0), int(cv.get("total_reviews", 0) or 0))
    correct_reviews = min(
        total_reviews,
        max(int(sv.get("correct_reviews", 0) or 0), int(cv.get("correct_reviews", 0) or 0)),
    )
    mistake_count = max(int(sv.get("mistake_count", 0) or 0), int(cv.get("mistake_count", 0) or 0))

    s_lotus_ts = try_parse_iso_utc(sv.get("lotus_updated_at"))
    c_lotus_ts = clamp_optional_ts(
        cv.get("lotus_updated_at"), max_dt, f"learned_lines.{lid}.lotus_updated_at", conflicts
    )
    s_lotus_eff = s_lotus_ts or s_dt
    c_lotus_eff = c_lotus_ts or c_dt

    s_lotus_pop = _is_lotus_populated(sv)
    c_lotus_pop = _is_lotus_populated(cv)
    if s_lotus_pop and _is_pure_flutter_uninit_lotus(cv):
        lotus_winner = "server"
    elif c_lotus_pop and _is_pure_flutter_uninit_lotus(sv):
        lotus_winner = "client"
    elif c_lotus_eff > s_lotus_eff:
        lotus_winner = "client"
    elif s_lotus_eff > c_lotus_eff:
        lotus_winner = "server"
    else:
        s_lscore = (
            int(bool(sv.get("mastered", False))),
            int(sv.get("mastery_points", 0) or 0),
            int(sv.get("streak", 0) or 0),
        )
        c_lscore = (
            int(bool(cv.get("mastered", False))),
            int(cv.get("mastery_points", 0) or 0),
            int(cv.get("streak", 0) or 0),
        )
        lotus_winner = "client" if c_lscore > s_lscore else "server"

    s_sm2_ts = try_parse_iso_utc(sv.get("sm2_updated_at"))
    c_sm2_ts = clamp_optional_ts(
        cv.get("sm2_updated_at"), max_dt, f"learned_lines.{lid}.sm2_updated_at", conflicts
    )
    s_sm2_eff = s_sm2_ts or s_dt
    c_sm2_eff = c_sm2_ts or c_dt

    s_sm2_pop = _is_sm2_populated(sv)
    c_sm2_pop = _is_sm2_populated(cv)
    if s_sm2_pop and _is_pure_maui_uninit_sm2(cv):
        sm2_winner = "server"
    elif c_sm2_pop and _is_pure_maui_uninit_sm2(sv):
        sm2_winner = "client"
    elif c_sm2_eff > s_sm2_eff:
        sm2_winner = "client"
    elif s_sm2_eff > c_sm2_eff:
        sm2_winner = "server"
    else:
        s_rep = int(sv.get("repetitions", 0) or 0)
        c_rep = int(cv.get("repetitions", 0) or 0)
        sm2_winner = "client" if c_rep > s_rep else "server"

    lotus_src = cv if lotus_winner == "client" else sv
    sm2_src = cv if sm2_winner == "client" else sv
    lotus_win_dt = c_lotus_ts if lotus_winner == "client" else s_lotus_ts
    sm2_win_dt = c_sm2_ts if sm2_winner == "client" else s_sm2_ts
    lotus_win_eff = c_lotus_eff if lotus_winner == "client" else s_lotus_eff
    sm2_win_eff = c_sm2_eff if sm2_winner == "client" else s_sm2_eff

    if lotus_win_eff > sm2_win_eff:
        next_due = int(lotus_src.get("next_due_utc", 0) or 0)
    elif sm2_win_eff > lotus_win_eff:
        next_due = int(sm2_src.get("next_due_utc", 0) or 0)
    elif lotus_winner == sm2_winner:
        next_due = max(int(sv.get("next_due_utc", 0) or 0), int(cv.get("next_due_utc", 0) or 0))
    else:
        # Equal effective timestamps across different sides -> prefer server's active subsystem
        next_due = int(sv.get("next_due_utc", 0) or 0)

    merged_dt = max(s_dt, c_dt)
    merged_entry = {
        "line_id": str(sv.get("line_id") or cv.get("line_id") or lid),
        "mastery_points": max(0, min(10, int(lotus_src.get("mastery_points", 0) or 0))),
        "streak": max(0, int(lotus_src.get("streak", 0) or 0)),
        "next_due_utc": max(0, next_due),
        "mistake_count": max(0, mistake_count),
        "bucket": max(0, min(2, int(lotus_src.get("bucket", 0) or 0))),
        "mastered": bool(lotus_src.get("mastered", False)),
        "repetitions": max(0, int(sm2_src.get("repetitions", 0) or 0)),
        "interval_days": max(0, int(sm2_src.get("interval_days", 0) or 0)),
        "ease_factor": max(1.3, float(sm2_src.get("ease_factor", 2.5) or 2.5)),
        "total_reviews": max(0, total_reviews),
        "correct_reviews": max(0, correct_reviews),
        "note": None,
        "lotus_updated_at": fmt_iso(lotus_win_dt),
        "sm2_updated_at": fmt_iso(sm2_win_dt),
        "updated_at": fmt_iso(merged_dt),
        "deleted": False,
    }
    return merged_entry, merged_dt


def merge_sync_state(
    server_ts_str: str | None,
    server_state_raw: dict[str, Any] | None,
    client_updated_at_str: str,
    client_state_raw: dict[str, Any],
) -> tuple[str, dict[str, Any], list[dict[str, Any]]]:
    _validate_client_settings(client_state_raw)

    now_dt = datetime.now(timezone.utc)
    max_dt = now_dt + timedelta(minutes=5)
    tombstone_cutoff = now_dt - timedelta(days=TOMBSTONE_RETENTION_DAYS)
    conflicts: list[dict[str, Any]] = []

    req_client_dt = parse_iso_utc(client_updated_at_str)
    clamped_client_dt = clamp_ts(client_updated_at_str, max_dt, req_client_dt, "client_updated_at", conflicts)
    server_dt = try_parse_iso_utc(server_ts_str) or datetime(1970, 1, 1, tzinfo=timezone.utc)

    if server_state_raw is None:
        s = default_sync_state()
    else:
        sanitized_server_raw = deepcopy(server_state_raw)
        if "settings" in sanitized_server_raw:
            sanitized_server_raw["settings"] = _sanitize_legacy_server_settings(sanitized_server_raw.get("settings"))
        s = _deep_fill(default_sync_state(), sanitized_server_raw)

    # Empty state object from client must preserve existing server state cleanly
    if not client_state_raw:
        new_ts = fmt_iso(max(now_dt, server_dt)) or now_dt.strftime("%Y-%m-%dT%H:%M:%SZ")
        return new_ts, s, conflicts

    c = _deep_fill(default_sync_state(), client_state_raw, strict=True, path="state")

    def max_int(field: str, sv: Any, cv: Any) -> int:
        si = _safe_int(sv, 0, field=field, strict=False)
        ci = _safe_int(cv, 0, field=field, strict=True)
        if ci < si:
            conflicts.append(
                {
                    "field": field,
                    "winner": "server",
                    "reason": "monotonic_max",
                    "server_value": si,
                    "client_value": ci,
                }
            )
        return max(si, ci)

    def union_sorted(sv: Any, cv: Any, max_items: int = 250_000) -> list[str]:
        # IDs are short (puzzle/line ids, ISO dates). Bound item length and the
        # total size so a client cannot grow the stored blob without limit.
        ss = {str(x) for x in (sv or []) if isinstance(x, str) and x and len(x) <= 160}
        cs = {str(x) for x in (cv or []) if isinstance(x, str) and x and len(x) <= 160}
        if len(ss) >= max_items:
            return sorted(ss)[:max_items]
        extra = sorted(cs - ss)[: max_items - len(ss)]
        return sorted(ss | set(extra))

    merged = default_sync_state()

    # Rule 2: Monotonic max counters
    merged["xp"] = max_int("xp", s.get("xp"), c.get("xp"))

    # Rule 3: Sorted set unions (compute unclamped trained_dates union BEFORE 90-day cap)
    merged["solved_puzzles"] = union_sorted(s.get("solved_puzzles"), c.get("solved_puzzles"))
    merged["repertoire_ids"] = union_sorted(s.get("repertoire_ids"), c.get("repertoire_ids"), max_items=10_000)
    unclamped_td_union = union_sorted(s.get("trained_dates"), c.get("trained_dates"))
    if len(unclamped_td_union) > 90:
        merged["trained_dates"] = unclamped_td_union[-90:]
        conflicts.append(
            {
                "field": "trained_dates",
                "winner": "merged",
                "reason": "cap_evicted",
                "server_value": len(unclamped_td_union),
                "client_value": 90,
            }
        )
    else:
        merged["trained_dates"] = unclamped_td_union

    sc_cp, cc_cp = s["course_progress"], c["course_progress"]
    s_steps = dict(sc_cp.get("lesson_steps") or {})
    c_steps = dict(cc_cp.get("lesson_steps") or {})
    m_steps: dict[str, int] = {}
    for k in set(s_steps) | set(c_steps):
        s_step_v = _safe_int(s_steps.get(k, 0), 0, field=f"course_progress.lesson_steps.{k}", strict=False)
        c_step_v = _safe_int(c_steps.get(k, 0), 0, field=f"course_progress.lesson_steps.{k}", strict=True)
        m_steps[str(k)] = max(s_step_v, c_step_v)
    cp_dt_s = try_parse_iso_utc(sc_cp.get("updated_at")) or server_dt
    cp_dt_c = clamp_ts(cc_cp.get("updated_at"), max_dt, clamped_client_dt, "course_progress.updated_at", conflicts)
    merged["course_progress"] = {
        "completed_lessons": union_sorted(sc_cp.get("completed_lessons"), cc_cp.get("completed_lessons")),
        "completed_checkpoints": union_sorted(sc_cp.get("completed_checkpoints"), cc_cp.get("completed_checkpoints")),
        "completed_foundations": union_sorted(sc_cp.get("completed_foundations"), cc_cp.get("completed_foundations")),
        "completed_cups": union_sorted(sc_cp.get("completed_cups"), cc_cp.get("completed_cups")),
        "lesson_steps": m_steps,
        "updated_at": fmt_iso(max(cp_dt_s, cp_dt_c)),
    }

    s_eg, c_eg = s.get("endgame_progress") or {}, c.get("endgame_progress") or {}
    m_eg: dict[str, Any] = {}
    for k in set(s_eg) | set(c_eg):
        se = s_eg.get(k)
        ce = c_eg.get(k)
        if ce is not None and not isinstance(ce, dict):
            raise ApiError(422, "INVALID_SYNC_STATE", f"endgame_progress.{k} must be an object.")
        se_dict = se if isinstance(se, dict) else None
        ce_dict = ce if isinstance(ce, dict) else None
        s_att = _safe_int(
            se_dict.get("attempts", 1) if se_dict is not None else 0,
            1 if se_dict is not None else 0,
            field=f"endgame_progress.{k}.attempts",
            strict=False,
        )
        c_att = _safe_int(
            ce_dict.get("attempts", 1) if ce_dict is not None else 0,
            1 if ce_dict is not None else 0,
            field=f"endgame_progress.{k}.attempts",
            strict=True,
        )
        s_dt = (try_parse_iso_utc(se_dict.get("updated_at")) or server_dt) if se_dict is not None else server_dt
        c_dt = (
            clamp_ts(ce_dict.get("updated_at"), max_dt, clamped_client_dt, f"endgame_progress.{k}.updated_at", conflicts)
            if ce_dict is not None
            else s_dt
        )
        m_eg[str(k)] = {
            "mastered": bool((se_dict or {}).get("mastered")) or bool((ce_dict or {}).get("mastered")),
            "attempts": max(0, max(s_att, c_att)),
            "updated_at": fmt_iso(max(s_dt, c_dt)),
        }
    merged["endgame_progress"] = m_eg

    s_boss, c_boss = s.get("boss_progress") or {}, c.get("boss_progress") or {}
    m_boss: dict[str, Any] = {}
    valid_boss_stages = {"hex_king", "alien_pawn", "arcane_boss", "alien_ufo", "the_wall"}
    for k in sorted(set(s_boss) | set(c_boss)):
        if k not in valid_boss_stages:
            continue
        sb = s_boss.get(k)
        cb = c_boss.get(k)
        sb_dict = sb if isinstance(sb, dict) else {}
        cb_dict = cb if isinstance(cb, dict) else {}
        if cb is not None and not isinstance(cb, dict):
            raise ApiError(422, "INVALID_SYNC_STATE", f"boss_progress.{k} must be an object.")
        s_best = _safe_int(sb_dict.get("best_turns", 0), 0, field=f"boss_progress.{k}.best_turns", strict=False)
        c_best = _safe_int(cb_dict.get("best_turns", 0), 0, field=f"boss_progress.{k}.best_turns", strict=True)
        pos_turns = [t for t in (s_best, c_best) if t > 0]
        m_boss[str(k)] = {
            "unlocked": bool(sb_dict.get("unlocked")) or bool(cb_dict.get("unlocked")) or (k == "hex_king"),
            "easy_won": bool(sb_dict.get("easy_won")) or bool(cb_dict.get("easy_won")),
            "medium_won": bool(sb_dict.get("medium_won")) or bool(cb_dict.get("medium_won")),
            "hard_won": bool(sb_dict.get("hard_won")) or bool(cb_dict.get("hard_won")),
            "best_turns": min(pos_turns) if pos_turns else 0,
        }
    stage_order = ["hex_king", "alien_pawn", "arcane_boss", "alien_ufo", "the_wall"]
    for idx in range(len(stage_order) - 1):
        cur_val = m_boss.get(stage_order[idx])
        if cur_val and (cur_val["easy_won"] or cur_val["medium_won"] or cur_val["hard_won"]):
            nxt = stage_order[idx + 1]
            if nxt in m_boss:
                m_boss[nxt]["unlocked"] = True
            else:
                m_boss[nxt] = {
                    "unlocked": True,
                    "easy_won": False,
                    "medium_won": False,
                    "hard_won": False,
                    "best_turns": 0,
                }
    merged["boss_progress"] = m_boss

    # Rule 4: Per-date max
    s_act, c_act = s.get("daily_activity") or {}, c.get("daily_activity") or {}
    m_act: dict[str, int] = {}
    for d in sorted(set(s_act) | set(c_act)):
        sv_act = _safe_int(s_act.get(d, 0), 0, field=f"daily_activity.{d}", strict=False)
        cv_act = _safe_int(c_act.get(d, 0), 0, field=f"daily_activity.{d}", strict=True)
        if d in s_act and d in c_act and sv_act != cv_act:
            conflicts.append(
                {
                    "field": f"daily_activity.{d}",
                    "winner": "server" if sv_act > cv_act else "client",
                    "reason": "per_date_max",
                    "server_value": sv_act,
                    "client_value": cv_act,
                }
            )
        m_act[str(d)] = max(sv_act, cv_act)
    merged["daily_activity"] = m_act

    # Rule 5: Streak (recompute_forgiving + bounded project_side over unclamped_union) & daily checklist
    s_ltd = s.get("last_trained_date") if _parse_ymd(s.get("last_trained_date")) is not None else None
    c_ltd = c.get("last_trained_date") if _parse_ymd(c.get("last_trained_date")) is not None else None
    ltd_candidates = [d for d in (s_ltd, c_ltd, unclamped_td_union[-1] if unclamped_td_union else None) if isinstance(d, str) and d]
    merged_ltd = max(ltd_candidates) if ltd_candidates else None
    merged["last_trained_date"] = merged_ltd
    if merged_ltd != s_ltd or merged_ltd != c_ltd:
        if s_ltd != c_ltd and merged_ltd == s_ltd:
            ltd_winner, ltd_reason = "server", "streak_newer_date"
        elif s_ltd != c_ltd and merged_ltd == c_ltd:
            ltd_winner, ltd_reason = "client", "streak_newer_date"
        else:
            ltd_winner, ltd_reason = "merged", "rule_precedence"
        conflicts.append(
            {
                "field": "last_trained_date",
                "winner": ltd_winner,
                "reason": ltd_reason,
                "server_value": s_ltd,
                "client_value": c_ltd,
            }
        )

    s_streak = _safe_int(s.get("streak_score", 0), 0, field="streak_score", strict=False)
    c_streak = _safe_int(c.get("streak_score", 0), 0, field="streak_score", strict=True)
    merged_streak = max(
        _recompute_forgiving(unclamped_td_union),
        _project_side_streak(s, unclamped_td_union),
        _project_side_streak(c, unclamped_td_union),
    )
    merged["streak_score"] = merged_streak
    if not (merged_streak == s_streak == c_streak):
        if merged_streak != s_streak and merged_streak != c_streak:
            st_winner, st_reason = "merged", "rule_precedence"
        elif merged_streak == s_streak and merged_streak != c_streak:
            st_winner = "server"
            if s_ltd == c_ltd:
                st_reason = "monotonic_max"
            elif s_ltd == merged_ltd:
                st_reason = "streak_newer_date"
            else:
                st_reason = "rule_precedence"
        elif merged_streak == c_streak and merged_streak != s_streak:
            st_winner = "client"
            if s_ltd == c_ltd:
                st_reason = "monotonic_max"
            elif c_ltd == merged_ltd:
                st_reason = "streak_newer_date"
            else:
                st_reason = "rule_precedence"
        else:
            st_winner, st_reason = "merged", "rule_precedence"
        conflicts.append(
            {
                "field": "streak_score",
                "winner": st_winner,
                "reason": st_reason,
                "server_value": s_streak,
                "client_value": c_streak,
            }
        )

    s_chk, c_chk = s["daily_checklist"], c["daily_checklist"]
    sd_c, cd_c = s_chk.get("date"), c_chk.get("date")
    if sd_c and cd_c:
        if str(cd_c) > str(sd_c):
            merged["daily_checklist"] = deepcopy(c_chk)
            conflicts.append(
                {
                    "field": "daily_checklist",
                    "winner": "client",
                    "reason": "lww_newer_timestamp",
                    "server_value": sd_c,
                    "client_value": cd_c,
                }
            )
        elif str(sd_c) > str(cd_c):
            merged["daily_checklist"] = deepcopy(s_chk)
            conflicts.append(
                {
                    "field": "daily_checklist",
                    "winner": "server",
                    "reason": "lww_newer_timestamp",
                    "server_value": sd_c,
                    "client_value": cd_c,
                }
            )
        else:
            m_chk = {
                "date": sd_c,
                "opening_done": bool(s_chk.get("opening_done")) or bool(c_chk.get("opening_done")),
                "puzzle_done": bool(s_chk.get("puzzle_done")) or bool(c_chk.get("puzzle_done")),
                "play_done": bool(s_chk.get("play_done")) or bool(c_chk.get("play_done")),
            }
            merged["daily_checklist"] = m_chk
            if m_chk != {
                "date": sd_c,
                "opening_done": bool(s_chk.get("opening_done")),
                "puzzle_done": bool(s_chk.get("puzzle_done")),
                "play_done": bool(s_chk.get("play_done")),
            } or m_chk != {
                "date": cd_c,
                "opening_done": bool(c_chk.get("opening_done")),
                "puzzle_done": bool(c_chk.get("puzzle_done")),
                "play_done": bool(c_chk.get("play_done")),
            }:
                conflicts.append(
                    {
                        "field": "daily_checklist",
                        "winner": "merged",
                        "reason": "rule_precedence",
                        "server_value": s_chk,
                        "client_value": c_chk,
                    }
                )
    else:
        merged["daily_checklist"] = deepcopy(c_chk if cd_c else s_chk)

    # Rule 6: learned_lines (independent Lotus + SM-2 + monotonic counters + tombstones)
    s_lines, c_lines = s.get("learned_lines") or {}, c.get("learned_lines") or {}
    m_lines: dict[str, Any] = {}
    for lid in sorted(set(s_lines) | set(c_lines)):
        in_s = lid in s_lines and isinstance(s_lines[lid], dict)
        in_c = lid in c_lines and isinstance(c_lines[lid], dict)
        if in_s and not in_c:
            sv = deepcopy(s_lines[lid])
            s_dt = try_parse_iso_utc(sv.get("updated_at")) or server_dt
            if bool(sv.get("deleted", False)) and s_dt < tombstone_cutoff:
                continue
            sv["updated_at"] = fmt_iso(s_dt)
            m_lines[lid] = sv
        elif in_c and not in_s:
            cv = _clamp_learned_line_fields(c_lines[lid], lid)
            c_dt = clamp_ts(cv.get("updated_at"), max_dt, clamped_client_dt, f"learned_lines.{lid}.updated_at", conflicts)
            cv["updated_at"] = fmt_iso(c_dt)
            if cv.get("lotus_updated_at") is not None:
                cv["lotus_updated_at"] = fmt_iso(
                    clamp_optional_ts(cv.get("lotus_updated_at"), max_dt, f"learned_lines.{lid}.lotus_updated_at", conflicts)
                )
            if cv.get("sm2_updated_at") is not None:
                cv["sm2_updated_at"] = fmt_iso(
                    clamp_optional_ts(cv.get("sm2_updated_at"), max_dt, f"learned_lines.{lid}.sm2_updated_at", conflicts)
                )
            if bool(cv.get("deleted", False)) and c_dt < tombstone_cutoff:
                continue
            m_lines[lid] = cv
        elif in_s and in_c:
            merged_entry, entry_dt = _merge_learned_line_pair(
                lid,
                s_lines[lid],
                c_lines[lid],
                server_dt=server_dt,
                clamped_client_dt=clamped_client_dt,
                max_dt=max_dt,
                conflicts=conflicts,
            )
            if bool(merged_entry.get("deleted", False)) and entry_dt < tombstone_cutoff:
                continue
            m_lines[lid] = merged_entry

    # Rule 6: line_notes (independent LineNoteEntry {text, updated_at, deleted} + clean mirroring to learned_lines[id].note)
    s_notes_raw = deepcopy(s.get("line_notes") or {})
    c_notes_raw = deepcopy(c.get("line_notes") or {})
    # Legacy seed only when neither server.line_notes nor client.line_notes already has an entry for lid
    for lid in set(s_lines) | set(c_lines):
        if lid in s_notes_raw or lid in c_notes_raw:
            continue
        s_legacy_note = (s_lines.get(lid) or {}).get("note") if isinstance(s_lines.get(lid), dict) else None
        c_legacy_note = (c_lines.get(lid) or {}).get("note") if isinstance(c_lines.get(lid), dict) else None
        if isinstance(s_legacy_note, str) and s_legacy_note:
            s_notes_raw[lid] = {
                "text": s_legacy_note,
                "updated_at": (s_lines[lid].get("updated_at") or fmt_iso(server_dt)),
                "deleted": False,
            }
        if isinstance(c_legacy_note, str) and c_legacy_note:
            c_notes_raw[lid] = {
                "text": c_legacy_note,
                "updated_at": (c_lines[lid].get("updated_at") or fmt_iso(clamped_client_dt)),
                "deleted": False,
            }

    m_notes: dict[str, dict[str, Any]] = {}
    for lid in sorted(set(s_notes_raw) | set(c_notes_raw)):
        in_s = lid in s_notes_raw
        in_c = lid in c_notes_raw
        if in_s and not in_c:
            sn, s_ndt = _coerce_line_note_entry(
                s_notes_raw[lid],
                is_client=False,
                max_dt=max_dt,
                fallback_dt=server_dt,
                field=f"line_notes.{lid}",
                conflicts=conflicts,
            )
            if sn["deleted"] and s_ndt < tombstone_cutoff:
                continue
            m_notes[lid] = sn
        elif in_c and not in_s:
            cn, c_ndt = _coerce_line_note_entry(
                c_notes_raw[lid],
                is_client=True,
                max_dt=max_dt,
                fallback_dt=clamped_client_dt,
                field=f"line_notes.{lid}",
                conflicts=conflicts,
            )
            if cn["deleted"] and c_ndt < tombstone_cutoff:
                continue
            m_notes[lid] = cn
        else:
            sn, s_ndt = _coerce_line_note_entry(
                s_notes_raw[lid],
                is_client=False,
                max_dt=max_dt,
                fallback_dt=server_dt,
                field=f"line_notes.{lid}",
                conflicts=conflicts,
            )
            cn, c_ndt = _coerce_line_note_entry(
                c_notes_raw[lid],
                is_client=True,
                max_dt=max_dt,
                fallback_dt=clamped_client_dt,
                field=f"line_notes.{lid}",
                conflicts=conflicts,
            )
            if c_ndt > s_ndt:
                chosen_note, chosen_dt = cn, c_ndt
                if cn["deleted"] and not sn["deleted"]:
                    conflicts.append(
                        {
                            "field": f"line_notes.{lid}",
                            "winner": "client",
                            "reason": "tombstone_applied",
                            "server_value": sn["text"],
                            "client_value": None,
                        }
                    )
            elif s_ndt > c_ndt:
                chosen_note, chosen_dt = sn, s_ndt
                if sn["deleted"] and not cn["deleted"]:
                    conflicts.append(
                        {
                            "field": f"line_notes.{lid}",
                            "winner": "server",
                            "reason": "tombstone_applied",
                            "server_value": None,
                            "client_value": cn["text"],
                        }
                    )
            else:
                s_active = (not sn["deleted"]) and bool(sn["text"])
                c_active = (not cn["deleted"]) and bool(cn["text"])
                if c_active and not s_active:
                    chosen_note, chosen_dt = cn, c_ndt
                else:
                    chosen_note, chosen_dt = sn, s_ndt
            if chosen_note["deleted"] and chosen_dt < tombstone_cutoff:
                continue
            m_notes[lid] = chosen_note

    # Clean mirroring: learned_lines[lid].note reflects active non-empty line_notes[lid].text, else None
    for lid, line_obj in m_lines.items():
        note_entry = m_notes.get(lid)
        if note_entry is not None and (not note_entry.get("deleted")) and note_entry.get("text"):
            line_obj["note"] = note_entry["text"]
        else:
            line_obj["note"] = None

    merged["learned_lines"] = m_lines
    merged["line_notes"] = m_notes

    # Rule 6: mistake_cards normalized to canonical "{4field_fen}|{best_move_uci.lower()}", tombstones 90d, cap 120
    s_cards, c_cards = s.get("mistake_cards") or {}, c.get("mistake_cards") or {}
    by_norm: dict[str, tuple[dict[str, Any], datetime, datetime]] = {}
    for origin, raw_map in (("server", s_cards), ("client", c_cards)):
        for k, card in raw_map.items():
            if not isinstance(card, dict):
                continue
            item = deepcopy(card)
            canon_key = _canonical_mistake_key(item, k)
            if origin == "client" and k != canon_key:
                conflicts.append(
                    {
                        "field": f"mistake_cards.{canon_key}",
                        "winner": "merged",
                        "reason": "rule_precedence",
                        "server_value": canon_key,
                        "client_value": k,
                    }
                )
            dt = (
                try_parse_iso_utc(item.get("updated_at")) or server_dt
                if origin == "server"
                else clamp_ts(item.get("updated_at"), max_dt, clamped_client_dt, f"mistake_cards.{canon_key}.updated_at", conflicts)
            )
            added_dt = (
                try_parse_iso_utc(item.get("added_at")) or dt
                if origin == "server"
                else clamp_ts(item.get("added_at"), max_dt, dt, f"mistake_cards.{canon_key}.added_at", conflicts)
            )
            item["updated_at"] = fmt_iso(dt)
            if "added_at" in item or origin == "client":
                item["added_at"] = fmt_iso(added_dt)
            existing = by_norm.get(canon_key)
            if existing is None:
                by_norm[canon_key] = (item, dt, added_dt)
            else:
                eitem, edt, eadded = existing
                if dt > edt:
                    if bool(item.get("deleted")) and not bool(eitem.get("deleted")):
                        conflicts.append(
                            {
                                "field": f"mistake_cards.{canon_key}",
                                "winner": origin,
                                "reason": "tombstone_applied",
                                "server_value": False,
                                "client_value": True,
                            }
                        )
                    by_norm[canon_key] = (item, dt, added_dt)
                elif dt == edt:
                    if bool(eitem.get("deleted")) and not bool(item.get("deleted")):
                        pass  # server tombstone wins on tie
                    elif bool(item.get("deleted")) and not bool(eitem.get("deleted")):
                        conflicts.append(
                            {
                                "field": f"mistake_cards.{canon_key}",
                                "winner": origin,
                                "reason": "tombstone_applied",
                                "server_value": False,
                                "client_value": True,
                            }
                        )
                        by_norm[canon_key] = (item, dt, added_dt)
                    else:
                        sb = BUCKET_RANK.get(str(eitem.get("bucket", "mistake")), 0)
                        cb = BUCKET_RANK.get(str(item.get("bucket", "mistake")), 0)
                        sr = _safe_int(eitem.get("repetitions", 0), 0, field=f"mistake_cards.{canon_key}.repetitions", strict=False)
                        cr = _safe_int(item.get("repetitions", 0), 0, field=f"mistake_cards.{canon_key}.repetitions", strict=origin == "client")
                        if (cb, cr) > (sb, sr):
                            by_norm[canon_key] = (item, dt, added_dt)

    active_cards: list[tuple[str, dict[str, Any], datetime, datetime]] = []
    tomb_cards: list[tuple[str, dict[str, Any], datetime, datetime]] = []
    for ck, (item, dt, added_dt) in by_norm.items():
        if bool(item.get("deleted", False)):
            if dt >= tombstone_cutoff:
                tomb_cards.append((ck, item, dt, added_dt))
        else:
            active_cards.append((ck, item, dt, added_dt))

    active_cards.sort(
        key=lambda x: (
            0 if str(x[1].get("bucket", "mistake")) != "mastered" else 1,
            -x[2].timestamp(),
            -x[3].timestamp(),
            x[0],
        )
    )
    if len(active_cards) > 120:
        evicted_count = len(active_cards) - 120
        active_cards = active_cards[:120]
        conflicts.append(
            {
                "field": "mistake_cards",
                "winner": "merged",
                "reason": "cap_evicted",
                "server_value": 120,
                "client_value": 120 + evicted_count,
            }
        )
    m_cards: dict[str, Any] = {}
    for ck, item, _, _ in active_cards + tomb_cards:
        m_cards[ck] = item
    merged["mistake_cards"] = m_cards

    # Rule 6: custom_repertoire_moves (LWW by saved_at, tie server_wins, tombstones 90d)
    s_crm, c_crm = s.get("custom_repertoire_moves") or {}, c.get("custom_repertoire_moves") or {}
    m_crm: dict[str, Any] = {}
    for fk in sorted(set(s_crm) | set(c_crm)):
        if fk in s_crm and not isinstance(s_crm[fk], dict):
            continue
        if fk in c_crm and not isinstance(c_crm[fk], dict):
            raise ApiError(422, "INVALID_SYNC_STATE", f"custom_repertoire_moves.{fk} must be an object.")
        if fk in s_crm and fk not in c_crm:
            sv = deepcopy(s_crm[fk])
            s_dt = try_parse_iso_utc(sv.get("saved_at")) or server_dt
            if bool(sv.get("deleted", False)) and s_dt < tombstone_cutoff:
                continue
            m_crm[fk] = sv
        elif fk in c_crm and fk not in s_crm:
            cv = deepcopy(c_crm[fk])
            c_dt = clamp_ts(cv.get("saved_at"), max_dt, clamped_client_dt, f"custom_repertoire_moves.{fk}.saved_at", conflicts)
            cv["saved_at"] = fmt_iso(c_dt)
            if bool(cv.get("deleted", False)) and c_dt < tombstone_cutoff:
                continue
            m_crm[fk] = cv
        else:
            sv, cv = deepcopy(s_crm[fk]), deepcopy(c_crm[fk])
            s_dt = try_parse_iso_utc(sv.get("saved_at")) or server_dt
            c_dt = clamp_ts(cv.get("saved_at"), max_dt, clamped_client_dt, f"custom_repertoire_moves.{fk}.saved_at", conflicts)
            cv["saved_at"] = fmt_iso(c_dt)
            if c_dt > s_dt:
                chosen_crm, chosen_dt = cv, c_dt
                if bool(cv.get("deleted")) and not bool(sv.get("deleted")):
                    conflicts.append(
                        {
                            "field": f"custom_repertoire_moves.{fk}",
                            "winner": "client",
                            "reason": "tombstone_applied",
                            "server_value": False,
                            "client_value": True,
                        }
                    )
            else:
                chosen_crm, chosen_dt = sv, s_dt
                if bool(sv.get("deleted")) and not bool(cv.get("deleted")):
                    conflicts.append(
                        {
                            "field": f"custom_repertoire_moves.{fk}",
                            "winner": "server",
                            "reason": "tombstone_applied",
                            "server_value": True,
                            "client_value": False,
                        }
                    )
            if bool(chosen_crm.get("deleted", False)) and chosen_dt < tombstone_cutoff:
                continue
            m_crm[fk] = chosen_crm
    merged["custom_repertoire_moves"] = m_crm

    # Rule 6: custom_lines (LWW by updated_at, tie server_wins, tombstones 90d, cap 80 active)
    by_cl: dict[str, tuple[dict[str, Any], datetime]] = {}
    for origin, lst in (("server", s.get("custom_lines") or []), ("client", c.get("custom_lines") or [])):
        for item in lst:
            if not isinstance(item, dict) or not item.get("id"):
                continue
            cid = str(item["id"])
            obj = deepcopy(item)
            dt = (
                try_parse_iso_utc(obj.get("updated_at")) or server_dt
                if origin == "server"
                else clamp_ts(obj.get("updated_at"), max_dt, clamped_client_dt, f"custom_lines.{cid}.updated_at", conflicts)
            )
            obj["updated_at"] = fmt_iso(dt)
            if cid not in by_cl or dt > by_cl[cid][1]:
                by_cl[cid] = (obj, dt)
    active_cl = [(cid, v[0], v[1]) for cid, v in by_cl.items() if not bool(v[0].get("deleted", False))]
    tomb_cl = [(cid, v[0], v[1]) for cid, v in by_cl.items() if bool(v[0].get("deleted", False)) and v[1] >= tombstone_cutoff]
    active_cl.sort(key=lambda x: (-x[2].timestamp(), x[0]))
    if len(active_cl) > 80:
        evicted_cl = len(active_cl) - 80
        active_cl = active_cl[:80]
        conflicts.append(
            {
                "field": "custom_lines",
                "winner": "merged",
                "reason": "cap_evicted",
                "server_value": 80,
                "client_value": 80 + evicted_cl,
            }
        )
    merged["custom_lines"] = [x[1] for x in active_cl + tomb_cl]

    # profile_stats
    sp, cp = s["profile_stats"], c["profile_stats"]
    mp = deepcopy(sp)
    mp["best_streak"] = max_int("profile_stats.best_streak", sp.get("best_streak"), cp.get("best_streak"))
    mp["puzzle_rush_best"] = max_int("profile_stats.puzzle_rush_best", sp.get("puzzle_rush_best"), cp.get("puzzle_rush_best"))
    mp["best_vision_score"] = max_int("profile_stats.best_vision_score", sp.get("best_vision_score"), cp.get("best_vision_score"))
    mp["games_reviewed_count"] = max_int("profile_stats.games_reviewed_count", sp.get("games_reviewed_count"), cp.get("games_reviewed_count"))
    mp["flash_reviews_completed"] = max_int("profile_stats.flash_reviews_completed", sp.get("flash_reviews_completed"), cp.get("flash_reviews_completed"))
    mp["opening_xp"] = max_int("profile_stats.opening_xp", sp.get("opening_xp"), cp.get("opening_xp"))

    s_elo_parsed = try_parse_iso_utc(sp.get("puzzle_elo_updated_at"))
    s_elo_dt = s_elo_parsed or server_dt
    c_elo_dt = clamp_ts(cp.get("puzzle_elo_updated_at"), max_dt, clamped_client_dt, "profile_stats.puzzle_elo_updated_at", conflicts)
    raw_cp = client_state_raw.get("profile_stats") or {}
    if not isinstance(raw_cp, dict):
        raise ApiError(422, "INVALID_SYNC_STATE", "profile_stats must be an object.")
    if "puzzle_elo" in raw_cp and (c_elo_dt > s_elo_dt or server_state_raw is None or s_elo_parsed is None):
        mp["puzzle_elo"] = _safe_int(cp.get("puzzle_elo", 800), 800, min_val=100, max_val=2800, field="profile_stats.puzzle_elo", strict=True)
        mp["puzzle_streak"] = _safe_int(cp.get("puzzle_streak", 0), 0, field="profile_stats.puzzle_streak", strict=True)
        mp["puzzle_elo_updated_at"] = fmt_iso(c_elo_dt)
    else:
        mp["puzzle_elo"] = _safe_int(sp.get("puzzle_elo", 800), 800, min_val=100, max_val=2800, field="profile_stats.puzzle_elo", strict=False)
        if "puzzle_streak" in raw_cp and (c_elo_dt > s_elo_dt or server_state_raw is None or s_elo_parsed is None):
            mp["puzzle_streak"] = _safe_int(cp.get("puzzle_streak", 0), 0, field="profile_stats.puzzle_streak", strict=True)
        else:
            mp["puzzle_streak"] = _safe_int(sp.get("puzzle_streak", 0), 0, field="profile_stats.puzzle_streak", strict=False)
        mp["puzzle_elo_updated_at"] = fmt_iso(s_elo_dt)

    # theme_stats: fold camelCase/aliases onto canonical snake_case keys
    m_th: dict[str, dict[str, int]] = {}
    for origin, raw_map in (("server", sp.get("theme_stats") or {}), ("client", cp.get("theme_stats") or {})):
        if not isinstance(raw_map, dict):
            continue
        for th, rec in raw_map.items():
            if not isinstance(rec, dict):
                continue
            canon_th = normalize_theme_token(str(th)) or str(th)
            att = _safe_int(rec.get("attempts", 0), 0, field=f"theme_stats.{canon_th}.attempts", strict=origin == "client")
            sol = _safe_int(rec.get("solved", 0), 0, field=f"theme_stats.{canon_th}.solved", strict=origin == "client")
            prev = m_th.get(canon_th)
            if prev is None:
                m_th[canon_th] = {"attempts": att, "solved": min(att, sol)}
            else:
                new_att = max(prev["attempts"], att)
                new_sol = min(new_att, max(prev["solved"], sol))
                m_th[canon_th] = {"attempts": new_att, "solved": new_sol}
    mp["theme_stats"] = m_th

    # online_profile
    so, co = sp.get("online_profile"), cp.get("online_profile")
    if isinstance(co, dict) and not isinstance(so, dict):
        co_clean = deepcopy(co)
        co_dt = clamp_ts(co_clean.get("synced_at"), max_dt, clamped_client_dt, "profile_stats.online_profile.synced_at", conflicts)
        co_clean["synced_at"] = fmt_iso(co_dt)
        mp["online_profile"] = co_clean
    elif isinstance(co, dict) and isinstance(so, dict):
        s_o_dt = try_parse_iso_utc(so.get("synced_at")) or server_dt
        c_o_dt = clamp_ts(co.get("synced_at"), max_dt, clamped_client_dt, "profile_stats.online_profile.synced_at", conflicts)
        co_clean = deepcopy(co)
        co_clean["synced_at"] = fmt_iso(c_o_dt)
        mp["online_profile"] = co_clean if c_o_dt > s_o_dt else deepcopy(so)

    # saved_games: tombstones 90d, active sorted by (played_at DESC, updated_at DESC, id ASC), cap 100
    by_sg: dict[str, tuple[dict[str, Any], datetime, datetime]] = {}
    for origin, gl in (("server", sp.get("saved_games") or []), ("client", cp.get("saved_games") or [])):
        for g in gl:
            if not isinstance(g, dict) or not g.get("id"):
                continue
            gid = str(g["id"])
            obj = deepcopy(g)
            upd_dt = (
                try_parse_iso_utc(obj.get("updated_at") or obj.get("played_at")) or server_dt
                if origin == "server"
                else clamp_ts(obj.get("updated_at") or obj.get("played_at"), max_dt, clamped_client_dt, f"saved_games.{gid}.updated_at", conflicts)
            )
            played_dt = (
                try_parse_iso_utc(obj.get("played_at")) or upd_dt
                if origin == "server"
                else clamp_ts(obj.get("played_at"), max_dt, upd_dt, f"saved_games.{gid}.played_at", conflicts)
            )
            obj["updated_at"] = fmt_iso(upd_dt)
            if "played_at" in obj:
                obj["played_at"] = fmt_iso(played_dt)
            if gid not in by_sg or upd_dt > by_sg[gid][1]:
                by_sg[gid] = (obj, upd_dt, played_dt)
    active_sg = [(gid, v[0], v[1], v[2]) for gid, v in by_sg.items() if not bool(v[0].get("deleted", False))]
    tomb_sg = [(gid, v[0], v[1], v[2]) for gid, v in by_sg.items() if bool(v[0].get("deleted", False)) and v[1] >= tombstone_cutoff]
    active_sg.sort(key=lambda x: (-x[3].timestamp(), -x[2].timestamp(), x[0]))
    if len(active_sg) > 100:
        evicted_sg = len(active_sg) - 100
        active_sg = active_sg[:100]
        conflicts.append(
            {
                "field": "profile_stats.saved_games",
                "winner": "merged",
                "reason": "cap_evicted",
                "server_value": 100,
                "client_value": 100 + evicted_sg,
            }
        )
    mp["saved_games"] = [x[1] for x in active_sg + tomb_sg]
    merged["profile_stats"] = mp

    # Rule 7: Settings (already strictly validated against ALLOWED_SETTINGS_KEYS -> LWW by updated_at, tie server_wins)
    s_set = _sanitize_legacy_server_settings(s.get("settings"))
    s_set = _deep_fill(default_sync_state()["settings"], s_set)
    c_set = _deep_fill(default_sync_state()["settings"], c.get("settings"))
    s_set_parsed = try_parse_iso_utc(s_set.get("updated_at"))
    s_set_dt = s_set_parsed or server_dt
    c_set_dt = clamp_ts(c_set.get("updated_at"), max_dt, clamped_client_dt, "settings.updated_at", conflicts)
    raw_c_settings = client_state_raw.get("settings")
    has_client_settings = isinstance(raw_c_settings, dict) and len(raw_c_settings) > 0
    if has_client_settings and (c_set_dt > s_set_dt or server_state_raw is None or s_set_parsed is None):
        merged_set = deepcopy(s_set)
        for k, v in raw_c_settings.items():
            if v is not None:
                merged_set[k] = deepcopy(v)
        merged_set = _deep_fill(default_sync_state()["settings"], merged_set)
        merged_set["updated_at"] = fmt_iso(c_set_dt)
        merged["settings"] = merged_set
    else:
        merged["settings"] = s_set

    # Rule 7: rank_progress (monotonic max rank_index aligned to CHESSMIND_RANK_KEYS)
    sr, cr = s["rank_progress"], c["rank_progress"]
    sr_dt = try_parse_iso_utc(sr.get("updated_at")) or server_dt
    cr_dt = clamp_ts(cr.get("updated_at"), max_dt, clamped_client_dt, "rank_progress.updated_at", conflicts)
    s_ridx = _safe_int(sr.get("rank_index", 0), 0, max_val=len(CHESSMIND_RANK_KEYS) - 1, field="rank_progress.rank_index", strict=False)
    c_ridx = _safe_int(cr.get("rank_index", 0), 0, max_val=len(CHESSMIND_RANK_KEYS) - 1, field="rank_progress.rank_index", strict=True)
    m_ridx = max(s_ridx, c_ridx)
    if bool(client_state_raw.get("rank_progress")) and c_ridx < s_ridx:
        conflicts.append(
            {
                "field": "rank_progress.rank_index",
                "winner": "server",
                "reason": "monotonic_max",
                "server_value": s_ridx,
                "client_value": c_ridx,
            }
        )
    merged["rank_progress"] = {
        "current_rank": CHESSMIND_RANK_KEYS[m_ridx],
        "rank_index": m_ridx,
        "passed_rank_tests": max_int(
            "rank_progress.passed_rank_tests", sr.get("passed_rank_tests"), cr.get("passed_rank_tests")
        ),
        "completed_cups": union_sorted(sr.get("completed_cups"), cr.get("completed_cups")),
        "updated_at": fmt_iso(max(sr_dt, cr_dt)),
    }

    # Rule 7: player_card_rarity (monotonic max tier_index aligned to RARITY_TIERS)
    spcr, cpcr = s["player_card_rarity"], c["player_card_rarity"]
    spcr_dt = try_parse_iso_utc(spcr.get("updated_at")) or server_dt
    cpcr_dt = clamp_ts(cpcr.get("updated_at"), max_dt, clamped_client_dt, "player_card_rarity.updated_at", conflicts)
    s_tidx = _safe_int(spcr.get("tier_index", 0), 0, max_val=len(RARITY_TIERS) - 1, field="player_card_rarity.tier_index", strict=False)
    c_tidx = _safe_int(cpcr.get("tier_index", 0), 0, max_val=len(RARITY_TIERS) - 1, field="player_card_rarity.tier_index", strict=True)
    m_tidx = max(s_tidx, c_tidx)
    if bool(client_state_raw.get("player_card_rarity")) and c_tidx < s_tidx:
        conflicts.append(
            {
                "field": "player_card_rarity.tier_index",
                "winner": "server",
                "reason": "monotonic_max",
                "server_value": s_tidx,
                "client_value": c_tidx,
            }
        )
    merged["player_card_rarity"] = {
        "tier_key": RARITY_TIERS[m_tidx],
        "tier_index": m_tidx,
        "updated_at": fmt_iso(max(spcr_dt, cpcr_dt)),
    }

    # Rule 7: training_plan (LWW by updated_at, tie server_wins)
    stp, ctp = s["training_plan"], c["training_plan"]
    s_tp_parsed = try_parse_iso_utc(stp.get("updated_at"))
    s_tp_dt = s_tp_parsed or server_dt
    c_tp_dt = clamp_ts(ctp.get("updated_at"), max_dt, clamped_client_dt, "training_plan.updated_at", conflicts)
    if bool(client_state_raw.get("training_plan")) and (c_tp_dt > s_tp_dt or server_state_raw is None or s_tp_parsed is None):
        ctp_out = deepcopy(ctp)
        ctp_out["updated_at"] = fmt_iso(c_tp_dt)
        merged["training_plan"] = ctp_out
    else:
        merged["training_plan"] = deepcopy(stp)

    # Rule 7: placement_result (completed: true beats false, then non-null completed_at, then LWW)
    spl, cpl = s["placement_result"], c["placement_result"]
    s_done, c_done = bool(spl.get("completed")), bool(cpl.get("completed"))
    if c_done and not s_done:
        cpl_out = deepcopy(cpl)
        if cpl_out.get("completed_at"):
            cpl_out["completed_at"] = fmt_iso(
                clamp_optional_ts(cpl_out.get("completed_at"), max_dt, "placement_result.completed_at", conflicts)
            )
        merged["placement_result"] = cpl_out
        if server_state_raw is not None:
            conflicts.append(
                {
                    "field": "placement_result",
                    "winner": "client",
                    "reason": "rule_precedence",
                    "server_value": False,
                    "client_value": True,
                }
            )
    elif s_done and not c_done:
        merged["placement_result"] = deepcopy(spl)
        if bool(client_state_raw.get("placement_result")):
            conflicts.append(
                {
                    "field": "placement_result",
                    "winner": "server",
                    "reason": "rule_precedence",
                    "server_value": True,
                    "client_value": False,
                }
            )
    elif c_done and s_done:
        s_p_dt = try_parse_iso_utc(spl.get("completed_at"))
        c_p_dt = clamp_optional_ts(cpl.get("completed_at"), max_dt, "placement_result.completed_at", conflicts)
        if c_p_dt is not None and s_p_dt is None:
            cpl_out = deepcopy(cpl)
            cpl_out["completed_at"] = fmt_iso(c_p_dt)
            merged["placement_result"] = cpl_out
        elif s_p_dt is not None and c_p_dt is None:
            merged["placement_result"] = deepcopy(spl)
        elif c_p_dt is not None and s_p_dt is not None and c_p_dt > s_p_dt:
            cpl_out = deepcopy(cpl)
            cpl_out["completed_at"] = fmt_iso(c_p_dt)
            merged["placement_result"] = cpl_out
        else:
            merged["placement_result"] = deepcopy(spl)
    else:
        merged["placement_result"] = deepcopy(spl)

    new_server_ts = now_dt.strftime("%Y-%m-%dT%H:%M:%SZ")

    # Merge last_streak_recovery_date (lexicographically latest valid YYYY-MM-DD)
    s_rec = s.get("last_streak_recovery_date")
    c_rec = c.get("last_streak_recovery_date")
    rec_candidates = [
        str(x).strip()
        for x in (s_rec, c_rec)
        if _parse_ymd(x) is not None
    ]
    merged["last_streak_recovery_date"] = max(rec_candidates) if rec_candidates else None

    # Merge preferred_moves (union of Fen4 -> UCI overrides; newer client wins per key)
    s_pref = s.get("preferred_moves") if isinstance(s.get("preferred_moves"), dict) else {}
    c_pref = c.get("preferred_moves") if isinstance(c.get("preferred_moves"), dict) else {}
    m_pref: dict[str, str] = {}
    for k_raw, v_raw in s_pref.items():
        if isinstance(k_raw, str) and isinstance(v_raw, str) and k_raw.strip() and v_raw.strip():
            m_pref[k_raw.strip()] = v_raw.strip().lower()
    if clamped_client_dt >= server_dt or server_state_raw is None:
        for k_raw, v_raw in c_pref.items():
            if isinstance(k_raw, str) and isinstance(v_raw, str) and k_raw.strip() and v_raw.strip():
                m_pref[k_raw.strip()] = v_raw.strip().lower()
    else:
        for k_raw, v_raw in c_pref.items():
            if isinstance(k_raw, str) and isinstance(v_raw, str) and k_raw.strip() and v_raw.strip():
                m_pref.setdefault(k_raw.strip(), v_raw.strip().lower())
    merged["preferred_moves"] = m_pref

    # Merge top-level appearance preferences (client wins when newer, preserves 29-key settings contract)
    s_accent = s.get("accent_theme") if isinstance(s.get("accent_theme"), str) and s.get("accent_theme").strip() else "lotusOrange"
    raw_c_accent = client_state_raw.get("accent_theme")
    c_accent = raw_c_accent if isinstance(raw_c_accent, str) and raw_c_accent.strip() else None
    if c_accent is not None and (clamped_client_dt > server_dt or server_state_raw is None):
        merged["accent_theme"] = c_accent.strip()
    else:
        merged["accent_theme"] = s_accent

    s_icon = s.get("app_icon") if isinstance(s.get("app_icon"), str) and s.get("app_icon").strip() else "classic"
    raw_c_icon = client_state_raw.get("app_icon")
    c_icon = raw_c_icon if isinstance(raw_c_icon, str) and raw_c_icon.strip() else None
    if c_icon is not None and (clamped_client_dt > server_dt or server_state_raw is None):
        merged["app_icon"] = c_icon.strip()
    else:
        merged["app_icon"] = s_icon

    return new_server_ts, merged, conflicts
