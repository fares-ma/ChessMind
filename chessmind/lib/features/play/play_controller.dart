import 'dart:async';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/calibration/continuous_calibration_service.dart';
import '../../core/coach/coach_phrases.dart';
import '../../core/coach/coach_text.dart';
import '../../core/coach/impulse_detector_service.dart';
import '../../core/engine/chess960.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/native/chessmind_rust_bridge.dart';
import '../../core/platform/platform_compat.dart';
import '../../core/storage/app_storage.dart';
import '../../data/binary_opening_book.dart';
import '../../data/opening_stats_loader.dart';
import '../account/closed_loop_trainer_service.dart';
import '../openings/openings_controller.dart';
import '../review/game_review_service.dart';
import '../review/review_cache_store.dart';
import 'human_bot_selector.dart';
import 'shadow_self_bot_service.dart';

/// Isolated clock state so 1-second timer ticks ONLY rebuild the clock pill
/// and NEVER rebuild the chessboard or move list on low-spec tablets.
class PlayClockState {
  const PlayClockState({
    required this.whiteRemainingMs,
    required this.blackRemainingMs,
    required this.isUnlimited,
  });

  final int whiteRemainingMs;
  final int blackRemainingMs;
  final bool isUnlimited;
}

class PlayClockNotifier extends Notifier<PlayClockState> {
  @override
  PlayClockState build() => const PlayClockState(
        whiteRemainingMs: 0,
        blackRemainingMs: 0,
        isUnlimited: true,
      );

  void reset({required int initialMs, required bool isUnlimited}) {
    state = PlayClockState(
      whiteRemainingMs: initialMs,
      blackRemainingMs: initialMs,
      isUnlimited: isUnlimited,
    );
  }

  void setTimes({required int whiteMs, required int blackMs}) {
    state = PlayClockState(
      whiteRemainingMs: whiteMs,
      blackRemainingMs: blackMs,
      isUnlimited: state.isUnlimited,
    );
  }
}

final playClockProvider = NotifierProvider<PlayClockNotifier, PlayClockState>(
  PlayClockNotifier.new,
);

/// Real-time Lotus-style Move Coach feedback computed via Rust FFI (`cm_analyze_move`).
class LiveCoachFeedback {
  const LiveCoachFeedback({
    required this.ply,
    required this.playedSan,
    required this.classification,
    required this.motif,
    required this.messageAr,
    required this.messageEn,
    required this.voiceClip,
    required this.centipawnLoss,
    this.bestMoveUci,
    this.showWhyArrow = false,
    this.messageEgy,
  });

  final int ply;
  final String playedSan;
  final String classification;
  final String motif;
  final String messageAr;
  final String messageEn;

  /// Egyptian-colloquial variant (null = use the Fusha [messageAr]; the
  /// native move coach only produces Fusha).
  final String? messageEgy;
  final String voiceClip;
  final int centipawnLoss;
  final String? bestMoveUci;
  final bool showWhyArrow;

  String message(bool isArabic) => isArabic ? messageAr : messageEn;

  /// The message in the learner's coach register (Fusha / Egyptian / English).
  String messageFor(AppSettings s) =>
      coachText(s, fusha: messageAr, egy: messageEgy, en: messageEn);

  LiveCoachFeedback copyWith({bool? showWhyArrow}) => LiveCoachFeedback(
        ply: ply,
        playedSan: playedSan,
        classification: classification,
        motif: motif,
        messageAr: messageAr,
        messageEn: messageEn,
        messageEgy: messageEgy,
        voiceClip: voiceClip,
        centipawnLoss: centipawnLoss,
        bestMoveUci: bestMoveUci,
        showWhyArrow: showWhyArrow ?? this.showWhyArrow,
      );
}

class PlayedMoveRecord {
  const PlayedMoveRecord({
    required this.san,
    required this.uci,
    required this.fenAfter,
    required this.move,
    required this.ply,
  });

  final String san;
  final String uci;
  final String fenAfter;
  final Move move;
  final int ply;
}

enum TimeControlOption {
  unlimited(0, 0, '∞', '∞', 'unlimited'),
  bullet1(60, 0, '1+0', '1+0', 'bullet'),
  bullet2plus1(120, 1, '2+1', '2+1', 'bullet'),
  blitz3plus2(180, 2, '3+2', '3+2', 'blitz'),
  blitz5(300, 0, '5+0', '5+0', 'blitz'),
  rapid10(600, 0, '10+0', '10+0', 'rapid'),
  rapid15plus10(900, 10, '15+10', '15+10', 'rapid');

  const TimeControlOption(
    this.initialSeconds,
    this.incrementSeconds,
    this.labelAr,
    this.labelEn,
    this.category,
  );

  final int initialSeconds;
  final int incrementSeconds;
  final String labelAr;
  final String labelEn;
  final String category;

  String categoryLabel(bool isArabic) => switch (category) {
    'bullet' => isArabic ? 'طلقة (Bullet)' : 'Bullet',
    'blitz' => isArabic ? 'خاطف (Blitz)' : 'Blitz',
    'rapid' => isArabic ? 'سريع (Rapid)' : 'Rapid',
    _ => isArabic ? 'بدون وقت' : 'Unlimited',
  };
}

enum GameVariant {
  standard('standard'),
  chess960('chess960');

  const GameVariant(this.slug);
  final String slug;

  String label(bool isArabic) => switch (this) {
        GameVariant.standard => isArabic ? 'شطرنج عادي' : 'Standard',
        GameVariant.chess960 => isArabic ? 'شطرنج فيشر 960' : 'Chess960',
      };
}

class PlayState {
  const PlayState({
    required this.position,
    required this.history,
    required this.viewPly,
    required this.playerSide,
    required this.orientation,
    required this.botLevel,
    required this.isLocalTwoPlayer,
    required this.timeControl,
    required this.whiteRemainingMs,
    required this.blackRemainingMs,
    this.variant = GameVariant.standard,
    this.chess960Position,
    this.initialFen = kInitialFEN,
    this.displayedValidMoves = const {},
    this.isEngineThinking = false,
    this.hintMove,
    this.evaluation,
    this.resignedSide,
    this.timeoutWinner,
    this.isDrawAgreed = false,
    this.ruleDrawReason,
    this.gameSaved = false,
    this.gameId = '',
    this.coachFeedback,
    this.instantReport,
  });

  final Position position;
  final List<PlayedMoveRecord> history;
  final int viewPly;
  final Side playerSide;
  final Side orientation;
  final BotLevel botLevel;
  final bool isLocalTwoPlayer;
  final TimeControlOption timeControl;
  final int whiteRemainingMs;
  final int blackRemainingMs;
  final GameVariant variant;
  final int? chess960Position;
  final String initialFen;
  final ValidMoves displayedValidMoves;
  final bool isEngineThinking;
  final Move? hintMove;
  final EngineEvaluation? evaluation;
  final Side? resignedSide;
  final Side? timeoutWinner;
  final bool isDrawAgreed;
  final String? ruleDrawReason; // 'threefold' | 'fiftyMove' | 'timeoutVsInsufficient'
  final bool gameSaved;
  final String gameId;
  final LiveCoachFeedback? coachFeedback;
  final GameReviewReport? instantReport;

  bool get isChess960 => variant == GameVariant.chess960;

  bool get isViewingLive => viewPly == history.length;

  Position get _startPosition =>
      isChess960 ? Chess960.parseFenPosition(initialFen) : Chess.initial;

