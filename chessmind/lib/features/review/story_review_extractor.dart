import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'game_review_service.dart';

/// Tiny one-shot signal allowing PlayScreen's post-game dialog to open
/// ReviewScreen directly inside 30-Second Story Mode.
class ReviewStoryAutoStartNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void request() => state = true;

  bool consume() {
    if (!state) return false;
    state = false;
    return true;
  }
}

final reviewStoryAutoStartProvider =
    NotifierProvider<ReviewStoryAutoStartNotifier, bool>(
  ReviewStoryAutoStartNotifier.new,
);

enum StoryMomentKind {
  theoryDeparture,
  missedOpportunity,
  greatSave,
  decisiveClimax,
}

/// One pivotal, playable moment in the 30-second interactive game story.
class StoryMoment {
  const StoryMoment({
    required this.kind,
    required this.ply,
    required this.fenBefore,
    required this.playerSide,
    required this.bestMoveUci,
    required this.playedSan,
    required this.promptAr,
    required this.promptEn,
    required this.explainAr,
    required this.explainEn,
  });

  final StoryMomentKind kind;
  final int ply;
  final String fenBefore;
  final Side playerSide;
  final String bestMoveUci;
  final String playedSan;
  final String promptAr;
  final String promptEn;
  final String explainAr;
  final String explainEn;

  String prompt(bool isArabic) => isArabic ? promptAr : promptEn;
  String explain(bool isArabic) => isArabic ? explainAr : explainEn;

  String kindLabel(bool isArabic) => switch (kind) {
        StoryMomentKind.theoryDeparture =>
          isArabic ? 'خروج من الافتتاح' : 'Theory Departure',
        StoryMomentKind.missedOpportunity =>
          isArabic ? 'فرصة ضائعة' : 'Missed Opportunity',
        StoryMomentKind.greatSave =>
          isArabic ? 'نقلة إنقاذ' : 'Great Save',
        StoryMomentKind.decisiveClimax =>
          isArabic ? 'اللحظة الحاسمة' : 'Decisive Climax',
      };
}

/// Deterministically distills any reviewed game into 2–4 chronological
/// playable moments for "30-Second Story Review".
class StoryReviewExtractor {
  const StoryReviewExtractor._();

  static bool _hasValidSolution(AnalyzedMove m) {
    final uci = (m.bestMoveUci != null && m.bestMoveUci!.isNotEmpty)
        ? m.bestMoveUci!
        : m.uci;
    final mv = Move.parse(uci);
    if (mv == null) return false;
    try {
      final pos = Position.setupPosition(Rule.chess, Setup.parseFen(m.fenBefore));
      return pos.isLegal(mv);
    } catch (_) {
      return false;
    }
  }

  static String _solutionUci(AnalyzedMove m) =>
      (m.bestMoveUci != null && m.bestMoveUci!.isNotEmpty)
          ? m.bestMoveUci!
          : m.uci;

  static String _bestSanOf(AnalyzedMove m) {
    final uci = _solutionUci(m);
    final mv = Move.parse(uci);
    if (mv == null) return uci;
    try {
      final pos = Position.setupPosition(Rule.chess, Setup.parseFen(m.fenBefore));
      if (!pos.isLegal(mv)) return uci;
      return pos.makeSan(mv).$2;
    } catch (_) {
      return uci;
    }
  }

  static StoryMoment _toMoment(StoryMomentKind kind, AnalyzedMove m) {
    final bestUci = _solutionUci(m);
    final bestSan = _bestSanOf(m);
    final lossPawns = (m.centipawnLoss / 100.0).toStringAsFixed(1);

    return switch (kind) {
      StoryMomentKind.theoryDeparture => StoryMoment(
          kind: kind,
          ply: m.ply,
          fenBefore: m.fenBefore,
          playerSide: m.moverSide,
          bestMoveUci: bestUci,
          playedSan: m.san,
          promptAr: 'خرجت عن الافتتاح هنا — ما النقلة الأدق؟',
          promptEn: 'You left theory here — what is the sharper move?',
          explainAr:
              'النقلة الأقوى كانت \u2066$bestSan\u2069 بدلاً من \u2066${m.san}\u2069.',
          explainEn: 'The stronger move was $bestSan instead of ${m.san}.',
        ),
      StoryMomentKind.missedOpportunity => StoryMoment(
          kind: kind,
          ply: m.ply,
          fenBefore: m.fenBefore,
          playerSide: m.moverSide,
          bestMoveUci: bestUci,
          playedSan: m.san,
          promptAr: 'ابحث عن النقلة الأفضل في هذه اللحظة الحاسمة',
          promptEn: 'Find the best move in this pivotal moment',
          explainAr:
              'لُعبت \u2066${m.san}\u2069 وفقدت نحو $lossPawns بيدق؛ الأفضل \u2066$bestSan\u2069.',
          explainEn:
              '${m.san} lost about $lossPawns pawns; $bestSan was stronger.',
        ),
      StoryMomentKind.greatSave => StoryMoment(
          kind: kind,
          ply: m.ply,
          fenBefore: m.fenBefore,
          playerSide: m.moverSide,
          bestMoveUci: bestUci,
          playedSan: m.san,
          promptAr: 'كيف تحمي موقفك وتبقي على الأفضلية؟',
          promptEn: 'How do you hold the position and keep the edge?',
          explainAr:
              'النقلة الحاسمة \u2066$bestSan\u2069 تحافظ على توازن الموقف.',
          explainEn: 'The key move $bestSan secures the position.',
        ),
      StoryMomentKind.decisiveClimax => StoryMoment(
          kind: kind,
          ply: m.ply,
          fenBefore: m.fenBefore,
          playerSide: m.moverSide,
          bestMoveUci: bestUci,
          playedSan: m.san,
          promptAr: 'لحظة الحسم في المباراة — أين الضربة الأقوى؟',
          promptEn: 'Decisive climax — where is the winning blow?',
          explainAr:
              'الأفضل في لحظة الحسم كان \u2066$bestSan\u2069.',
          explainEn: 'At the climax, $bestSan was the strongest choice.',
        ),
    };
  }

