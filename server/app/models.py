"""Pydantic v2 API contracts matching shared/contracts/openapi.json."""

from __future__ import annotations

from typing import Annotated, Any, Literal
import re
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

_SAFE_SHORT_TOKEN_RE = re.compile(r"^[A-Za-z0-9_+#=\-./\s]+$")


class ApiError(Exception):
    def __init__(
        self,
        status_code: int,
        code: str,
        message: str,
        *,
        details: dict[str, Any] | None = None,
        retry_after_ms: int | None = None,
    ) -> None:
        super().__init__(message)
        self.status_code = status_code
        self.code = code
        self.message = message
        self.details = details
        self.retry_after_ms = retry_after_ms


class StrictModel(BaseModel):
    model_config = ConfigDict(extra="ignore")


class EngineAnalyzeRequest(StrictModel):
    fen: str = Field(..., min_length=15, max_length=128)
    depth: int | None = Field(default=12, ge=1, le=18)
    movetime_ms: int | None = Field(default=1200, ge=50, le=5000)
    multipv: int | None = Field(default=1, ge=1, le=5)


class EnginePvLine(StrictModel):
    rank: int
    eval_cp: int | None = None
    mate_in: int | None = None
    pv: list[str]
    depth: int


class EngineAnalyzeResponse(StrictModel):
    fen: str
    depth: int
    eval_cp: int | None = None
    mate_in: int | None = None
    best_move_uci: str | None = None
    pv: list[str]
    lines: list[EnginePvLine]
    cached: bool
    elapsed_ms: int


class EngineGameRequest(StrictModel):
    moves_uci: list[str] | None = Field(default=None, min_length=1, max_length=300)
    pgn: str | None = Field(default=None, min_length=1, max_length=32768)
    initial_fen: str | None = Field(default=None, min_length=15, max_length=128)
    depth: int | None = Field(default=10, ge=1, le=14)
    movetime_ms: int | None = Field(default=120, ge=50, le=500)
    sample_rate: int | None = Field(default=1, ge=1, le=5)

    @model_validator(mode="after")
    def validate_xor_moves_pgn(self) -> EngineGameRequest:
        has_moves = self.moves_uci is not None
        has_pgn = self.pgn is not None
        if has_moves == has_pgn:
            raise ValueError("Provide exactly one of moves_uci or pgn.")
        return self


class InitialEval(StrictModel):
    eval_cp: int | None = None
    mate_in: int | None = None
    best_move_uci: str | None = None
    depth: int


class AnalyzedPly(StrictModel):
    ply: int
    san: str
    uci: str
    fen_before: str
    fen_after: str
    mover_side: Literal["w", "b"]
    eval_before_cp: int | None = None
    mate_before: int | None = None
    eval_after_cp: int | None = None
    mate_after: int | None = None
    best_move_uci: str | None = None
    centipawn_loss: int
    classification: Literal[
        "brilliant", "best", "book", "good", "inaccuracy", "mistake", "blunder"
    ]
    sampled: bool


class TheoryDeviation(StrictModel):
    ply: int
    expected_uci: str
    played_uci: str
    line_name: str


class EngineGameResponse(StrictModel):
    white_name: str
    black_name: str
    result: Literal["1-0", "0-1", "1/2-1/2", "*"]
    initial_fen: str
    initial_eval: InitialEval
    plies: list[AnalyzedPly]
    accuracy_white: float
    accuracy_black: float
    white_opening_accuracy: float | None = None
    white_middlegame_accuracy: float | None = None
    white_endgame_accuracy: float | None = None
    black_opening_accuracy: float | None = None
    black_middlegame_accuracy: float | None = None
    black_endgame_accuracy: float | None = None
    first_theory_deviation: TheoryDeviation | None = None
    elapsed_ms: int


class EnginePlayoutRequest(StrictModel):
    fen: str = Field(..., min_length=15, max_length=128)
    skill_level: int | None = Field(default=20, ge=0, le=20)
    movetime_ms: int | None = Field(default=400, ge=50, le=3000)
    explain: bool | None = False
    mode: Literal["free", "advantage", "equal", "survive_25"] | None = "free"


class EnginePlayoutResponse(StrictModel):
    move_uci: str
    move_san: str
    eval_cp: int | None = None
    mate_in: int | None = None
    pv: list[str]
    explanation_key: str | None = None
    explanation_params: dict[str, Any] | None = None
    elapsed_ms: int


class EngineBotRequest(StrictModel):
    fen: str = Field(..., min_length=15, max_length=128)
    elo: int = Field(..., ge=400, le=2850)
    movetime_ms: int | None = Field(default=None, ge=50, le=3000)


