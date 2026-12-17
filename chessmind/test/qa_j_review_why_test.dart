// QA-J review: evidence-based "why" explanations, confidence thresholds and
// the voiced narration obeying the same confidence rule.
import 'dart:io';

import 'package:chessmind/core/audio/review_voice/review_voice_pack.dart';
import 'package:chessmind/core/coach/coach_text.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/mistake_why_service.dart';
import 'package:chessmind/features/review/move_explainer_service.dart';
import 'package:chessmind/features/review/review_confidence.dart';
import 'package:chessmind/features/review/review_narration_composer.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';

AnalyzedMove _mk(
  String fen,
  String uci, {
  MoveClassification cls = MoveClassification.blunder,
  int ply = 21,
  String? best,
  List<String> bestPv = const [],
  List<String> punishPv = const [],
  int? cpBefore = 0,
  int? cpAfter = 0,
  int? mateBefore,
  int? mateAfter,
  int depth = 12,
  int cpLoss = 300,
  VerdictConfidence confidence = VerdictConfidence.confident,
}) {
  final pos = Chess.fromSetup(Setup.parseFen(fen));
  final raw = NormalMove.fromUci(uci);
  final norm = pos.normalizeMove(raw);
  expect(pos.isLegal(norm), isTrue, reason: '$uci must be legal in $fen');
  final (after, san) = pos.makeSan(norm);
  return AnalyzedMove(
    ply: ply,
    san: san,
    uci: norm.uci,
    move: norm,
    fenBefore: fen,
    fenAfter: after.fen,
    moverSide: pos.turn,
    evalBefore: EngineEvaluation(
      centipawns: cpBefore,
      mateIn: mateBefore,
      bestMoveUci: best,
      pv: bestPv.isNotEmpty ? bestPv : (best != null ? [best] : const []),
      depth: depth,
    ),
    evalAfter: EngineEvaluation(
      centipawns: cpAfter,
      mateIn: mateAfter,
      bestMoveUci: punishPv.isNotEmpty ? punishPv.first : null,
      pv: punishPv,
      depth: depth,
    ),
    bestMoveUci: best,
    centipawnLoss: cpLoss,
    classification: cls,
    confidence: confidence,
  );
}

const _bidiOpen = '\u2066';
const _bidiClose = '\u2069';

