import 'dart:async';
import 'dart:convert';

import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/services/external_ai_coach_service.dart';
import 'package:chessmind/core/services/local_chess_coach_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/features/account/auto_blunder_service.dart';
import 'package:chessmind/features/openings/training/move_judge.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/train/mistake_flashcards_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MateStubEngine extends LocalDartEngineService {
  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 2,
    int depth = 11,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async =>
      const [
        EnginePvLine(rank: 1, mateIn: 2, pv: ['b6c7', 'a8a7', 'c7b7']),
      ];
}

class _TwoPassStubEngine extends LocalDartEngineService {
  @override
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async {
    if (depth >= 14) {
      return EngineEvaluation(
        centipawns: 10,
        bestMoveUci: fen.contains('4P3') ? 'e7e5' : 'e2e4',
        pv: [fen.contains('4P3') ? 'e7e5' : 'e2e4'],
        depth: depth,
      );
    }
    // Noisy shallow depth-8 pass falsely thinks 1.e4 drops -240cp
    if (fen.contains('4P3')) {
      return EngineEvaluation(
        centipawns: -240,
        bestMoveUci: 'e7e5',
        pv: const ['e7e5'],
        depth: depth,
      );
    }
    return EngineEvaluation(
      centipawns: 15,
      bestMoveUci: 'd2d4',
      pv: const ['d2d4'],
      depth: depth,
    );
  }

  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 3,
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async {
    final ev = await evaluate(fen, depth: depth, moveTimeMs: moveTimeMs);
    return [
      EnginePvLine(
        rank: 1,
        centipawns: ev.centipawns,
        pv: ev.pv,
        depth: ev.depth,
      ),
      EnginePvLine(
        rank: 2,
        centipawns: (ev.centipawns ?? 0) - 20,
        pv: const ['c2c4'],
        depth: depth,
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 1 Coach Intelligence & Terminology', () {
    test('MoveClassification.book uses clean typographic B and non-literal copy', () {
      expect(MoveClassification.book.symbol, 'B');
      expect(MoveClassification.book.symbol, isNot('📖'));
      expect(MoveClassification.book.lotusLabel(true), 'نقلة افتتاحية');
      expect(MoveClassification.book.lotusLabel(false), 'Book Move');
    });

    test('MoveVerdict uses clean Arabic terminology without arsenal/kitabiya jargon', () {
      const repVerdict = MoveVerdict(
        kind: MoveVerdictKind.repertoire,
        playedUci: 'd2d4',
        playedSan: 'd4',
      );
      expect(repVerdict.title(true), 'نقلة من افتتاحياتك');
      expect(repVerdict.message(true), isNot(contains('ترسان')));

      const bookVerdict = MoveVerdict(
        kind: MoveVerdictKind.book,
        playedUci: 'g1f3',
        playedSan: 'Nf3',
      );
      expect(bookVerdict.title(true), 'نقلة افتتاحية');
      expect(bookVerdict.message(true), isNot(contains('ترسان')));
      expect(bookVerdict.message(true), isNot(contains('نقلة كتاب')));
    });

    test('CoachStudyDigest notification has no emoji and uses proper Arabic plurals', () {
      const d1 = CoachStudyDigest(
        analyzedGamesCount: 1,
        mistakesCount: 1,
        primaryTheme: 'fork',
        createdAtIso: '2026-12-17T00:00:00Z',
      );
      expect(d1.notificationTitle(true), isNot(contains('🎯')));
      expect(d1.notificationTitle(false), isNot(contains('🎯')));
      expect(d1.notificationBody(true), contains('خطأ واحد'));
      expect(d1.notificationBody(true), contains('مباراة واحدة'));

      const d2 = CoachStudyDigest(
        analyzedGamesCount: 2,
        mistakesCount: 2,
        primaryTheme: 'pin',
        createdAtIso: '2026-12-17T00:00:00Z',
      );
      expect(d2.notificationBody(true), contains('خطأين'));
      expect(d2.notificationBody(true), contains('مباراتين'));
    });

    test('LocalChessCoachService uses clean Arabic mate plurals and hides POV jargon', () async {
      final coach = LocalChessCoachService(_MateStubEngine());
      const ctx = AiCoachPositionContext(
        fen: 'k7/8/1Q6/8/8/8/8/2K5 w - - 0 1',
        isArabic: true,
      );
      final reply = await coach.askOffline(
        context: ctx,
        question: 'لماذا هذه النقلة؟',
        isArabic: true,
      );
      expect(reply.answer, contains('نقلتين'));
      expect(reply.answer, isNot(contains('White POV')));
      expect(reply.answer, isNot(contains('منظور الأبيض')));
      expect(reply.answer, isNot(contains('2 نقلات')));
    });

    testWidgets('MistakeFlashcardsScreen hides solution before attempt and reveals on demand', (tester) async {
      const cardMap = {
        'c1': {
          'id': 'c1',
          'source_title': 'Vs Bot',
          'fen': 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
          'best_move_uci': 'e7e5',
          'played_uci': 'a7a6',
          'played_san': 'a6',
          'best_san': 'e5',
          'explanation_ar': 'الأفضل كان e5 للسيطرة على الوسط مباشرة.',
          'explanation_en': 'Best was e5 to control the center immediately.',
          'centipawn_loss': 240,
          'bucket': 'mistake',
          'repetitions': 0,
          'points': 0,
          'added_at': '2026-12-17T00:00:00Z',
          'updated_at': '2026-12-17T00:00:00Z',
          'deleted': false,
        },
      };
      SharedPreferences.setMockInitialValues({
        'app_locale': 'ar',
        'stats_mistake_cards': jsonEncode(cardMap),
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            chessEngineProvider.overrideWithValue(LocalDartEngineService()),
          ],
          child: MaterialApp(
            theme: AppTheme.light(isArabic: true),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: MistakeFlashcardsScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Before attempt: must NOT spoil the answer or leak raw centipawns!
      expect(find.textContaining('الأفضل كان e5'), findsNothing);
      expect(find.textContaining('سنتيبون'), findsNothing);
      expect(find.textContaining('ابحث عن النقلة الأفضل في هذا الموقف'), findsOneWidget);

      // Tap Hint: must name the piece cleanly without raw uppercase coordinates.
      await tester.tap(find.text('تلميح'));
      await tester.pumpAndSettle();
      expect(find.textContaining('البيدق'), findsOneWidget);
      expect(find.textContaining('E7'), findsNothing);

      // Tap Show Answer: reveals the full explanation.
      await tester.tap(find.text('الحل'));
      await tester.pumpAndSettle();
      expect(find.textContaining('الأفضل كان e5'), findsOneWidget);
    });

    test('EnginePriorityQueue executes high-priority foreground work ahead of background scans', () async {
      final queue = EnginePriorityQueue();
      final order = <String>[];
      final gate = Completer<void>();

      final fActive = queue.enqueue(() async {
        await gate.future;
        order.add('active');
      }, priority: EnginePriority.normal);

      final fBg1 = queue.enqueue(() async {
        order.add('bg1');
      }, priority: EnginePriority.background);

      final fBg2 = queue.enqueue(() async {
        order.add('bg2');
      }, priority: EnginePriority.background);

      final fHigh = queue.enqueue(() async {
        order.add('high_bot');
      }, priority: EnginePriority.high);

      gate.complete();
      await Future.wait([fActive, fBg1, fBg2, fHigh]);

      expect(order, ['active', 'high_bot', 'bg1', 'bg2']);
    });

    test('GameReviewService 2-Pass verification clears shallow horizon false blunders', () async {
      final report = await GameReviewService.analyzePgn(
        pgn: '1. e4 e5 *',
        engine: _TwoPassStubEngine(),
        depth: 8,
        enableDeepSecondPass: true,
        forceDeepSecondPass: true,
        deepVerifyDepth: 14,
      );
      expect(report.moves, isNotEmpty);
      expect(
        report.moves.first.classification,
        isNot(MoveClassification.blunder),
      );
      expect(report.moves.first.evalBefore.depth, 14);
      expect(report.moves.first.evalAfter.depth, 14);
    });
  });
}