class EngineBotResponse(StrictModel):
    move_uci: str
    move_san: str
    eval_cp: int | None = None
    mate_in: int | None = None
    applied_elo: int
    elapsed_ms: int


class PuzzleItem(StrictModel):
    id: str
    fen: str
    rating: int
    moves_uci: list[str]
    themes: list[str]
    source: str


class PuzzleQueryResponse(StrictModel):
    total: int
    limit: int
    offset: int
    items: list[PuzzleItem]


class DailyPuzzleResponse(StrictModel):
    date_utc: str
    puzzle: PuzzleItem
    source: Literal["lichess", "local_fallback"]


class OpeningMoveStat(StrictModel):
    uci: str
    san: str
    white_wins: int
    draws: int
    black_wins: int
    total_games: int
    avg_elo: int


class OpeningItem(StrictModel):
    fen: str
    eco: str
    name_en: str
    name_ar: str
    elo_band: str
    white_wins: int
    draws: int
    black_wins: int
    total_games: int
    avg_elo: int
    moves_uci: list[str]
    top_moves: list[OpeningMoveStat]


class OpeningSearchResponse(StrictModel):
    total: int
    limit: int
    offset: int
    items: list[OpeningItem]


class SyzygyMove(StrictModel):
    uci: str
    san: str
    category: str
    dtz: int | None = None
    dtm: int | None = None


class SyzygyProbeResponse(StrictModel):
    fen: str
    category: str
    dtz: int | None = None
    dtm: int | None = None
    best_move_uci: str | None = None
    moves: list[SyzygyMove]
    cached: bool


ALLOWED_SETTINGS_KEYS: frozenset[str] = frozenset(
    {
        "updated_at",
        "locale",
        "theme_preference",
        "board_theme",
        "piece_style",
        "text_size",
        "sound_enabled",
        "haptics_enabled",
        "show_coordinates",
        "show_eval_bar",
        "puzzle_retry_after_mistake",
        "voice_coach_enabled",
        "voice_auto_read",
        "reduce_motion",
        "blindfold_training",
        "adaptive_puzzles",
        "cloud_eval_enabled",
        "daily_reminder_enabled",
        "daily_reminder_hour",
        "has_completed_onboarding",
        "preferred_focus",
        "active_online_platform",
        "lichess_username",
        "chesscom_username",
        "ai_provider",
        "ai_model",
        "ai_custom_endpoint",
        "play_mode",
        "display_name",
    }
)


class GuestAuthRequest(StrictModel):
    device_id: str = Field(..., min_length=4, max_length=128)
    device_secret: str | None = Field(default=None, min_length=16, max_length=256)
    client_app: Literal["maui", "flutter"] = "flutter"
    platform: Literal["android", "ios", "windows", "macos", "linux", "web"] = "android"


class RegisterRequest(StrictModel):
    email: str = Field(..., min_length=5, max_length=254)
    password: str = Field(..., min_length=8, max_length=128)
    display_name: str | None = Field(default=None, max_length=64)
    device_id: str | None = Field(default=None, max_length=128)
    client_app: Literal["maui", "flutter"] = "flutter"
    platform: Literal["android", "ios", "windows", "macos", "linux", "web"] = "android"
    guest_token: str | None = Field(default=None, max_length=256)
    client_updated_at: str | None = Field(default=None, max_length=64)
    client_state: dict[str, Any] | None = None


class LoginRequest(StrictModel):
    email: str = Field(..., min_length=5, max_length=254)
    password: str = Field(..., min_length=1, max_length=128)
    device_id: str | None = Field(default=None, max_length=128)
    client_app: Literal["maui", "flutter"] = "flutter"
    platform: Literal["android", "ios", "windows", "macos", "linux", "web"] = "android"
    guest_token: str | None = Field(default=None, max_length=256)
    client_updated_at: str | None = Field(default=None, max_length=64)
    client_state: dict[str, Any] | None = None


class ChangePasswordRequest(StrictModel):
    current_password: str = Field(..., min_length=1, max_length=128)
    new_password: str = Field(..., min_length=8, max_length=128)


class RecoverPasswordRequest(StrictModel):
    email: str = Field(..., min_length=5, max_length=254)
    recovery_code: str = Field(..., min_length=6, max_length=64)
    new_password: str = Field(..., min_length=8, max_length=128)
    device_id: str | None = Field(default=None, max_length=128)
    client_app: Literal["maui", "flutter"] = "flutter"
    platform: Literal["android", "ios", "windows", "macos", "linux", "web"] = "android"


class AuthResponse(StrictModel):
    user_id: str
    account_type: Literal["guest", "registered", "legacy_key"]
    email: str | None = None
    display_name: str | None = None
    session_token: str
    device_secret: str | None = None
    recovery_code: str | None = None
    server_updated_at: str | None = None
    merged_state: dict[str, Any] | None = None