/// True when [text] contains Arabic and every Latin letter / digit run sits
/// inside a bidi isolate (no mixed-direction text without isolation).
bool _latinIsolated(String text) {
  var depth = 0;
  for (final r in text.runes) {
    final c = String.fromCharCode(r);
    if (c == _bidiOpen) depth++;
    if (c == _bidiClose) depth--;
    if (RegExp(r'[A-Za-z]').hasMatch(c) && depth <= 0) return false;
  }
  return depth == 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MistakeWhyService fact extraction', () {
    // 1.e4 e5 2.Nf3 Nc6, White plays 3.Ng5?? — the knight has no defender and
    // the queen on d8 takes it.
    const hangFen = 'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
    AnalyzedMove hang() => _mk(
          hangFen,
          'f3g5',
          best: 'f1c4',
          bestPv: const ['f1c4', 'g8f6', 'd2d3'],
          punishPv: const ['d8g5', 'd2d4', 'g5g6'],
          cpBefore: 30,
          cpAfter: -320,
          cpLoss: 350,
        );

    test('free piece: the punishing reply takes an undefended knight', () {
      final f = MistakeWhyService.compute(hang())!;
      expect(f.motif, PunishMotif.freePiece);
      expect(f.lostPiece!.role, Role.knight);
      expect(f.lostPiece!.square, Square.g5);
      expect(f.punishLine.first.san, 'Qxg5');
      expect(f.materialNet, -3);
      expect(f.moverLost, [Role.knight]);
      expect(f.opponentLost, isEmpty);
      expect(f.bestSan, 'Bc4');
      expect(f.tags, [MistakeTag.hangingPiece]);
      final en = MoveExplainerService.explain(hang(), isArabic: false);
      expect(en, startsWith('Ng5 is a blunder.'));
      expect(en, contains('The reply Qxg5 takes your knight on g5 for free: it had no defender.'));
      expect(en, contains('you lose a knight'));
      expect(en, contains('Better was Bc4.'));
      expect(en, contains('+0.3 with Bc4, -3.2 after Ng5'));
    });

    test('Arabic Fusha and Egyptian use the register and isolate notation', () {
      final fusha = MoveExplainerService.explain(
        hang(),
        isArabic: true,
        register: CoachRegister.fusha,
      );
      final egy = MoveExplainerService.explain(
        hang(),
        isArabic: true,
        register: CoachRegister.egyptian,
      );
      expect(fusha, contains('خطأ فادح'));
      expect(fusha, contains('مجانًا'));
      expect(fusha, contains('الحصان'));
      expect(egy, contains('غلطة كبيرة'));
      expect(egy, contains('ببلاش'));
      expect(egy, contains('هتخسر حصان'));
      expect(fusha, contains('$_bidiOpen' 'Qxg5$_bidiClose'));
      expect(_latinIsolated(fusha), isTrue, reason: fusha);
      expect(_latinIsolated(egy), isTrue, reason: egy);
    });

    test('fork: proven only when the engine line then takes a forked piece', () {
      // White plays h3?? and allows ...Nc2+ forking king e1 and rook a1.
      const fen = '4k3/8/8/8/3n4/8/7P/R3K3 w - - 0 1';
      final m = _mk(
        fen,
        'h2h3',
        cls: MoveClassification.blunder,
        best: 'e1d2',
        punishPv: const ['d4c2', 'e1d2', 'c2a1', 'h3h4'],
        cpBefore: -200,
        cpAfter: -700,
        cpLoss: 500,
      );
      final f = MistakeWhyService.compute(m)!;
      expect(f.motif, PunishMotif.fork);
      expect(f.forkTargets.map((t) => t.role), [Role.king, Role.rook]);
      expect(f.materialNet, -5);
      expect(f.tags, contains(MistakeTag.fork));
      final en = MoveExplainerService.explain(m, isArabic: false);
      expect(en, contains('attacks your king on e1 and your rook on a1 at once (a fork)'));
      expect(en, contains('you lose a rook'));

      // Same first move, but the line never takes anything: no fork claim.
      final unproven = _mk(
        fen,
        'h2h3',
        best: 'e1d2',
        punishPv: const ['d4c2', 'e1d2'],
        cpBefore: -200,
        cpAfter: -700,
      );
      final g = MistakeWhyService.compute(unproven)!;
      expect(g.motif, PunishMotif.none);
      expect(g.forkTargets, isEmpty);
      expect(MoveExplainerService.explain(unproven, isArabic: false), isNot(contains('fork')));
    });

    test('back-rank mate: the line mates a king stuck on its first rank', () {
      const fen = '4r1k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1';
      final m = _mk(
        fen,
        'd1d7',
        best: 'h2h3',
        punishPv: const ['e8e1'],
        cpBefore: 0,
        cpAfter: null,
        mateAfter: -1,
        cpLoss: 9000,
      );
      final f = MistakeWhyService.compute(m)!;
      expect(f.motif, PunishMotif.mate);
      expect(f.mateAgainstIn, 1);
      expect(f.lineMates, isTrue);
      expect(f.backRankMate, isTrue);
      expect(f.primaryTag, MistakeTag.backRank);
      final en = MoveExplainerService.explain(m, isArabic: false);
      expect(en, contains('The reply Re1# starts a forced mate in 1.'));
      expect(en, contains('Your king is trapped on the back rank.'));
      expect(en, contains('mate in 1 against you'));
    });

    test('missed mate is reported with the mating move', () {
      const fen = '6k1/5ppp/8/8/8/8/8/3R2K1 w - - 0 1';
      final m = _mk(
        fen,
        'g1f1',
        cls: MoveClassification.mistake,
        best: 'd1d8',
        cpBefore: null,
        mateBefore: 1,
        cpAfter: 500,
        cpLoss: 9000,
      );
      final f = MistakeWhyService.compute(m)!;
      expect(f.missedMateIn, 1);
      expect(f.bestIsMate, isTrue);
      expect(f.primaryTag, MistakeTag.missedMate);
      final en = MoveExplainerService.explain(m, isArabic: false);
      expect(en, contains('You had a forced checkmate in 1 starting with Rd8#.'));
    });

    test('the better move that saves the attacked piece is explained', () {
      // White's bishop on b5 (defended by a4) is attacked by the a6 pawn;
      // White plays h3? — ...axb5 axb5 wins a bishop for a pawn. Bc4 saves it.
      const fen = 'r1bqkbnr/1ppp1ppp/p1n5/1B2p3/P3P3/5N2/1PPP1PPP/RNBQK2R w KQkq - 0 4';
      final m = _mk(
        fen,
        'h2h3',
        cls: MoveClassification.mistake,
        best: 'b5c4',
        bestPv: const ['b5c4', 'g8f6'],
        punishPv: const ['a6b5', 'a4b5', 'c6d4'],
        cpBefore: 30,
        cpAfter: -180,
        cpLoss: 210,
      );
      final f = MistakeWhyService.compute(m)!;
      expect(f.motif, PunishMotif.cheaperAttacker);
      expect(f.capturerRole, Role.pawn);
      expect(f.bestSavesByMoving, isTrue);
      expect(f.materialNet, -2);
      final en = MoveExplainerService.explain(m, isArabic: false);
      expect(en, contains('their pawn takes your bishop on b5'));
      expect(en, contains('you lose a bishop and only get a pawn back'));
      expect(en, contains('Better was Bc4: it moves your bishop out of danger.'));
      final egy = MoveExplainerService.explain(m, isArabic: true, register: CoachRegister.egyptian);
      expect(egy, contains('العسكري بياخد الفيل'));
      expect(egy, contains('بيبعد الفيل عن الخطر'));
    });

    test('no engine line: only board facts, never an invented motif', () {
      const fen = 'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
      final m = _mk(fen, 'f3g5', best: 'f1c4', cpBefore: 30, cpAfter: -320);
      final f = MistakeWhyService.compute(m)!;
      expect(f.hasPunishLine, isFalse);
      expect(f.motif, isNull);
      expect(f.staticHanging!.square, Square.g5);
      final en = MoveExplainerService.explain(m, isArabic: false);
      expect(en, contains('your knight on g5 is attacked and not defended enough'));
      expect(en, isNot(contains('reply')));
      expect(en, isNot(contains('fork')));
    });

    test('an illegal engine line is ignored, not narrated', () {
      final m = _mk(hangFen, 'f3g5', best: 'f1c4', punishPv: const ['a1a8']);
      final f = MistakeWhyService.compute(m)!;
      expect(f.punishLine, isEmpty);
    });

    test('settled material ignores a line that stops mid-exchange', () {
      // ...Qxg5 then White recaptures nothing; a line that ends on a capture
      // is not a quiet point.
      final m = _mk(hangFen, 'f3g5', best: 'f1c4', punishPv: const ['d8g5']);
      final f = MistakeWhyService.compute(m)!;
      expect(f.settledPlies, 0);
      expect(f.materialNet, isNull);
      expect(MoveExplainerService.explain(m, isArabic: false), isNot(contains('you lose')));
    });
  });

  group('ReviewConfidence thresholds', () {
    VerdictConfidence a({
      MoveClassification cls = MoveClassification.mistake,
      int loss = 200,
      double drop = 20,
      int depth = 12,
      bool second = false,
      int? gap,
      bool mate = false,
    }) =>
        ReviewConfidence.assess(
          classification: cls,
          cpLoss: loss,
          winDropPct: drop,
          depth: depth,
          playedIsSecondBest: second,
          secondBestGapCp: gap,
          mateProven: mate,
        );

    test('constants are the documented ones', () {
      expect(ReviewConfidence.kCloseCallMaxCpLoss, 70);
      expect(ReviewConfidence.kSameOutcomeMaxWinDropPct, 4.0);
      expect(ReviewConfidence.kMinReliableDepth, 8);
      expect(ReviewConfidence.kUnstableDisagreementCp, 100);
    });

    test('close call: loss at or under 70 cp', () {
      expect(a(cls: MoveClassification.inaccuracy, loss: 70), VerdictConfidence.closeCall);
      expect(a(cls: MoveClassification.inaccuracy, loss: 71), VerdictConfidence.confident);
      expect(a(cls: MoveClassification.inaccuracy, loss: 46), VerdictConfidence.closeCall);
    });

    test('close call: played move is the engine\'s 2nd line within 70 cp', () {
      expect(a(loss: 150, second: true, gap: 60), VerdictConfidence.closeCall);
      expect(a(loss: 150, second: true, gap: 140), VerdictConfidence.confident);
    });

    test('unstable: multi-PV gap and sequential loss disagree by > 100 cp', () {
      expect(a(loss: 400, second: true, gap: 120), VerdictConfidence.uncertain);
      expect(a(loss: 220, second: true, gap: 120), VerdictConfidence.confident);
    });

    test('same outcome: win chance drops under 4 points', () {
      expect(a(loss: 300, drop: 3.9), VerdictConfidence.sameOutcome);
      expect(a(loss: 300, drop: 4.0), VerdictConfidence.confident);
    });

    test('shallow search (< depth 8) withholds the verdict unless mate is proven', () {
      expect(a(depth: 7), VerdictConfidence.uncertain);
      expect(a(depth: 8), VerdictConfidence.confident);
      expect(a(depth: 0), VerdictConfidence.uncertain);
      expect(a(depth: 2, mate: true), VerdictConfidence.confident);
      expect(a(cls: MoveClassification.brilliant, depth: 4), VerdictConfidence.uncertain);
      expect(a(cls: MoveClassification.brilliant, depth: 12), VerdictConfidence.confident);
    });

    test('non-judged classes are never relabelled', () {
      for (final c in [
        MoveClassification.best,
        MoveClassification.good,
        MoveClassification.book,
      ]) {
        expect(a(cls: c, depth: 1, loss: 0), VerdictConfidence.confident);
      }
    });

    test('mate within horizon', () {
      expect(ReviewConfidence.mateWithinHorizon(-1, 2, sideToMoveMates: true), isTrue);
      expect(ReviewConfidence.mateWithinHorizon(-2, 2, sideToMoveMates: true), isFalse);
      expect(ReviewConfidence.mateWithinHorizon(3, 5, sideToMoveMates: true), isTrue);
    });

    test('re-check with a fresh deeper search flags unstable evals', () {
      const before = EngineEvaluation(centipawns: 20, depth: 14);
      const afterFine = EngineEvaluation(centipawns: -10, depth: 14);
      const afterBad = EngineEvaluation(centipawns: -300, depth: 14);
      expect(
        ReviewConfidence.recheck(
          current: VerdictConfidence.confident,
          reviewCpLoss: 300,
          mover: Side.white,
          freshBefore: before,
          freshAfter: afterFine,
        ),
        VerdictConfidence.uncertain,
      );
      expect(
        ReviewConfidence.recheck(
          current: VerdictConfidence.confident,
          reviewCpLoss: 300,
          mover: Side.white,
          freshBefore: before,
          freshAfter: afterBad,
        ),
        VerdictConfidence.confident,
      );
      // A shallow re-check proves nothing.
      expect(
        ReviewConfidence.recheck(
          current: VerdictConfidence.confident,
          reviewCpLoss: 300,
          mover: Side.white,
          freshBefore: const EngineEvaluation(centipawns: 20, depth: 3),
          freshAfter: const EngineEvaluation(centipawns: -10, depth: 3),
        ),
        VerdictConfidence.confident,
      );
    });

    test('assessConfidence on real positions (second line, depth)', () {
      final pos = Chess.fromSetup(Setup.parseFen(
          'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1'));
      final c = GameReviewService.assessConfidence(
        classification: MoveClassification.inaccuracy,
        posBefore: pos,
        playedUci: 'e7e5',
        mover: Side.black,
        centipawnLoss: 90,
        evalBefore: const EngineEvaluation(centipawns: 30, depth: 12),
        evalAfter: const EngineEvaluation(centipawns: 120, depth: 12),
        secondBestUci: 'e7e5',
        secondBestGapCp: 40,
      );
      expect(c, VerdictConfidence.closeCall);
      final shallow = GameReviewService.assessConfidence(
        classification: MoveClassification.blunder,
        posBefore: pos,
        playedUci: 'e7e5',
        mover: Side.black,
        centipawnLoss: 400,
        evalBefore: const EngineEvaluation(centipawns: 30, depth: 2),
        evalAfter: const EngineEvaluation(centipawns: 430, depth: 2),
      );
      expect(shallow, VerdictConfidence.uncertain);
    });

    test('withheld verdicts show the neutral text in all registers', () {
      final m = _mk(
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
        'e7e5',
        cls: MoveClassification.inaccuracy,
        best: 'c7c5',
        cpLoss: 55,
        confidence: VerdictConfidence.closeCall,
      );
      final en = MoveExplainerService.explain(m, isArabic: false);
      expect(en, startsWith('Both moves are close'));
      expect(en, contains('c5'));
      expect(en, isNot(contains('inaccuracy')));
      final egy = MoveExplainerService.explain(m, isArabic: true, register: CoachRegister.egyptian);
      expect(egy, startsWith('الحركتين قريبين'));
      final fusha = MoveExplainerService.explain(m, isArabic: true, register: CoachRegister.fusha);
      expect(fusha, startsWith('النقلتان متقاربتان'));
      expect(_latinIsolated(egy), isTrue);
      expect(_latinIsolated(fusha), isTrue);
      expect(ReviewConfidence.label(VerdictConfidence.closeCall, CoachRegister.egyptian),
          'الحركتين قريبين');
      expect(ReviewConfidence.label(VerdictConfidence.closeCall, CoachRegister.english),
          'Both moves are close');
    });

    test('report counts and highlights skip withheld verdicts', () {
      final sure = _mk(hangFenForReport, 'f3g5', best: 'f1c4', cpLoss: 350);
      final unsure = _mk(hangFenForReport, 'f3g5',
          best: 'f1c4', cpLoss: 350, confidence: VerdictConfidence.uncertain);
      GameReviewReport rep(List<AnalyzedMove> ms) => GameReviewReport(
            whiteName: 'You',
            blackName: 'Bot',
            result: '0-1',
            initialFen: hangFenForReport,
            initialEval: const EngineEvaluation(centipawns: 20),
            moves: ms,
            whiteAccuracy: 50,
            blackAccuracy: 50,
          );
      expect(rep([sure]).countFor(Side.white, MoveClassification.blunder), 1);
      expect(rep([unsure]).countFor(Side.white, MoveClassification.blunder), 0);
      expect(rep([unsure]).withheldCountFor(Side.white), 1);
      expect(sure.isConfidentError, isTrue);
      expect(unsure.isConfidentError, isFalse);
      expect(unsure.verdictWithheld, isTrue);
    });
  });

  group('Voiced narration obeys the confidence rule', () {
    ReviewVoicePack pack(String lang) => ReviewVoicePack.parse(
          File('assets/audio/review_voice/$lang/index.json').readAsStringSync(),
          lang: lang,
        );
    bool enHas(String key) => true;
    final ar = pack('ar');

    AnalyzedMove f3(VerdictConfidence c) => _mk(
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
          'f2f3',
          ply: 1,
          best: 'e2e4',
          confidence: c,
        );

    test('a confident blunder is called a blunder', () {
      final s = ReviewNarrationComposer.compose(f3(VerdictConfidence.confident),
          isArabic: false, has: enHas);
      expect(s.lines.first.text, 'f3 is a blunder.');
      final a = ReviewNarrationComposer.compose(f3(VerdictConfidence.confident),
          isArabic: true, has: ar.has);
      expect(a.lines.first.keys, ['v:blunder']);
    });

    for (final c in [
      VerdictConfidence.closeCall,
      VerdictConfidence.sameOutcome,
      VerdictConfidence.uncertain,
    ]) {
      test('no verdict is spoken when $c', () {
        final s = ReviewNarrationComposer.compose(f3(c), isArabic: false, has: enHas);
        final text = s.text.toLowerCase();
        for (final w in ['blunder', 'mistake', 'inaccuracy', 'brilliant', 'hanging', 'gives away']) {
          expect(text, isNot(contains(w)), reason: '$c: ${s.text}');
        }
        expect(s.text, contains('The engine prefers e4.'));
        for (final l in s.lines) {
          expect(l.voiced, isTrue);
        }
        final a = ReviewNarrationComposer.compose(f3(c), isArabic: true, has: ar.has);
        final keys = a.lines.expand((l) => l.keys).toList();
        expect(keys.where((k) => k.startsWith('v:')), isEmpty, reason: '$keys');
        expect(keys, contains('b:engine_prefers'));
      });
    }

    test('an explicit confidence override (re-check) is obeyed', () {
      final s = ReviewNarrationComposer.compose(
        f3(VerdictConfidence.confident),
        isArabic: false,
        has: enHas,
        confidence: VerdictConfidence.uncertain,
      );
      expect(s.text.toLowerCase(), isNot(contains('blunder')));
    });
  });
}

const hangFenForReport =
    'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
