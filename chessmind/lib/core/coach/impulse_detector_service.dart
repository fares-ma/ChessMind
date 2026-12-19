import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/review/game_review_service.dart';

enum ErrorCauseKind { impulse, knowledgeGap, mixed }

/// Summary comparing fast/impulsive mistakes (< 2.5s) against deeper
/// knowledge-gap mistakes (>= 8.0s).
class ImpulseInsight {
  const ImpulseInsight({
    required this.totalErrors,
    required this.impulseErrors,
    required this.knowledgeErrors,
    required this.impulseRatio,
    required this.shouldSuggestBrake,
  });

  final int totalErrors;
  final int impulseErrors;
  final int knowledgeErrors;
  final double impulseRatio;
  final bool shouldSuggestBrake;

  ErrorCauseKind get kind {
    if (totalErrors <= 0) return ErrorCauseKind.mixed;
    if (impulseRatio >= 0.6) return ErrorCauseKind.impulse;
    if (knowledgeErrors > 0 && knowledgeErrors >= impulseErrors * 2) {
      return ErrorCauseKind.knowledgeGap;
    }
    return ErrorCauseKind.mixed;
  }

  String summary(bool isArabic) {
    final pct = (impulseRatio * 100).round();
    if (isArabic) {
      return switch (kind) {
        ErrorCauseKind.impulse =>
          'معظم الأخطاء تسرّع ($pct% أقل من 2.5 ث) — تأنَّ قبل النقلة',
        ErrorCauseKind.knowledgeGap =>
          'الأخطاء بسبب فجوة فنية ($knowledgeErrors بعد تفكير ≥ 8 ث)',
        ErrorCauseKind.mixed =>
          'أخطاء مختلطة: $impulseErrors تسرّع · $knowledgeErrors نقص معرفة',
      };
    }
    return switch (kind) {
      ErrorCauseKind.impulse =>
        'Mostly rushed slips ($pct% under 2.5s) — slow down before moving',
      ErrorCauseKind.knowledgeGap =>
        'Mostly knowledge gaps ($knowledgeErrors after ≥ 8s think)',
      ErrorCauseKind.mixed =>
        'Mixed errors: $impulseErrors rushed · $knowledgeErrors knowledge gap',
    };
  }
}

/// Parses PGN `%clk` timestamps and diagnoses rushed vs knowledge-gap errors.
class ImpulseDetectorService {
  const ImpulseDetectorService._();

  static const Duration impulseThreshold = Duration(milliseconds: 2500);
  static const Duration knowledgeThreshold = Duration(seconds: 8);

  static final RegExp _clkRegex =
      RegExp(r'\[%clk\s+(\d+):(\d{1,2})(?::(\d{1,2})(?:\.(\d+))?)?\]');
  static final RegExp _timeControlRegex =
      RegExp(r'\[TimeControl\s+"(\d+)\+(\d+)"\]');

  static Duration? _parseClkToken(RegExpMatch m) {
    final g1 = int.tryParse(m.group(1) ?? '');
    final g2 = int.tryParse(m.group(2) ?? '');
    final g3 = m.group(3) != null ? int.tryParse(m.group(3)!) : null;
    if (g1 == null || g2 == null) return null;

    var totalMs = 0;
    if (g3 != null) {
      totalMs = (g1 * 3600 + g2 * 60 + g3) * 1000;
    } else {
      totalMs = (g1 * 60 + g2) * 1000;
    }
    final fracStr = m.group(4);
    if (fracStr != null && fracStr.isNotEmpty) {
      final frac = double.tryParse('0.$fracStr');
      if (frac != null) {
        totalMs += (frac * 1000).round();
      }
    }
    return Duration(milliseconds: totalMs);
  }

  static String _stripHeadersAndVariations(String pgn) {
    final body = pgn.replaceAll(RegExp(r'^\[[^\]]*\]\s*$', multiLine: true), '');
    final out = StringBuffer();
    var parenDepth = 0;
    var inBrace = false;
    for (var i = 0; i < body.length; i++) {
      final ch = body[i];
      if (ch == '{' && parenDepth == 0) {
        inBrace = true;
        out.write(ch);
      } else if (ch == '}' && parenDepth == 0) {
        inBrace = false;
        out.write(ch);
      } else if (!inBrace && ch == '(') {
        parenDepth++;
      } else if (!inBrace && ch == ')' && parenDepth > 0) {
        parenDepth--;
      } else if (parenDepth == 0) {
        out.write(ch);
      }
    }
    return out.toString();
  }

  /// Parses `[%clk H:MM:SS]` / `[%clk H:MM:SS.d]` annotations from [pgn] and
  /// returns per-ply think durations (index 0 = ply 1, White's first move).
  static List<Duration?> parsePgnThinkTimes(String pgn) {
    if (!pgn.contains('%clk')) return const [];

    final tcMatch = _timeControlRegex.firstMatch(pgn);
    final incrementMs =
        tcMatch != null ? (int.tryParse(tcMatch.group(2) ?? '0') ?? 0) * 1000 : 0;

    final body = _stripHeadersAndVariations(pgn);
    final matches = _clkRegex.allMatches(body).toList();
    if (matches.isEmpty) return const [];

    Duration? prevWhite;
    Duration? prevBlack;
    final thinkTimes = <Duration?>[];

    for (var plyIdx = 0; plyIdx < matches.length; plyIdx++) {
      final curr = _parseClkToken(matches[plyIdx]);
      if (curr == null) {
        thinkTimes.add(null);
        continue;
      }
      final isWhite = plyIdx.isEven;
      final prev = isWhite ? prevWhite : prevBlack;
      if (prev == null) {
        thinkTimes.add(null);
      } else {
        final diffMs = prev.inMilliseconds + incrementMs - curr.inMilliseconds;
        thinkTimes.add(Duration(milliseconds: diffMs < 0 ? 0 : diffMs));
      }
      if (isWhite) {
        prevWhite = curr;
      } else {
        prevBlack = curr;
      }
    }
    return thinkTimes;
  }