class AuthMeResponse(StrictModel):
    user_id: str
    account_type: Literal["guest", "registered", "legacy_key"]
    email: str | None = None
    display_name: str | None = None
    created_at: str | None = None


class AiCoachRequest(StrictModel):
    fen: str = Field(..., min_length=15, max_length=128)
    question: str = Field(..., min_length=1, max_length=600)
    last_move: str | None = Field(default=None, max_length=32)
    best_move: str | None = Field(default=None, max_length=32)
    eval_text: str | None = Field(default=None, max_length=32)
    locale: Literal["ar", "en"] = "ar"
    fen_after: str | None = Field(default=None, min_length=15, max_length=128)
    pv_line: str | None = Field(default=None, max_length=160)
    refutation_line: str | None = Field(default=None, max_length=160)
    user_color: Literal["white", "black"] | None = None
    dialect: Literal["fusha", "egyptian"] = "fusha"
    player_elo: int | None = Field(default=None, ge=100, le=3500)
    board_facts: str | None = Field(default=None, max_length=320)

    @field_validator("last_move", "best_move", "eval_text", mode="before")
    @classmethod
    def sanitize_chess_meta(cls, value: Any) -> Any:
        if value is None:
            return None
        if not isinstance(value, str):
            raise ValueError("Expected string value.")
        cleaned = " ".join(value.strip().split())
        if not cleaned:
            return None
        if not _SAFE_SHORT_TOKEN_RE.match(cleaned):
            raise ValueError("Invalid characters in chess move/eval field.")
        return cleaned

    @field_validator("pv_line", "refutation_line", "board_facts", mode="before")
    @classmethod
    def sanitize_coach_context_line(cls, value: Any) -> Any:
        if value is None:
            return None
        if not isinstance(value, str):
            raise ValueError("Expected string value.")
        cleaned = " ".join(value.replace("\x00", "").strip().split())
        return cleaned or None

    @field_validator("question", mode="before")
    @classmethod
    def sanitize_question(cls, value: Any) -> str:
        if not isinstance(value, str):
            raise ValueError("Question must be a string.")
        cleaned = " ".join(value.replace("\x00", "").strip().split())
        if not cleaned:
            raise ValueError("Question cannot be empty.")
        return cleaned


class AiCoachResponse(StrictModel):
    answer: str
    provider: str
    model: str
    cached: bool = False


class SyncPushRequest(StrictModel):
    schema_version: Literal[1] = 1
    client_app: Literal["maui", "flutter"]
    device_id: str = Field(..., min_length=1, max_length=128)
    platform: Literal["android", "ios", "windows", "macos", "linux", "web"]
    client_updated_at: str
    state: dict[str, Any]

    @model_validator(mode="after")
    def validate_settings_additional_properties(self) -> SyncPushRequest:
        if "settings" in self.state and self.state["settings"] is not None:
            raw_settings = self.state["settings"]
            if not isinstance(raw_settings, dict):
                raise ValueError("state.settings must be an object.")
            extra_keys = sorted(set(raw_settings.keys()) - ALLOWED_SETTINGS_KEYS)
            if extra_keys:
                raise ValueError(
                    f"Unexpected properties in state.settings (additionalProperties: false): {', '.join(extra_keys)}"
                )
        return self


class MpCreateRoomRequest(StrictModel):
    time_control_ms: int = Field(default=300_000, ge=30_000, le=3_600_000)
    increment_ms: int = Field(default=0, ge=0, le=60_000)
    preferred_side: Literal["random", "white", "black"] = "random"
    display_name: str | None = Field(default=None, max_length=48)
    variant: Literal["standard", "chess960"] = "standard"
    chess960_pos: int | None = Field(default=None, ge=0, le=959)


class MpJoinRoomRequest(StrictModel):
    display_name: str | None = Field(default=None, max_length=48)


class MpGameActionRequest(StrictModel):
    """REST fallback for in-game actions when a WebSocket cannot be opened."""

    type: Literal[
        "move",
        "resign",
        "abort",
        "offer_draw",
        "accept_draw",
        "decline_draw",
        "claim_timeout",
        "offer_rematch",
        "accept_rematch",
    ]
    uci: str | None = Field(default=None, min_length=4, max_length=5, pattern=r"^[a-h][1-8][a-h][1-8][qrbn]?$")


class MpQueueRequest(StrictModel):
    time_control_ms: int = Field(default=300_000, ge=30_000, le=3_600_000)
    increment_ms: int = Field(default=0, ge=0, le=60_000)
    display_name: str | None = Field(default=None, max_length=48)
    variant: Literal["standard", "chess960"] = "standard"