  Position get displayedPosition {
    if (viewPly <= 0) return _startPosition;
    if (viewPly >= history.length) return position;
    return Chess.fromSetup(Setup.parseFen(history[viewPly - 1].fenAfter));
  }

  Move? get displayedLastMove {
    if (viewPly <= 0 || viewPly > history.length) return null;
    return history[viewPly - 1].move;
  }

  bool get isGameOver =>
      position.isGameOver ||
      resignedSide != null ||
      timeoutWinner != null ||
      isDrawAgreed ||
      ruleDrawReason != null;

  String pgnString() {
    final result = _pgnResult();
    final buf = StringBuffer();
    buf.writeln('[Event "ChessMind Game"]');
    buf.writeln('[Site "ChessMind App"]');
    buf.writeln('[White "${isLocalTwoPlayer || playerSide == Side.white ? "You" : botLevel.nameEn}"]');
    buf.writeln('[Black "${isLocalTwoPlayer || playerSide == Side.black ? "You" : botLevel.nameEn}"]');
    if (isChess960) {
      buf.writeln('[Variant "Chess960"]');
      buf.writeln('[SetUp "1"]');
      buf.writeln('[FEN "$initialFen"]');
    }
    buf.writeln('[Result "$result"]');
    buf.writeln();
    for (var i = 0; i < history.length; i++) {
      if (i.isEven) {
        buf.write('${(i ~/ 2) + 1}. ');
      }
      buf.write('${history[i].san} ');
    }
    buf.write(result);
    return buf.toString().trim();
  }

  String _pgnResult() {
    if (isDrawAgreed || ruleDrawReason != null) {
      return '1/2-1/2';
    }
    if (resignedSide != null) {
      return resignedSide == Side.white ? '0-1' : '1-0';
    }
    if (timeoutWinner != null) {
      return timeoutWinner == Side.white ? '1-0' : '0-1';
    }
    final out = position.outcome;
    if (out == null) return '*';
    if (out.winner == Side.white) return '1-0';
    if (out.winner == Side.black) return '0-1';
    return '1/2-1/2';
  }

  PlayState copyWith({
    Position? position,
    List<PlayedMoveRecord>? history,
    int? viewPly,
    Side? playerSide,
    Side? orientation,
    BotLevel? botLevel,
    bool? isLocalTwoPlayer,
    TimeControlOption? timeControl,
    int? whiteRemainingMs,
    int? blackRemainingMs,
    GameVariant? variant,
    int? chess960Position,
    bool clearChess960Pos = false,
    String? initialFen,
    ValidMoves? displayedValidMoves,
    bool? isEngineThinking,
    Move? hintMove,
    bool clearHint = false,
    EngineEvaluation? evaluation,
    Side? resignedSide,
    bool clearResigned = false,
    Side? timeoutWinner,
    bool clearTimeout = false,
    bool? isDrawAgreed,
    String? ruleDrawReason,
    bool clearRuleDraw = false,
    bool? gameSaved,
    String? gameId,
    LiveCoachFeedback? coachFeedback,
    bool clearCoach = false,
    GameReviewReport? instantReport,
    bool clearInstantReport = false,
  }) => PlayState(
    position: position ?? this.position,
    history: history ?? this.history,
    viewPly: viewPly ?? this.viewPly,
    playerSide: playerSide ?? this.playerSide,
    orientation: orientation ?? this.orientation,
    botLevel: botLevel ?? this.botLevel,
    isLocalTwoPlayer: isLocalTwoPlayer ?? this.isLocalTwoPlayer,
    timeControl: timeControl ?? this.timeControl,
    whiteRemainingMs: whiteRemainingMs ?? this.whiteRemainingMs,
    blackRemainingMs: blackRemainingMs ?? this.blackRemainingMs,
    variant: variant ?? this.variant,
    chess960Position: clearChess960Pos ? null : (chess960Position ?? this.chess960Position),
    initialFen: initialFen ?? this.initialFen,
    displayedValidMoves: displayedValidMoves ?? this.displayedValidMoves,
    isEngineThinking: isEngineThinking ?? this.isEngineThinking,
    hintMove: clearHint ? null : (hintMove ?? this.hintMove),
    evaluation: evaluation ?? this.evaluation,
    resignedSide: clearResigned ? null : (resignedSide ?? this.resignedSide),
    timeoutWinner: clearTimeout ? null : (timeoutWinner ?? this.timeoutWinner),
    isDrawAgreed: isDrawAgreed ?? this.isDrawAgreed,
    ruleDrawReason:
        clearRuleDraw ? null : (ruleDrawReason ?? this.ruleDrawReason),
    gameSaved: gameSaved ?? this.gameSaved,
    gameId: gameId ?? this.gameId,
    coachFeedback: clearCoach ? null : (coachFeedback ?? this.coachFeedback),
    instantReport:
        clearInstantReport ? null : (instantReport ?? this.instantReport),
  );
}

class PlayController extends Notifier<PlayState> {
  Timer? _clockTimer;
  final Stopwatch _turnStopwatch = Stopwatch();
  final List<({int whiteMs, int blackMs})> _clockSnapshots = [];
  final List<PlyEvalSnapshot> _plySnapshots = [];
  final Map<int, Duration> _plyThinkTimes = <int, Duration>{};
  ShadowProfile? _cachedShadowProfile;
  int _lastTurnElapsedMs = 0;
  int _sessionToken = 0;
  bool _disposed = false;
  Move? _queuedPremove;

  /// Picks the bot whose Elo rating is closest to [playerElo].
  static BotLevel closestBotForElo(int playerElo) {
    var best = kBotLevels[2];
    var bestDiff = (best.elo - playerElo).abs();
    for (final bot in kBotLevels) {
      final diff = (bot.elo - playerElo).abs();
      if (diff < bestDiff) {
        best = bot;
        bestDiff = diff;
      }
    }
    return best;
  }

  /// Picks a friendly, level-appropriate bot for initial play.
  /// Uncalibrated learners start against a calm beginner-friendly bot (~850),
  /// and calibrated learners never auto-start against the 2850 max engine.
  static BotLevel defaultBotForStats(UserStats stats) {
    if (stats.placementEstimatedElo == null && stats.puzzlesSolvedIds.isEmpty) {
      return kBotLevels[1]; // Sara (Casual), Elo 850
    }
    return closestBotForElo(stats.effectiveElo.clamp(600, 2200));
  }

  @override
  PlayState build() {
    _disposed = false;
    _clockSnapshots.clear();
    _plySnapshots.clear();
    ref.onDispose(() {
      _disposed = true;
      _sessionToken++;
      _clockTimer?.cancel();
      _turnStopwatch.stop();
    });
    final stats = ref.read(userStatsProvider);
    return _createFreshState(
      playerSide: Side.white,
      botLevel: defaultBotForStats(stats),
      isLocalTwoPlayer: false,
      timeControl: TimeControlOption.unlimited,
    );
  }

