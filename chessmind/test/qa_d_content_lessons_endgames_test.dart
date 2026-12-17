import 'dart:convert';
import 'dart:io';

import 'package:chessmind/core/platform/platform_compat.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/data/lotus_courses_loader.dart';
import 'package:chessmind/features/courses/lesson_exercise_logic.dart';
import 'package:chessmind/features/courses/lesson_playout_logic.dart';
import 'package:chessmind/features/courses/lesson_snippet_rules.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _arabic = RegExp(r'[؀-ۿ]');

Map<String, dynamic> _readGzJson(String path) => jsonDecode(
      utf8.decode(gzipDecodeBytes(File(path).readAsBytesSync())),
    ) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QA-D lessons: extra interactive courses import', () {
    const asset = 'assets/data/courses_extra.json.gz';

    test('pack keeps provenance and holds the 3 lessons with full Arabic', () {
      final raw = _readGzJson(asset);
      expect(raw['source'], 'chessmind_curriculum');
      final chapters = LotusCoursesDatabase.decodeExtraChapters(
        File(asset).readAsBytesSync(),
      );
      expect(chapters.map((c) => c.chapterId), ['skills_1', 'endgame_8']);
      expect(chapters.map((c) => c.order), [15, 16]);
      final lessons = chapters.expand((c) => c.allLessons).toList();
      expect(lessons.length, 16);
      expect(
        lessons.map((l) => l.name),
        containsAll(['chess_notation', 'engine_evaluation', 'two_bishops_edge', 'passed_pawn']),
      );
      var snippets = 0;
      var quizzes = 0;
      for (final c in chapters) {
        expect(_arabic.hasMatch(c.titleAr), isTrue, reason: c.chapterId);
        for (final s in c.sections) {
          expect(_arabic.hasMatch(s.displayTitleAr), isTrue, reason: s.sectionTitle);
        }
        for (final l in c.allLessons) {
          expect(_arabic.hasMatch(l.titleAr), isTrue, reason: l.id);
          for (final sn in l.snippets) {
            snippets++;
            if (sn.commentEn.trim().isNotEmpty) {
              expect(_arabic.hasMatch(sn.commentAr), isTrue,
                  reason: '${l.id}: ${sn.commentEn}');
            }
            final q = sn.quiz;
            if (q != null) {
              quizzes++;
              expect(q.optionsAr.length, q.optionsEn.length, reason: l.id);
              expect(q.options(true), q.optionsAr);
            }
          }
        }
      }
      expect(snippets, 634);
      expect(quizzes, 32);
    });

    test('every snippet position loads and scripted solutions are legal', () {
      final chapters = LotusCoursesDatabase.decodeExtraChapters(
        File(asset).readAsBytesSync(),
      );
      var scripted = 0;
      for (final l in chapters.expand((c) => c.allLessons)) {
        for (final sn in l.snippets) {
          final board = TutorialBoardState.fromFen(sn.fen);
          expect(board.fen, isNotEmpty);
          if (sn.movesUci.isEmpty) continue;
          scripted++;
          Position pos = Chess.fromSetup(Setup.parseFen(sn.fen));
          for (final uci in sn.movesUci) {
            final m = Move.parse(uci)!;
            expect(pos.isLegal(m), isTrue, reason: '${l.id} $uci');
            pos = pos.play(m);
          }
        }
      }
      // endgame_8 two-bishop / bishop+knight model solutions (strict mode).
      expect(scripted, 15);
    });

    test('every imported lesson is completable in the lesson player', () {
      final chapters = LotusCoursesDatabase.decodeExtraChapters(
        File(asset).readAsBytesSync(),
      );
      var interactive = 0;
      for (final l in chapters.expand((c) => c.allLessons)) {
        expect(lessonIsCompletable(l), isTrue, reason: l.id);
        for (final sn in l.snippets) {
          final spec = snippetSpecOf(sn);
          expect(snippetIsCompletable(spec), isTrue, reason: '${l.id} ${sn.fen}');
          if (snippetIsInteractive(spec)) interactive++;
        }
      }
      // 32 quizzes + 50 key positions + 15 playouts.
      expect(interactive, 97);
    });

    test('base loader is unchanged; provider appends chapters 15-16', () async {
      final base = await LotusCoursesDatabase.loadFromAssets();
      expect(base.totalChapters, 14);
      final all = await LotusCoursesDatabase.loadWithExtras();
      expect(all.totalChapters, 16);
      expect(all.totalLessons, base.totalLessons + 16);
      expect(all.chapters.last.chapterId, 'endgame_8');
      // Ids follow the `chapter:section:name` scheme used for progress.
      expect(
        all.chapters[14].allLessons.first.id,
        'skills_1:reading_the_game:chess_notation',
      );
    });
  });

  group('QA-D endgames: pro endgame-course playouts', () {
    const asset = 'assets/data/endgames_pro.json.gz';

    test('204 drills, provenance, AR+EN names, legal non-terminal starts', () {
      final raw = _readGzJson(asset);
      expect(raw['source'], 'chessmind_endgames');
      final drills = decodeEndgamesGz(File(asset).readAsBytesSync());
      expect(drills.length, 204);
      expect(drills.map((d) => d.id).toSet().length, 204);
      for (final d in drills) {
        expect(d.source, 'chessmind_endgames');
        expect(kEndgameCategories, contains(d.category), reason: d.id);
        for (final txt in [d.titleAr, d.goalAr, d.tipAr, d.groupAr, d.chapterAr, d.sectionAr]) {
          expect(_arabic.hasMatch(txt), isTrue, reason: '${d.id}: $txt');
          expect(txt.contains('طور'), isFalse, reason: 'rook mistranslation: $txt');
        }
        expect(d.titleEn.trim(), isNotEmpty);
        expect(d.goalEn.trim(), isNotEmpty);
        final pos = Chess.fromSetup(Setup.parseFen(d.fen));
        expect(pos.isGameOver, isFalse, reason: d.id);
        expect(pos.turn, d.playerSide, reason: d.id);
        // The stored goal matches the in-app playout judge.
        final goal = PlayoutGoal.forPosition(pos);
        expect(goal.kind.name, d.goalKind, reason: d.id);
        expect(
          d.goal,
          d.goalKind == 'hold' ? EndgameGoal.draw : EndgameGoal.win,
          reason: d.id,
        );
      }
      // Every category gets new content.
      for (final cat in kEndgameCategories) {
        expect(drills.where((d) => d.category == cat).length, greaterThan(5));
      }
    });

    test('no imported drill duplicates a core drill position', () {
      final core = decodeEndgamesGz(
        File('assets/data/endgames_60.json.gz').readAsBytesSync(),
      );
      final lotus = decodeEndgamesGz(File(asset).readAsBytesSync());
      final merged = mergeEndgamePacks(core, lotus);
      expect(merged.length, core.length + lotus.length);
      // Merging twice is idempotent (dedupe by id and by board + side).
      expect(mergeEndgamePacks(merged, lotus).length, merged.length);
      final dupFen = EndgameDrill(
        id: 'dup_x',
        category: 'basicMates',
        fen: core.first.fen,
        playerSide: Side.white,
        goal: EndgameGoal.win,
        difficulty: 1,
        titleAr: 'x',
        titleEn: 'x',
        goalAr: 'x',
        goalEn: 'x',
        tipAr: 'x',
        tipEn: 'x',
      );
      expect(mergeEndgamePacks(core, [dupFen]).length, core.length);
    });

    test('provider exposes core + Lotus drills', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final all = await container.read(endgamesDatabaseProvider.future);
      expect(all.length, 64 + 204);
      expect(all.where((d) => d.isLotusPlayout).length, 204);
      expect(all.first.isLotusPlayout, isFalse);
    });

    test('a promote playout succeeds on promotion, a hold playout on a draw', () {
      final promote = PlayoutGoal.forPosition(
        Chess.fromSetup(Setup.parseFen('8/8/8/8/8/2k5/4P3/4K3 w - - 0 1')),
      );
      expect(promote.kind, PlayoutGoalKind.promote);
      final hold = PlayoutGoal.forPosition(
        Chess.fromSetup(Setup.parseFen('8/8/8/8/4k3/4p3/4K3/8 w - - 0 1')),
      );
      expect(hold.kind, PlayoutGoalKind.hold);
      final drawn = Chess.fromSetup(Setup.parseFen('8/8/8/8/8/4k3/8/4K3 b - - 0 1'));
      expect(
        hold.judge(drawn, afterLearnerMove: true, learnerMoves: 3).status,
        PlayoutStatus.success,
      );
    });
  });
}