  /// Classifies errors in [report] using PGN `%clk` think times.
  static ImpulseInsight analyzeReport(
    GameReviewReport report, {
    required String pgn,
    Side? userSide,
  }) {
    final thinkTimes = parsePgnThinkTimes(pgn);
    if (thinkTimes.isEmpty) {
      return const ImpulseInsight(
        totalErrors: 0,
        impulseErrors: 0,
        knowledgeErrors: 0,
        impulseRatio: 0,
        shouldSuggestBrake: false,
      );
    }

    var totalErrors = 0;
    var impulseErrors = 0;
    var knowledgeErrors = 0;

    for (final m in report.moves) {
      if (userSide != null && m.moverSide != userSide) continue;
      if (!m.isError) continue;
      final idx = m.ply - 1;
      if (idx < 0 || idx >= thinkTimes.length) continue;
      final dt = thinkTimes[idx];
      if (dt == null) continue;
      totalErrors++;
      if (dt < impulseThreshold) {
        impulseErrors++;
      } else if (dt >= knowledgeThreshold) {
        knowledgeErrors++;
      }
    }

    final ratio = totalErrors <= 0 ? 0.0 : impulseErrors / totalErrors;
    return ImpulseInsight(
      totalErrors: totalErrors,
      impulseErrors: impulseErrors,
      knowledgeErrors: knowledgeErrors,
      impulseRatio: ratio,
      shouldSuggestBrake: impulseErrors >= 2 && ratio >= 0.5,
    );
  }
}

class ImpulseSessionState {
  const ImpulseSessionState({
    this.samples = 0,
    this.impulseErrors = 0,
    this.knowledgeErrors = 0,
    this.consecutiveImpulseErrors = 0,
    this.brakeActiveUntil,
  });

  final int samples;
  final int impulseErrors;
  final int knowledgeErrors;
  final int consecutiveImpulseErrors;
  final DateTime? brakeActiveUntil;

  int get totalErrors => impulseErrors + knowledgeErrors;
  double get impulseRatio =>
      totalErrors <= 0 ? 0.0 : impulseErrors / totalErrors;

  bool get isBrakeActive {
    final until = brakeActiveUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  ImpulseInsight toInsight() => ImpulseInsight(
        totalErrors: totalErrors,
        impulseErrors: impulseErrors,
        knowledgeErrors: knowledgeErrors,
        impulseRatio: impulseRatio,
        shouldSuggestBrake:
            consecutiveImpulseErrors >= 2 || (impulseErrors >= 2 && impulseRatio >= 0.5),
      );
}

class ImpulseSessionNotifier extends Notifier<ImpulseSessionState> {
  Timer? _brakeTimer;
  bool _disposed = false;

  @override
  ImpulseSessionState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _brakeTimer?.cancel();
      _brakeTimer = null;
    });
    return const ImpulseSessionState();
  }

  /// Records a live move's think time and mistake outcome. After 2 consecutive
  /// impulse errors (< 2.5s), activates the gentle 2.5s Smart 3-Second Brake
  /// cue when [smartBrakeEnabled] is true.
  void recordMove({
    required Duration thinkTime,
    required bool wasMistake,
    bool smartBrakeEnabled = true,
  }) {
    final nextSamples = state.samples + 1;
    if (wasMistake && thinkTime < ImpulseDetectorService.impulseThreshold) {
      final nextConsec = state.consecutiveImpulseErrors + 1;
      final activateBrake = smartBrakeEnabled && nextConsec >= 2;
      if (activateBrake) {
        _brakeTimer?.cancel();
        _brakeTimer = Timer(const Duration(milliseconds: 2500), () {
          if (_disposed) return;
          clearBrake();
        });
      }
      state = ImpulseSessionState(
        samples: nextSamples,
        impulseErrors: state.impulseErrors + 1,
        knowledgeErrors: state.knowledgeErrors,
        consecutiveImpulseErrors: nextConsec,
        brakeActiveUntil: activateBrake
            ? DateTime.now().add(const Duration(milliseconds: 2500))
            : state.brakeActiveUntil,
      );
      return;
    }

    if (wasMistake && thinkTime >= ImpulseDetectorService.knowledgeThreshold) {
      state = ImpulseSessionState(
        samples: nextSamples,
        impulseErrors: state.impulseErrors,
        knowledgeErrors: state.knowledgeErrors + 1,
        consecutiveImpulseErrors: 0,
        brakeActiveUntil: state.brakeActiveUntil,
      );
      return;
    }

    state = ImpulseSessionState(
      samples: nextSamples,
      impulseErrors: state.impulseErrors,
      knowledgeErrors: state.knowledgeErrors,
      consecutiveImpulseErrors: 0,
      brakeActiveUntil: state.brakeActiveUntil,
    );
  }

  void clearBrake() {
    _brakeTimer?.cancel();
    _brakeTimer = null;
    if (_disposed || state.brakeActiveUntil == null) return;
    state = ImpulseSessionState(
      samples: state.samples,
      impulseErrors: state.impulseErrors,
      knowledgeErrors: state.knowledgeErrors,
      consecutiveImpulseErrors: state.consecutiveImpulseErrors,
      brakeActiveUntil: null,
    );
  }

  void reset() {
    _brakeTimer?.cancel();
    _brakeTimer = null;
    state = const ImpulseSessionState();
  }
}

final impulseSessionProvider =
    NotifierProvider<ImpulseSessionNotifier, ImpulseSessionState>(
  ImpulseSessionNotifier.new,
);