  PlayState _createFreshState({
    required Side playerSide,
    required BotLevel botLevel,
    required bool isLocalTwoPlayer,
    required TimeControlOption timeControl,
    GameVariant variant = GameVariant.standard,
    int? chess960Position,
  }) {
    final initMs = timeControl.initialSeconds * 1000;
    final resolvedSp = variant == GameVariant.chess960
        ? (chess960Position ?? Chess960.randomNumber()) % 960
        : null;
    final startPos = resolvedSp != null
        ? Chess960.positionForNumber(resolvedSp)
        : Chess.initial;
    return PlayState(
      position: startPos,
      history: const [],
      viewPly: 0,
      playerSide: playerSide,
      orientation: isLocalTwoPlayer ? Side.white : playerSide,
      botLevel: botLevel,
      isLocalTwoPlayer: isLocalTwoPlayer,
      timeControl: timeControl,
      variant: variant,
      chess960Position: resolvedSp,
      initialFen: startPos.fen,
      whiteRemainingMs: initMs,
      blackRemainingMs: initMs,
      displayedValidMoves: makeLegalMoves(startPos),
      evaluation: const EngineEvaluation(centipawns: 20, depth: 0),
      gameId: 'game_${DateTime.now().millisecondsSinceEpoch}',
    );
  }