  static List<StoryMoment> extract(GameReviewReport report, {Side? userSide}) {
    final playable = report.moves.where(_hasValidSolution).toList();
    if (playable.isEmpty) return const [];

    final preferred = userSide == null
        ? playable
        : playable.where((m) => m.moverSide == userSide).toList();
    final pool = preferred.length >= 2 ? preferred : playable;
    final usedPlies = <int>{};
    final selected = <StoryMoment>[];

    void addMoment(StoryMomentKind kind, AnalyzedMove? move) {
      if (move == null || usedPlies.contains(move.ply)) return;
      usedPlies.add(move.ply);
      selected.add(_toMoment(kind, move));
    }

    // 1. Theory Departure
    AnalyzedMove? theory;
    if (report.firstTheoryDeviationPly != null) {
      for (final m in playable) {
        if (m.ply == report.firstTheoryDeviationPly) {
          theory = m;
          break;
        }
      }
    }
    if (theory == null) {
      for (final m in pool) {
        if (m.ply >= 4 &&
            m.ply <= 18 &&
            m.classification != MoveClassification.book &&
            m.centipawnLoss >= 35) {
          theory = m;
          break;
        }
      }
    }
    addMoment(StoryMomentKind.theoryDeparture, theory);

    // 2. Biggest Missed Opportunity
    AnalyzedMove? missed;
    for (final m in pool) {
      if (usedPlies.contains(m.ply)) continue;
      if (m.isError || m.centipawnLoss >= 80) {
        if (missed == null || m.centipawnLoss > missed.centipawnLoss) {
          missed = m;
        }
      }
    }
    addMoment(StoryMomentKind.missedOpportunity, missed);

    // 3. Great / Best Save
    AnalyzedMove? save;
    for (final m in pool) {
      if (usedPlies.contains(m.ply)) continue;
      if (m.classification == MoveClassification.brilliant ||
          m.classification == MoveClassification.great ||
          m.isOnlyMove) {
        save = m;
        break;
      }
    }
    if (save == null) {
      for (final m in pool) {
        if (usedPlies.contains(m.ply)) continue;
        if (m.classification == MoveClassification.best && m.ply >= 6) {
          final before = m.evalBefore.effectiveCentipawns();
          final after = m.evalAfter.effectiveCentipawns();
          final swing = (after - before).abs();
          if (save == null ||
              swing >
                  (save.evalAfter.effectiveCentipawns() -
                          save.evalBefore.effectiveCentipawns())
                      .abs()) {
            save = m;
          }
        }
      }
    }
    addMoment(StoryMomentKind.greatSave, save);

    // 4. Decisive Climax
    AnalyzedMove? climax;
    for (final h in report.highlights.reversed) {
      if (h.kind == GameHighlightKind.checkmateFinish ||
          h.kind == GameHighlightKind.decisiveBlunder ||
          h.kind == GameHighlightKind.turningPoint) {
        for (final m in playable) {
          if (m.ply == h.ply && !usedPlies.contains(m.ply)) {
            climax = m;
            break;
          }
        }
      }
      if (climax != null) break;
    }
    if (climax == null) {
      var bestSwing = -1;
      for (final m in pool) {
        if (usedPlies.contains(m.ply)) continue;
        final swing = (m.evalAfter.effectiveCentipawns() -
                m.evalBefore.effectiveCentipawns())
            .abs();
        if (swing > bestSwing) {
          bestSwing = swing;
          climax = m;
        }
      }
    }
    addMoment(StoryMomentKind.decisiveClimax, climax);

    // Fallback so any real game with >= 6 plies produces 2–4 playable moments.
    if (selected.length < 2 && playable.length >= 2) {
      final indices = playable.length >= 6
          ? <int>[
              (playable.length * 0.25).floor(),
              (playable.length * 0.55).floor(),
              (playable.length * 0.85).floor().clamp(0, playable.length - 1),
            ]
          : <int>[0, playable.length - 1];
      final kinds = <StoryMomentKind>[
        StoryMomentKind.theoryDeparture,
        StoryMomentKind.missedOpportunity,
        StoryMomentKind.decisiveClimax,
      ];
      for (var i = 0; i < indices.length && selected.length < 3; i++) {
        addMoment(kinds[i], playable[indices[i]]);
      }
    }

    selected.sort((a, b) => a.ply.compareTo(b.ply));
    return selected.length > 4 ? selected.sublist(0, 4) : selected;
  }
}