class FriendRequestBody(StrictModel):
    to_user_id: str = Field(..., min_length=2, max_length=64)


class FriendRespondBody(StrictModel):
    requester_user_id: str = Field(..., min_length=2, max_length=64)
    accept: bool = True


class CreateClubRequest(StrictModel):
    name: str = Field(..., min_length=2, max_length=64)
    description: str = Field(default="", max_length=280)
    badge_color: Literal["blue", "emerald", "gold", "purple", "crimson", "obsidian"] = "blue"
    is_public: bool = True


class ClubMessageRequest(StrictModel):
    body: str = Field(..., min_length=1, max_length=400)


BossStageWire = Literal["hex_king", "alien_pawn", "arcane_boss", "alien_ufo", "the_wall"]


class BossChallengeCreateRequest(StrictModel):
    to_user_id: str = Field(..., min_length=2, max_length=64)
    stage_id: BossStageWire
    # Sender's best record on the stage at the time of the challenge.
    stars: int = Field(default=0, ge=0, le=3)
    best_turns: int = Field(default=0, ge=0, le=999)


class BossRecordReport(StrictModel):
    stage_id: BossStageWire
    stars: int = Field(..., ge=0, le=3)
    best_turns: int = Field(default=0, ge=0, le=999)


class PuzzleShareCreateRequest(StrictModel):
    to_user_id: str = Field(..., min_length=2, max_length=64)
    puzzle_id: str = Field(..., min_length=1, max_length=64, pattern=r"^[A-Za-z0-9_\-:.]+$")
    fen: str = Field(..., min_length=10, max_length=100)
    moves_uci: list[Annotated[str, Field(min_length=4, max_length=5, pattern=r"^[a-h][1-8][a-h][1-8][qrbnQRBN]?$")]] = Field(
        ..., min_length=2, max_length=40
    )
    rating: int = Field(default=0, ge=0, le=4000)
    themes: list[Annotated[str, Field(min_length=1, max_length=40)]] = Field(default_factory=list, max_length=12)


class PuzzleShareResultRequest(StrictModel):
    solved: bool
    wrong_moves: int = Field(default=0, ge=0, le=50)
    revealed: bool = False
    time_ms: int = Field(default=0, ge=0, le=3_600_000)


class OAuthGoogleRequest(StrictModel):
    id_token: str = Field(..., min_length=10, max_length=4096)
    nonce: str | None = Field(default=None, max_length=256)
    device_id: str | None = Field(default=None, max_length=128)
    client_app: Literal["maui", "flutter"] = "flutter"
    platform: Literal["android", "ios", "windows", "macos", "linux", "web"] = "android"
    guest_token: str | None = Field(default=None, max_length=256)
    client_updated_at: str | None = Field(default=None, max_length=64)
    client_state: dict[str, Any] | None = None


class OAuthAppleRequest(StrictModel):
    identity_token: str = Field(..., min_length=10, max_length=4096)
    nonce: str | None = Field(default=None, max_length=256)
    display_name: str | None = Field(default=None, max_length=64)
    device_id: str | None = Field(default=None, max_length=128)
    client_app: Literal["maui", "flutter"] = "flutter"
    platform: Literal["android", "ios", "windows", "macos", "linux", "web"] = "ios"
    guest_token: str | None = Field(default=None, max_length=256)
    client_updated_at: str | None = Field(default=None, max_length=64)
    client_state: dict[str, Any] | None = None


class ForgotPasswordRequest(StrictModel):
    email: str = Field(..., min_length=5, max_length=254)


class ResetPasswordRequest(StrictModel):
    email: str = Field(..., min_length=5, max_length=254)
    code: str = Field(..., min_length=4, max_length=16)
    new_password: str = Field(..., min_length=8, max_length=128)
    device_id: str | None = Field(default=None, max_length=128)
    client_app: Literal["maui", "flutter"] = "flutter"
    platform: Literal["android", "ios", "windows", "macos", "linux", "web"] = "android"


class DailyAttemptRequest(StrictModel):
    day_utc: str | None = Field(default=None, max_length=16)
    solved: bool = True
    time_ms: int = Field(..., ge=100, le=3_600_000)
    mistakes: int = Field(default=0, ge=0, le=50)


class ShareGameRequest(StrictModel):
    title: str = Field(default="ChessMind Game", max_length=140)
    white: str = Field(default="White", max_length=80)
    black: str = Field(default="Black", max_length=80)
    result: Literal["1-0", "0-1", "1/2-1/2", "*"] = "*"
    pgn: str = Field(..., min_length=2, max_length=65_536)
    white_accuracy: float | None = Field(default=None, ge=0.0, le=100.0)
    black_accuracy: float | None = Field(default=None, ge=0.0, le=100.0)