  void startNewGame({
    Side? playerSide,
    bool randomSide = false,
    BotLevel? botLevel,
    bool? isLocalTwoPlayer,
    TimeControlOption? timeControl,
    GameVariant? variant,
    int? chess960Position,
  }) {
    _sessionToken++;
    _queuedPremove = null;
    _clockSnapshots.clear();
    _plySnapshots.clear();
    _plyThinkTimes.clear();
    _cachedShadowProfile = null;
    _clockTimer?.cancel();
    _turnStopwatch
      ..reset()
      ..stop();
    _lastTurnElapsedMs = 0;
    final chosenSide = randomSide
        ? (math.Random().nextBool() ? Side.white : Side.black)
        : (playerSide ?? state.playerSide);
    final chosenBot = botLevel ?? state.botLevel;
    final twoPlayer = isLocalTwoPlayer ?? state.isLocalTwoPlayer;
    final tc = timeControl ?? state.timeControl;
    final chosenVariant = variant ?? state.variant;
    final chosenSp = chosenVariant == GameVariant.chess960
        ? (chess960Position ?? Chess960.randomNumber()) % 960
        : null;

    state = _createFreshState(
      playerSide: chosenSide,
      botLevel: chosenBot,
      isLocalTwoPlayer: twoPlayer,
      timeControl: tc,
      variant: chosenVariant,
      chess960Position: chosenSp,
    );
    ref.read(playClockProvider.notifier).reset(
          initialMs: tc.initialSeconds * 1000,
          isUnlimited: tc == TimeControlOption.unlimited,
        );
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    sound.play(
      ChessSoundType.gameStart,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    unawaited(
      sound.playVoiceClip(
        chosenVariant == GameVariant.chess960 ? 'chess960_start' : 'game_start',
        isArabic: settings.isArabic,
        voiceEnabled: settings.voiceCoachEnabled,
      ),
    );

    _startClockIfNeeded();

    if (!twoPlayer && state.position.turn != chosenSide) {
      _requestEngineMove();
    }
  }

  void _startClockIfNeeded() {
    _clockTimer?.cancel();
    if (state.isGameOver) {
      _turnStopwatch.stop();
      return;
    }
    _turnStopwatch
      ..reset()
      ..start();
    _lastTurnElapsedMs = 0;
    if (state.timeControl == TimeControlOption.unlimited) {
      return;
    }
    _clockTimer =
        Timer.periodic(const Duration(milliseconds: 250), (_) => _tickClock());
  }

  void _tickClock() {
    if (state.isGameOver || state.history.isEmpty) {
      _turnStopwatch
        ..reset()
        ..stop();
      _lastTurnElapsedMs = 0;
      return;
    }
    if (!_turnStopwatch.isRunning) {
      _turnStopwatch.start();
    }
    final nowElapsed = _turnStopwatch.elapsedMilliseconds;
    final deltaMs = nowElapsed - _lastTurnElapsedMs;
    if (deltaMs <= 0) return;
    _lastTurnElapsedMs = nowElapsed;

    final clock = ref.read(playClockProvider);
    if (state.position.turn == Side.white) {
      final prev = clock.whiteRemainingMs;
      final next = (prev - deltaMs).clamp(0, 86400000);
      ref.read(playClockProvider.notifier).setTimes(
            whiteMs: next,
            blackMs: clock.blackRemainingMs,
          );
      if (prev > 15000 && next <= 15000) {
        final settings = ref.read(settingsProvider);
        final sound = ref.read(soundServiceProvider);
        sound.play(
          ChessSoundType.lowTime,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
        unawaited(
          sound.playVoiceClip(
            'low_time',
            isArabic: settings.isArabic,
            voiceEnabled: settings.voiceCoachEnabled,
          ),
        );
      }
      if (next == 0) _onFlagFall(Side.white);
    } else {
      final prev = clock.blackRemainingMs;
      final next = (prev - deltaMs).clamp(0, 86400000);
      ref.read(playClockProvider.notifier).setTimes(
            whiteMs: clock.whiteRemainingMs,
            blackMs: next,
          );
      if (prev > 15000 && next <= 15000) {
        final settings = ref.read(settingsProvider);
        final sound = ref.read(soundServiceProvider);
        sound.play(
          ChessSoundType.lowTime,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
        unawaited(
          sound.playVoiceClip(
            'low_time',
            isArabic: settings.isArabic,
            voiceEnabled: settings.voiceCoachEnabled,
          ),
        );
      }
      if (next == 0) _onFlagFall(Side.black);
    }
  }

  /// Winner when [flagged] runs out of time on [pos], or `null` for a draw
  /// because the opponent has no mating material left.
  @visibleForTesting
  static Side? flagGameWinner(Position pos, Side flagged) =>
      pos.hasInsufficientMaterial(flagged.opposite) ? null : flagged.opposite;

  /// [flagged] ran out of time. FIDE 6.9: the game is drawn (not lost) when
  /// the opponent cannot checkmate by any series of legal moves — approximated
  /// by dartchess' insufficient-material test for the would-be winner.
  void _onFlagFall(Side flagged) {
    _clockTimer?.cancel();
    _turnStopwatch.stop();
    final winner = flagGameWinner(state.position, flagged);
    final drawn = winner == null;
    state = state.copyWith(
      whiteRemainingMs: flagged == Side.white ? 0 : null,
      blackRemainingMs: flagged == Side.black ? 0 : null,
      timeoutWinner: winner,
      ruleDrawReason: drawn ? 'timeoutVsInsufficient' : null,
    );
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    final endSound = drawn
        ? ChessSoundType.gameDraw
        : (state.isLocalTwoPlayer || winner == state.playerSide
            ? ChessSoundType.gameWin
            : ChessSoundType.gameLoss);
    sound.play(
      endSound,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    _onGameCompleted();
  }

  void setPremove(Move? move) {
    if (state.isGameOver || state.isLocalTwoPlayer) {
      _queuedPremove = null;
      return;
    }
    final isNew = move != null && move != _queuedPremove;
    _queuedPremove = move;
    if (isNew) {
      final settings = ref.read(settingsProvider);
      ref.read(soundServiceProvider).play(
            ChessSoundType.premove,
            soundEnabled: settings.soundEnabled,
            hapticsEnabled: settings.hapticsEnabled,
          );
    }
  }

  String? _lastLiveEvalFen;

  void toggleShowWhyArrow() {
    final fb = state.coachFeedback;
    if (fb == null) return;
    final turningOn = !fb.showWhyArrow;
    state = state.copyWith(
      coachFeedback: fb.copyWith(showWhyArrow: turningOn),
    );
    if (turningOn) {
      jumpToPly(math.max(0, fb.ply - 1));
    } else if (!state.isViewingLive) {
      jumpToPly(state.history.length);
    }
  }

  Future<void> onUserMove(Move move) async {
    if (state.isGameOver || state.isEngineThinking || !state.isViewingLive) {
      return;
    }
    if (!state.isLocalTwoPlayer && state.position.turn != state.playerSide) {
      return;
    }
    if (!state.position.isLegal(move)) return;

    final token = _sessionToken;
    final fenBefore = state.position.fen;
    // Do NOT reuse `state.evaluation` as the "before" score: it is only
    // refreshed when the eval bar is visible (otherwise it is a stale
    // placeholder) and `requestHint` can overwrite it with the evaluation of a
    // past ply. The coach therefore always evaluates `fenBefore` itself
    // (`evalBefore: null` below).
    final moverSide = state.position.turn;

    await _applyMove(move);
    if (_disposed || token != _sessionToken) return;
    final userEndedGame = state.isGameOver;

    final playedRecord = state.history.isNotEmpty ? state.history.last : null;
    final runCoachAfter =
        playedRecord != null && ref.read(settingsProvider).isCoachingMode;

    // 1. Run bot reply FIRST without contending with Coach evaluations on Stockfish!
    if (!state.isGameOver &&
        !state.isLocalTwoPlayer &&
        state.position.turn != state.playerSide) {
      await _requestEngineMove();
      if (_disposed || token != _sessionToken) return;
    } else if (!state.isGameOver) {
      _refreshLiveEvaluation();
    }

    // 2. Silently capture a low-priority eval snapshot for instant 0ms review.
    if (!state.isLocalTwoPlayer && playedRecord != null && !isFlutterTestEnv) {
      unawaited(
        _recordSilentSnapshot(
          ply: playedRecord.ply,
          fenBefore: fenBefore,
          fenAfter: playedRecord.fenAfter,
          token: token,
        ),
      );
    }

    // 3. Run lightweight Coach move evaluation AFTER the bot settles — even if
    //    the bot's reply ended the game (so game-losing blunders still get coached).
    if (runCoachAfter && !userEndedGame) {
      unawaited(
        _evaluateUserMoveForCoach(
          fenBefore: fenBefore,
          fenAfter: playedRecord.fenAfter,
          playedUci: playedRecord.uci,
          playedSan: playedRecord.san,
          ply: playedRecord.ply,
          moverSide: moverSide,
          evalBefore: null,
        ),
      );
    }

    // 3. Execute any queued premove once the opponent has replied cleanly.
    final premove = _queuedPremove;
    if (premove != null &&
        !state.isGameOver &&
        !state.isEngineThinking &&
        !state.isLocalTwoPlayer &&
        state.position.turn == state.playerSide) {
      _queuedPremove = null;
      if (state.position.isLegal(premove)) {
        unawaited(onUserMove(premove));
      }
    }
  }

  Future<void> _evaluateUserMoveForCoach({
    required String fenBefore,
    required String fenAfter,
    required String playedUci,
    required String playedSan,
    required int ply,
    required Side moverSide,
    required EngineEvaluation? evalBefore,
  }) async {
    final token = _sessionToken;
    try {
      final engine = ref.read(chessEngineProvider);
      final initDepth = engine.isNativeStockfish ? 11 : 4;
      final initTimeMs = engine.isNativeStockfish ? 280 : 220;
      var before = evalBefore ??
          await engine.evaluate(
            fenBefore,
            depth: initDepth,
            moveTimeMs: initTimeMs,
            isChess960: state.isChess960,
          );
      var after = await engine.evaluate(
        fenAfter,
        depth: initDepth,
        moveTimeMs: initTimeMs,
        isChess960: state.isChess960,
      );
      if (token != _sessionToken) return;

      var beforeCp = before.effectiveCentipawns();
      var afterCp = after.effectiveCentipawns();
      var cpLoss = moverSide == Side.white
          ? math.max(0, beforeCp - afterCp)
          : math.max(0, afterCp - beforeCp);
      var beforeWin = before.whiteWinProbability();
      var afterWin = after.whiteWinProbability();
      var winDrop = moverSide == Side.white
          ? math.max(0.0, beforeWin - afterWin)
          : math.max(0.0, afterWin - beforeWin);

      // Re-verify potential mistakes/blunders at higher depth so horizon noise
      // never causes false Live Coach warnings on sound tactical moves.
      if (engine.isNativeStockfish && (cpLoss >= 80 || winDrop >= 0.08)) {
        before = await engine.evaluate(
          fenBefore,
          depth: 13,
          moveTimeMs: 360,
          isChess960: state.isChess960,
        );
        after = await engine.evaluate(
          fenAfter,
          depth: 13,
          moveTimeMs: 360,
          isChess960: state.isChess960,
        );
        if (token != _sessionToken) return;
        beforeCp = before.effectiveCentipawns();
        afterCp = after.effectiveCentipawns();
        cpLoss = moverSide == Side.white
            ? math.max(0, beforeCp - afterCp)
            : math.max(0, afterCp - beforeCp);
        beforeWin = before.whiteWinProbability();
        afterWin = after.whiteWinProbability();
        winDrop = moverSide == Side.white
            ? math.max(0.0, beforeWin - afterWin)
            : math.max(0.0, afterWin - beforeWin);
      }

      final shallowEval =
          math.min(before.depth, after.depth) < 6 &&
          before.mateIn == null &&
          after.mateIn == null;

      final rust = ChessMindRustBridge.instance.analyzeMove(
        fenBefore: fenBefore,
        moveUci: playedUci,
        bestMoveUci: before.bestMoveUci ?? '',
        evalBeforeCp: before.centipawns,
        mateBefore: before.mateIn,
        evalAfterCp: after.centipawns,
        mateAfter: after.mateIn,
        isBook: ply <= 6 && cpLoss <= 25,
      );

      final rawClassification = rust?.classification ??
          (ply <= 6 && cpLoss <= 25
              ? 'book'
              : (cpLoss <= 15 || winDrop < 0.015
                  ? 'best'
                  : (cpLoss <= 45 || winDrop < 0.055
                      ? 'good'
                      : (winDrop < 0.115
                          ? 'inaccuracy'
                          : (winDrop < 0.21 ? 'mistake' : 'blunder')))));
      // Guard against pre-rebuild native libs classifying checkmate as "great",
      // and prevent shallow/same-outcome (+9 -> +6.5) positions from being
      // flagged as mistakes or blunders in Live Coach.
      var classification = rawClassification;
      if (classification == 'great') {
        try {
          final posAfter = Chess.fromSetup(Setup.parseFen(fenAfter));
          if (posAfter.isCheckmate) classification = 'best';
        } catch (_) {}
      }
      if ((classification == 'mistake' || classification == 'blunder') &&
          (winDrop < 0.08 || shallowEval)) {
        classification = winDrop < 0.04 ? 'good' : 'inaccuracy';
      }
      final motif = rust?.primaryMotif ?? 'positional';
      final posBefore = Chess.fromSetup(Setup.parseFen(fenBefore));
      String? bestSan;
      final bestUciRaw = before.bestMoveUci ?? '';
      if (bestUciRaw.isNotEmpty) {
        final parsedBest = Move.parse(bestUciRaw);
        if (parsedBest != null) {
          final normBest = parsedBest is NormalMove
              ? posBefore.normalizeMove(parsedBest)
              : parsedBest;
          if (posBefore.isLegal(normBest)) {
            bestSan = posBefore.makeSan(normBest).$2;
          }
        }
      }

      String cleanHeadline(String raw) => raw
          .replaceAll(RegExp(r'\s*\((?:\?\?|\?\!|\?|!!|!|★|✓|Book)\)'), '')
          .replaceAll('تكتيك السيخ القاتل!', 'اختراق خطي قوي')
          .replaceAll('Deadly Skewer!', 'Strong Skewer')
          .replaceAll('نقلة نظرية', 'نقلة افتتاحية')
          .trim();

      String cleanReason(String raw) {
        var s = raw;
        if (bestUciRaw.isNotEmpty && bestSan != null && bestSan.isNotEmpty) {
          s = s.replaceAll(bestUciRaw, bestSan);
        }
        return s
            .replaceAll('(أرني لماذا)', '«اعرض السبب»')
            .replaceAll('أرني لماذا', 'اعرض السبب')
            .trim();
      }

      final fallback = cpLoss <= 20
          ? CoachPhrases.liveAccurate(playedSan)
          : CoachPhrases.liveLostSome(playedSan);
      final useRustAr = rust != null && rust.reasonAr.isNotEmpty;
      final msgAr = useRustAr
          ? '${cleanHeadline(rust.headlineAr)} — ${cleanReason(rust.reasonAr)}'
          : fallback.fusha;
      final msgEgy = useRustAr
          ? cleanReason(rust.reasonAr)
              .replaceAll('الرخ', 'الطابية')
              .replaceAll('البيدق', 'العسكري')
          : fallback.egy;
      final msgEn = rust != null && rust.reasonEn.isNotEmpty
          ? '${cleanHeadline(rust.headlineEn)} — ${cleanReason(rust.reasonEn)}'
          : fallback.en;
      final voiceClip = rust?.voiceClipKey ?? classification;

      final isPromotion = ply >= 1 &&
          ply <= state.history.length &&
          state.history[ply - 1].move is NormalMove &&
          (state.history[ply - 1].move as NormalMove).promotion != null;
      final effectiveClip = isPromotion && voiceClip == 'good'
          ? 'promotion'
          : voiceClip;

      if (token != _sessionToken || state.history.length > ply + 1) return;
      final shouldUpdateEval = state.history.length == ply;
      if (shouldUpdateEval) _lastLiveEvalFen = fenAfter;
      state = state.copyWith(
        evaluation: shouldUpdateEval ? after : state.evaluation,
        coachFeedback: LiveCoachFeedback(
          ply: ply,
          playedSan: playedSan,
          classification: classification,
          motif: motif,
          messageAr: msgAr,
          messageEn: msgEn,
          messageEgy: msgEgy,
          voiceClip: voiceClip,
          centipawnLoss: cpLoss,
          bestMoveUci: !isSameMove(
                posBefore,
                before.bestMoveUci,
                playedUci,
                isChess960: state.isChess960,
              )
              ? before.bestMoveUci
              : null,
          showWhyArrow: false,
        ),
      );

      // Play crisp human-like neural Voice Coach clip for move events & tactics
      final settings = ref.read(settingsProvider);
      final recordedThink = _plyThinkTimes[ply];
      if (recordedThink != null) {
        final isErr = classification == 'blunder' ||
            classification == 'mistake' ||
            classification == 'inaccuracy';
        ref.read(impulseSessionProvider.notifier).recordMove(
              thinkTime: recordedThink,
              wasMistake: isErr,
              smartBrakeEnabled: settings.smartBrakeEnabled,
            );
      }
      if (settings.voiceCoachEnabled &&
          ChessSoundService.bundledVoiceClips.contains(effectiveClip)) {
        unawaited(
          ref.read(soundServiceProvider).playVoiceClip(
                effectiveClip,
                isArabic: settings.isArabic,
                voiceEnabled: settings.voiceCoachEnabled,
              ),
        );
      }
    } catch (_) {}
  }

  Future<void> _applyMove(Move move) async {
    final prevPos = state.position;
    final normalized = move is NormalMove
        ? prevPos.normalizeMove(move)
        : move;
    final isCastle = normalized is NormalMove &&
        prevPos.board.roleAt(normalized.from) == Role.king &&
        ((normalized.from.file.value - normalized.to.file.value).abs() > 1 ||
            (prevPos.board.pieceAt(normalized.to)?.role == Role.rook &&
                prevPos.board.pieceAt(normalized.to)?.color == prevPos.turn));
    final isEnPassant = !isCastle &&
        normalized is NormalMove &&
        prevPos.board.roleAt(normalized.from) == Role.pawn &&
        normalized.from.file != normalized.to.file &&
        prevPos.board.pieceAt(normalized.to) == null;
    final isCapture = isEnPassant ||
        (!isCastle &&
            normalized is NormalMove &&
            prevPos.board.pieceAt(normalized.to) != null);

    final (nextPos, san) = prevPos.makeSan(normalized);

    if (prevPos.turn == state.playerSide) {
      _plyThinkTimes[state.history.length + 1] =
          Duration(milliseconds: _turnStopwatch.elapsedMilliseconds);
    }

    _turnStopwatch
      ..reset()
      ..start();
    _lastTurnElapsedMs = 0;

    // Apply time increment to the side that just moved.
    final clock = ref.read(playClockProvider);
    var wMs = clock.isUnlimited ? state.whiteRemainingMs : clock.whiteRemainingMs;
    var bMs = clock.isUnlimited ? state.blackRemainingMs : clock.blackRemainingMs;
    _clockSnapshots.add((whiteMs: wMs, blackMs: bMs));
    final incMs = state.timeControl.incrementSeconds * 1000;
    if (state.timeControl != TimeControlOption.unlimited && incMs > 0) {
      if (prevPos.turn == Side.white) {
        wMs += incMs;
      } else {
        bMs += incMs;
      }
      ref.read(playClockProvider.notifier).setTimes(whiteMs: wMs, blackMs: bMs);
    }

    final record = PlayedMoveRecord(
      san: san,
      uci: normalized.uci,
      fenAfter: nextPos.fen,
      move: normalized,
      ply: state.history.length + 1,
    );

    final nextHistory = [...state.history, record];
    final ruleDraw = _detectRuleDraw(nextPos, nextHistory);
    state = state.copyWith(
      position: nextPos,
      history: nextHistory,
      viewPly: nextHistory.length,
      displayedValidMoves: makeLegalMoves(nextPos),
      whiteRemainingMs: wMs,
      blackRemainingMs: bMs,
      ruleDrawReason: ruleDraw,
      clearRuleDraw: ruleDraw == null,
      clearHint: true,
    );

    _playSoundForMove(
      nextPos: nextPos,
      isCapture: isCapture,
      isCastle: isCastle,
      isRuleDraw: ruleDraw != null,
    );

    if (nextPos.isGameOver || ruleDraw != null) {
      _clockTimer?.cancel();
      _turnStopwatch.stop();
      _onGameCompleted();
    }
  }

  static String _repetitionKey(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.length >= 4) {
      return '${parts[0]} ${parts[1]} ${parts[2]} ${parts[3]}';
    }
    return fen.trim();
  }

  String? _detectRuleDraw(Position nextPos, List<PlayedMoveRecord> nextHistory) {
    if (nextPos.isGameOver) return null;
    if (nextPos.halfmoves >= 100) return 'fiftyMove';
    final currentKey = _repetitionKey(nextPos.fen);
    var count = _repetitionKey(state.initialFen) == currentKey ? 1 : 0;
    for (final rec in nextHistory) {
      if (_repetitionKey(rec.fenAfter) == currentKey) {
        count++;
        if (count >= 3) return 'threefold';
      }
    }
    return null;
  }

  void _playSoundForMove({
    required Position nextPos,
    required bool isCapture,
    required bool isCastle,
    bool isRuleDraw = false,
  }) {
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    if (nextPos.isGameOver || isRuleDraw) {
      final winner = isRuleDraw ? null : nextPos.outcome?.winner;
      final endSound = winner == null
          ? ChessSoundType.gameDraw
          : (state.isLocalTwoPlayer || winner == state.playerSide
                ? ChessSoundType.gameWin
                : ChessSoundType.gameLoss);
      sound.play(
        endSound,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      final endVoice = nextPos.isCheckmate
          ? 'checkmate'
          : (nextPos.isStalemate
              ? 'stalemate'
              : (winner == null
                  ? 'draw'
                  : (state.isLocalTwoPlayer || winner == state.playerSide
                      ? 'win'
                      : 'loss')));
      unawaited(
        sound.playVoiceClip(
          endVoice,
          isArabic: settings.isArabic,
          voiceEnabled: settings.voiceCoachEnabled,
        ),
      );
    } else if (nextPos.isCheck) {
      sound.play(
        ChessSoundType.check,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      if (!settings.isCoachingMode) {
        unawaited(
          sound.playVoiceClip(
            'check',
            isArabic: settings.isArabic,
            voiceEnabled: settings.voiceCoachEnabled,
          ),
        );
      }
    } else if (isCastle) {
      sound.play(
        ChessSoundType.castle,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      if (!settings.isCoachingMode) {
        unawaited(
          sound.playVoiceClip(
            'castle',
            isArabic: settings.isArabic,
            voiceEnabled: settings.voiceCoachEnabled,
          ),
        );
      }
    } else if (isCapture) {
      sound.play(
        ChessSoundType.capture,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
    } else {
      sound.play(
        ChessSoundType.move,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
    }
  }

  Future<void> _requestEngineMove() async {
    final token = _sessionToken;
    state = state.copyWith(isEngineThinking: true);

    try {
      Move? chosenMove;
      if (state.botLevel.id == kShadowSelfBot.id && !state.isChess960) {
        final stats = ref.read(userStatsProvider);
        final settings = ref.read(settingsProvider);
        final repertoire = ref.read(openingsControllerProvider).repertoireLines;
        final profile = _cachedShadowProfile ??= ShadowSelfBotService.buildProfile(
          savedGames: stats.savedGames,
          repertoire: repertoire,
          fallbackElo: stats.effectiveElo,
          lichessUser: settings.lichessUsername,
          chessComUser: settings.chessComUsername,
        );
        try {
          final uci = await ShadowSelfBotService.chooseShadowMove(
            pos: state.position,
            profile: profile,
            engine: ref.read(chessEngineProvider),
          ).timeout(
            Duration(milliseconds: state.botLevel.moveTimeMs * 3 + 12000),
          );
          if (uci != null) {
            final parsed = Move.parse(uci);
            if (parsed != null && state.position.isLegal(parsed)) {
              chosenMove = parsed;
            }
          }
        } catch (_) {
          chosenMove = null;
        }
        if (token != _sessionToken) return;
        chosenMove ??= emergencyBotMove(state.position);
      } else {
        final bookPlyLimit = state.botLevel.elo <= 700
            ? 2
            : (state.botLevel.elo < 1000
                ? 4
                : (state.botLevel.elo < 1350 ? 8 : 14));
        if (!state.isChess960 && state.history.length < bookPlyLimit) {
          chosenMove = await _pickHumanBookMove(
            state.position,
            state.history,
            state.botLevel,
          );
        }

        if (chosenMove == null) {
          try {
            chosenMove = await _pickEngineMove().timeout(
              Duration(milliseconds: state.botLevel.moveTimeMs * 3 + 12000),
            );
          } catch (_) {
            // Engine crashed / hung / returned garbage: never freeze the game.
            chosenMove = null;
          }
          if (token != _sessionToken) return;
          chosenMove ??= emergencyBotMove(state.position);
        }
      }

      if (token != _sessionToken || state.isGameOver) {
        if (token == _sessionToken) {
          state = state.copyWith(isEngineThinking: false);
        }
        return;
      }

      if (chosenMove != null && state.position.isLegal(chosenMove)) {
        await _applyMove(chosenMove);
      }
    } finally {
      if (token == _sessionToken) {
        state = state.copyWith(isEngineThinking: false);
        if (!state.isGameOver) {
          _refreshLiveEvaluation();
        }
      }
    }
  }

  /// Last-resort bot move used when the engine fails: mate-in-one, else the
  /// most valuable capture, else a deterministic quiet move. Promotions always
  /// pick a queen.
  @visibleForTesting
  static Move? emergencyBotMove(Position pos) {
    if (pos.isGameOver) return null;
    const value = {
      Role.pawn: 1,
      Role.knight: 3,
      Role.bishop: 3,
      Role.rook: 5,
      Role.queen: 9,
      Role.king: 0,
    };
    Move? best;
    var bestScore = -1 << 30;
    for (final entry in pos.legalMoves.entries) {
      final from = entry.key;
      final role = pos.board.roleAt(from);
      for (final to in entry.value.squares) {
        final promo = role == Role.pawn && (to.rank == Rank.first || to.rank == Rank.eighth);
        final Move mv = NormalMove(from: from, to: to, promotion: promo ? Role.queen : null);
        if (!pos.isLegal(mv)) continue;
        final after = pos.playUnchecked(mv);
        if (after.isCheckmate) return mv;
        final victim = pos.board.pieceAt(to);
        var score = 0;
        if (victim != null && victim.color != pos.turn) {
          score += value[victim.role]! * 10 - (value[role] ?? 0);
        }
        if (promo) score += 80;
        if (after.isStalemate) score -= 500;
        if (score > bestScore) {
          bestScore = score;
          best = mv;
        }
      }
    }
    return best;
  }

  Future<Move?> _pickEngineMove() async {
    final pos = state.position;
    final engine = ref.read(chessEngineProvider);
    final clock = ref.read(playClockProvider);
    final botSide = state.playerSide.opposite;
    final botMs =
        botSide == Side.white ? clock.whiteRemainingMs : clock.blackRemainingMs;
    final isTimeTrouble = !clock.isUnlimited && botMs < 30000;

    String? selectedUci;
    if (state.botLevel.elo >= 1320) {
      selectedUci = await engine.chooseBotMove(
        pos.fen,
        state.botLevel,
        isChess960: state.isChess960,
      );
    }
    if (legalEngineMove(pos, selectedUci) == null) {
      final multiPvLines = await engine.evaluateMultiPv(
        pos.fen,
        depth: state.botLevel.depth,
        multiPv: state.botLevel.elo < 1320 ? 6 : 4,
        moveTimeMs: state.botLevel.moveTimeMs,
        isChess960: state.isChess960,
      );
      selectedUci = HumanBotMoveSelector.pickMove(
        lines: multiPvLines,
        sideToMove: pos.turn,
        botElo: state.botLevel.elo,
        isTimeTrouble: isTimeTrouble,
      );
      if (legalEngineMove(pos, selectedUci) == null) {
        selectedUci = await engine.chooseBotMove(
          pos.fen,
          state.botLevel,
          isChess960: state.isChess960,
        );
      }
    }
    return legalEngineMove(pos, selectedUci);
  }

  /// Parses an engine UCI move and returns it only when legal on [pos]. A
  /// pawn reaching the last rank without a promotion suffix is promoted to a
  /// queen (dartchess would otherwise leave a pawn on the back rank).
  @visibleForTesting
  static Move? legalEngineMove(Position pos, String? uci) {
    if (uci == null || uci.isEmpty) return null;
    var parsed = Move.parse(uci.trim());
    if (parsed == null) return null;
    if (parsed is NormalMove &&
        parsed.promotion == null &&
        pos.board.roleAt(parsed.from) == Role.pawn &&
        (parsed.to.rank == Rank.first || parsed.to.rank == Rank.eighth)) {
      parsed = parsed.withPromotion(Role.queen);
    }
    return pos.isLegal(parsed) ? parsed : null;
  }

  Future<Move?> _pickHumanBookMove(
    Position pos,
    List<PlayedMoveRecord> history,
    BotLevel bot,
  ) async {
    final binaryStats = await BinaryOpeningBook.instance.lookupByFen(pos.fen);
    if (binaryStats != null && binaryStats.moves.isNotEmpty) {
      final band = bot.elo < 1400
          ? OpeningRatingBand.under1400
          : (bot.elo < 1900
              ? OpeningRatingBand.elo1400to1900
              : OpeningRatingBand.plus1900);
      final picked = _sampleWeightedMove(
        pos,
        binaryStats.forBand(band).moves,
        bot.elo,
      );
      if (picked != null) return picked;
    }

    final db =
        ref.read(openingStatsDatabaseProvider).value ??
        OpeningStatsDatabase.starterFallback;
    final rawStats = db.statsForPrefix(history.map((m) => m.uci).toList());
    if (rawStats == null || rawStats.moves.isEmpty) return null;
    final band = bot.elo < 1400
        ? OpeningRatingBand.under1400
        : (bot.elo < 1900
            ? OpeningRatingBand.elo1400to1900
            : OpeningRatingBand.plus1900);
    return _sampleWeightedMove(pos, rawStats.forBand(band).moves, bot.elo);
  }

  Move? _sampleWeightedMove(
    Position pos,
    List<OpeningMoveStat> statsMoves,
    int botElo,
  ) {
    final exponent = botElo >= 1350 ? 1.4 : 0.65;
    final candidates = <({Move move, double weight})>[];
    var totalLegalGames = 0;
    var totalWeight = 0.0;

    for (final stat in statsMoves) {
      if (stat.totalGames <= 0) continue;
      final move = Move.parse(stat.uci);
      if (move != null && pos.isLegal(move)) {
        totalLegalGames += stat.totalGames;
        final w = math.pow(stat.totalGames.toDouble(), exponent).toDouble();
        totalWeight += w;
        candidates.add((move: move, weight: w));
      }
    }

    if (candidates.isEmpty || totalLegalGames < 5 || totalWeight <= 0) {
      return null;
    }

    var r = math.Random().nextDouble() * totalWeight;
    for (final candidate in candidates) {
      r -= candidate.weight;
      if (r <= 0) {
        return candidate.move;
      }
    }
    return candidates.last.move;
  }

  Future<void> _refreshLiveEvaluation() async {
    final showEval = ref.read(settingsProvider).showEvalBarInPlay;
    if (!showEval || state.isGameOver) return;
    final token = _sessionToken;
    final fen = state.position.fen;
    try {
      final engine = ref.read(chessEngineProvider);
      final eval = await engine.evaluate(
        fen,
        depth: 8,
        moveTimeMs: 280,
        isChess960: state.isChess960,
      );
      if (token == _sessionToken && state.position.fen == fen) {
        _lastLiveEvalFen = fen;
        state = state.copyWith(evaluation: eval);
      }
    } catch (_) {}
  }

  Future<void> requestHint() async {
    if (state.isGameOver || state.isEngineThinking) return;
    final token = _sessionToken;
    final fen = state.displayedPosition.fen;
    try {
      final engine = ref.read(chessEngineProvider);
      final eval = await engine.evaluate(
        fen,
        depth: 10,
        moveTimeMs: 450,
        isChess960: state.isChess960,
      );
      if (!_disposed &&
          token == _sessionToken &&
          state.displayedPosition.fen == fen &&
          eval.bestMoveUci != null) {
        final m = Move.parse(eval.bestMoveUci!);
        if (m != null) {
          final viewingLive = state.isViewingLive && state.position.fen == fen;
          if (viewingLive) _lastLiveEvalFen = fen;
          state = state.copyWith(
            hintMove: m,
            evaluation: viewingLive ? eval : state.evaluation,
          );
        }
      }
    } catch (_) {}
  }

  void undoMove() {
    if (state.history.isEmpty || state.isEngineThinking) return;
    _sessionToken++;
    _queuedPremove = null;
    var popCount = 1;
    if (!state.isLocalTwoPlayer &&
        state.history.length >= 2 &&
        state.position.turn == state.playerSide) {
      popCount = 2;
    } else if (!state.isLocalTwoPlayer &&
        state.history.length == 1 &&
        state.playerSide == Side.black) {
      return;
    }

    final remaining = state.history.sublist(
      0,
      math.max(0, state.history.length - popCount),
    );
    var restoreW = state.whiteRemainingMs;
    var restoreB = state.blackRemainingMs;
    for (var i = 0; i < popCount && _clockSnapshots.isNotEmpty; i++) {
      final snap = _clockSnapshots.removeLast();
      restoreW = snap.whiteMs;
      restoreB = snap.blackMs;
    }
    if (state.timeControl != TimeControlOption.unlimited) {
      ref.read(playClockProvider.notifier).setTimes(
            whiteMs: restoreW,
            blackMs: restoreB,
          );
    }
    final newPos = remaining.isEmpty
        ? state._startPosition
        : Chess.fromSetup(Setup.parseFen(remaining.last.fenAfter));

    state = state.copyWith(
      position: newPos,
      history: remaining,
      viewPly: remaining.length,
      displayedValidMoves: makeLegalMoves(newPos),
      whiteRemainingMs: restoreW,
      blackRemainingMs: restoreB,
      isDrawAgreed: false,
      gameSaved: false,
      clearHint: true,
      clearCoach: true,
      clearRuleDraw: true,
      clearResigned: true,
      clearTimeout: true,
    );
    _startClockIfNeeded();
    _refreshLiveEvaluation();
  }

  void flipBoard() {
    state = state.copyWith(orientation: state.orientation.opposite);
  }

  void jumpToPly(int ply) {
    final clamped = ply.clamp(0, state.history.length);
    if (clamped == state.viewPly) {
      if (state.hintMove != null) {
        state = state.copyWith(clearHint: true);
      }
      return;
    }
    final displayedPos = clamped <= 0
        ? state._startPosition
        : (clamped >= state.history.length
            ? state.position
            : Chess.fromSetup(Setup.parseFen(state.history[clamped - 1].fenAfter)));
    state = state.copyWith(
      viewPly: clamped,
      displayedValidMoves: makeLegalMoves(displayedPos),
      clearHint: true,
    );
  }

  bool offerDraw() {
    if (state.isGameOver ||
        state.isEngineThinking ||
        state.history.length < 2) {
      return false;
    }

    final agreed = state.isLocalTwoPlayer || _botAcceptsDraw();
    if (!agreed) return false;

    _sessionToken++;
    _queuedPremove = null;
    _clockSnapshots.clear();
    _clockTimer?.cancel();
    _turnStopwatch
      ..reset()
      ..stop();
    _lastTurnElapsedMs = 0;
    state = state.copyWith(isDrawAgreed: true, isEngineThinking: false);
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
      ChessSoundType.gameDraw,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    _onGameCompleted();
    return true;
  }

  bool _botAcceptsDraw() {
    if (state.history.length < 16) return false;
    final b = state.position.board;
    int materialCp(Side s) =>
        b.bySide(s).intersect(b.pawns).size * 100 +
        b.bySide(s).intersect(b.knights).size * 320 +
        b.bySide(s).intersect(b.bishops).size * 330 +
        b.bySide(s).intersect(b.rooks).size * 500 +
        b.bySide(s).intersect(b.queens).size * 900;
    final playerMatLead =
        materialCp(state.playerSide) - materialCp(state.playerSide.opposite);
    if (_lastLiveEvalFen != state.position.fen || state.evaluation == null) {
      return playerMatLead >= -150;
    }
    final evalCp = state.evaluation!.effectiveCentipawns();
    final playerPovCp = state.playerSide == Side.white ? evalCp : -evalCp;
    return playerPovCp >= -75 && playerMatLead >= -250;
  }

  void rematch({bool swapSides = false}) {
    startNewGame(
      playerSide: swapSides ? state.playerSide.opposite : state.playerSide,
      botLevel: state.botLevel,
      isLocalTwoPlayer: state.isLocalTwoPlayer,
      timeControl: state.timeControl,
      variant: state.variant,
    );
  }

  void resign() {
    if (state.isGameOver) return;
    _sessionToken++;
    _queuedPremove = null;
    _clockSnapshots.clear();
    _clockTimer?.cancel();
    _turnStopwatch.stop();
    final loser = state.isLocalTwoPlayer ? state.position.turn : state.playerSide;
    state = state.copyWith(resignedSide: loser, isEngineThinking: false);
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
      state.isLocalTwoPlayer ? ChessSoundType.gameWin : ChessSoundType.gameLoss,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    _onGameCompleted();
  }

  @visibleForTesting
  void recordPlySnapshot(PlyEvalSnapshot snap) {
    _plySnapshots.removeWhere((s) => s.ply == snap.ply);
    _plySnapshots.add(snap);
  }

  Future<void> _recordSilentSnapshot({
    required int ply,
    required String fenBefore,
    required String fenAfter,
    required int token,
  }) async {
    try {
      final engine = ref.read(chessEngineProvider);
      final depth = engine.isNativeStockfish ? 8 : 4;
      final ms = engine.isNativeStockfish ? 110 : 40;
      final lines = await engine.evaluateMultiPvWithPriority(
        fenBefore,
        depth: depth,
        multiPv: 2,
        moveTimeMs: ms,
        isChess960: state.isChess960,
        priority: EnginePriority.background,
      );
      if (_disposed || token != _sessionToken) return;
      final evalBefore = lines.isNotEmpty
          ? EngineEvaluation(
              centipawns: lines.first.centipawns,
              mateIn: lines.first.mateIn,
              bestMoveUci: lines.first.pv.isNotEmpty ? lines.first.pv.first : null,
              pv: lines.first.pv,
              depth: lines.first.depth,
            )
          : await engine.evaluateWithPriority(
              fenBefore,
              depth: depth,
              moveTimeMs: ms,
              isChess960: state.isChess960,
              priority: EnginePriority.background,
            );
      final evalAfter = await engine.evaluateWithPriority(
        fenAfter,
        depth: depth,
        moveTimeMs: ms,
        isChess960: state.isChess960,
        priority: EnginePriority.background,
      );
      if (_disposed || token != _sessionToken) return;
      int? gapCp;
      String? secondUci;
      if (lines.length >= 2) {
        final s1 = lines[0].effectiveCentipawns();
        final s2 = lines[1].effectiveCentipawns();
        gapCp = (s1 - s2).abs();
        secondUci = lines[1].pv.isNotEmpty ? lines[1].pv.first : null;
      }
      recordPlySnapshot(
        PlyEvalSnapshot(
          ply: ply,
          evalBefore: evalBefore,
          evalAfter: evalAfter,
          secondGapCp: gapCp,
          secondUci: secondUci,
        ),
      );
    } catch (_) {}
  }

  void _onGameCompleted() {
    if (state.gameSaved || state.history.isEmpty) return;
    final isAr = ref.read(settingsProvider).isArabic;
    final opponent = state.isLocalTwoPlayer
        ? (isAr ? 'مباراة محلية' : 'Local 2P')
        : state.botLevel.name(isAr);
    final title = state.isLocalTwoPlayer
        ? (isAr ? 'مباراة محلية (لاعبان)' : 'Local 2-Player Game')
        : (isAr ? 'ضد $opponent' : 'vs $opponent');

    final pgn = state.pgnString();
    final saved = SavedGame(
      id: state.gameId,
      title: title,
      white: state.isLocalTwoPlayer || state.playerSide == Side.white
          ? (isAr ? 'أنت' : 'You')
          : opponent,
      black: state.isLocalTwoPlayer || state.playerSide == Side.black
          ? (isAr ? 'أنت' : 'You')
          : opponent,
      result: state._pgnResult(),
      pgn: pgn,
      playedAtIso: DateTime.now().toUtc().toIso8601String(),
      mode: state.isLocalTwoPlayer ? 'local' : 'ai',
      moveCount: state.history.length,
    );
    // Early resignations (< 6 full moves / 12 plies) are saved for review
    // without granting +15 XP or popping a "Daily streak started!" toast.
    final meaningfulGame =
        state.resignedSide == null || state.history.length >= 12;
    ref
        .read(userStatsProvider.notifier)
        .saveGame(saved, countActivity: meaningfulGame);
    state = state.copyWith(gameSaved: true);

    if (!state.isLocalTwoPlayer && meaningfulGame) {
      final resultStr = state._pgnResult();
      final double score = resultStr == '1/2-1/2'
          ? 0.5
          : ((resultStr == '1-0' && state.playerSide == Side.white) ||
                  (resultStr == '0-1' && state.playerSide == Side.black)
              ? 1.0
              : 0.0);
      ref.read(continuousCalibrationServiceProvider).onGameCompleted(
            opponentElo: state.botLevel.elo,
            score: score,
          );
    }

    final token = _sessionToken;
    final snaps = List<PlyEvalSnapshot>.of(_plySnapshots);
    final totalPlies = state.history.length;
    final playerSide = state.playerSide;
    final oppElo = state.botLevel.elo;
    GameReviewService.buildReportFromSnapshots(
      pgn: pgn,
      snapshots: snaps,
      userSide: playerSide,
      opponentRating: state.isLocalTwoPlayer ? null : oppElo,
    ).then((report) {
      if (_disposed || token != _sessionToken || report == null) return;
      if (snaps.length >= totalPlies) {
        ref.read(reviewCacheStoreProvider).put(pgn, report);
      }
      ref.read(closedLoopTrainerServiceProvider).processReviewedGame(
            report: report,
            userSide: playerSide,
          );
      state = state.copyWith(instantReport: report);
    }).ignore();
  }
}

final playControllerProvider = NotifierProvider<PlayController, PlayState>(
  PlayController.new,
);
