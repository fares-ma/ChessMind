import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/data/courses_data.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/features/courses/courses_controller.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Courses dataset verification', () {
    test('contains 14 chapters, 4 checkpoints (orders 4, 8, 10, 12), and 42 lessons', () {
      expect(kCourseChapters.length, 14);

      final orders = kCourseChapters.map((c) => c.order).toList();
      expect(orders, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14]);

      final chapterIds = kCourseChapters.map((c) => c.id).toSet();
      expect(chapterIds.length, 14);
      expect(chapterIds.contains('ch13_pawn_endgames'), isTrue);
      expect(chapterIds.contains('ch14_rook_endgames'), isTrue);

      final checkpoints = kCourseChapters.where((c) => c.isCheckpoint).toList();
      expect(checkpoints.length, 4);
      expect(checkpoints.map((c) => c.order).toList(), [4, 8, 10, 12]);

      final lessons = kAllCourseLessons;
      expect(lessons.length, 42);
      expect(lessons.map((l) => l.id).toSet().length, 42);

      for (final ch in kCourseChapters) {
        expect(ch.lessons.length, 3, reason: 'Chapter ${ch.id} should have 3 lessons');
        for (final l in ch.lessons) {
          expect(l.chapterId, ch.id);
          expect(l.steps.length, inInclusiveRange(2, 4));
          expect(l.titleAr.trim(), isNotEmpty);
          expect(l.titleEn.trim(), isNotEmpty);
        }
      }
    });

    test('every lesson step FEN, highlightSquares, arrows, and expectedMovesUci are legal under dartchess', () {
      final errors = <String>[];
      for (final chapter in kCourseChapters) {
        for (final lesson in chapter.lessons) {
          for (var sIdx = 0; sIdx < lesson.steps.length; sIdx++) {
            final step = lesson.steps[sIdx];
            if (step.explanationAr.trim().isEmpty) {
              errors.add('${lesson.id} step $sIdx empty explanationAr');
            }
            if (step.explanationEn.trim().isEmpty) {
              errors.add('${lesson.id} step $sIdx empty explanationEn');
            }

            late Position pos;
            try {
              pos = Chess.fromSetup(Setup.parseFen(step.fen));
            } catch (e) {
              errors.add('${lesson.id} step $sIdx invalid FEN "${step.fen}": $e');
              continue;
            }
            if (pos.isGameOver) {
              errors.add('${lesson.id} step $sIdx starts already game over');
            }

            for (final sq in step.highlightSquares) {
              if (Square.parse(sq) == null) {
                errors.add('${lesson.id} step $sIdx invalid highlightSquare "$sq"');
              }
            }

            for (final arrow in step.arrows) {
              final parsed = Move.parse(arrow);
              if (arrow.length != 4 || parsed is! NormalMove) {
                errors.add('${lesson.id} step $sIdx invalid arrow "$arrow"');
              }
            }

            if (step.expectedMovesUci.isNotEmpty) {
              if (!step.expectedMovesUci.length.isOdd) {
                errors.add(
                  '${lesson.id} step $sIdx must have odd move count (got ${step.expectedMovesUci.length})',
                );
              }

              for (var mIdx = 0; mIdx < step.expectedMovesUci.length; mIdx++) {
                final uci = step.expectedMovesUci[mIdx];
                final move = Move.parse(uci);
                if (move == null) {
                  errors.add('${lesson.id} step $sIdx invalid UCI "$uci"');
                  break;
                }
                if (!pos.isLegal(move)) {
                  errors.add(
                    '${lesson.id} step $sIdx illegal move "$uci" at ply $mIdx (fen=${pos.fen})',
                  );
                  break;
                }
                pos = pos.playUnchecked(
                  move is NormalMove ? pos.normalizeMove(move) : move,
                );
              }
            }
          }
        }
      }
      expect(errors, isEmpty, reason: errors.join('\n'));
    });

    test('nextUnfinishedLesson tracks completion accurately', () {
      final first = nextUnfinishedLesson({});
      expect(first?.id, 'ch1_l1');

      final second = nextUnfinishedLesson({'ch1_l1'});
      expect(second?.id, 'ch1_l2');

      final allDone = {for (final l in kAllCourseLessons) l.id};
      expect(nextUnfinishedLesson(allDone), isNull);
    });
  });

  group('CoursesController interaction tests', () {
    test('handles wrong move, hint, multi-move opponent reply, and lesson/checkpoint completion', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({'settings_sound': false, 'settings_haptics': false});
      final prefs = await SharedPreferences.getInstance();

      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(coursesControllerProvider.notifier);

      // Load Checkpoint 1 Lesson 1 (2 steps, 1 move each)
      final cp1 = kCourseChapters.firstWhere((c) => c.order == 4);
      final lesson1 = cp1.lessons.first;
      ctrl.loadLesson(cp1, lesson1);

      var state = container.read(coursesControllerProvider);
      expect(state.lesson.id, lesson1.id);
      expect(state.stepIndex, 0);
      expect(state.stepCompleted, isFalse);

      // Wrong move
      await ctrl.onUserMove(Move.parse('c4b6')!);
      state = container.read(coursesControllerProvider);
      expect(state.wrongAttempt, isTrue);
      expect(state.stepCompleted, isFalse);

      // Hint
      ctrl.requestHint();
      state = container.read(coursesControllerProvider);
      expect(state.showHint, isTrue);
      expect(state.shapes, isNotEmpty);

      // Correct move for step 0
      await ctrl.onUserMove(Move.parse(lesson1.steps[0].expectedMovesUci[0])!);
      state = container.read(coursesControllerProvider);
      expect(state.stepCompleted, isTrue);
      expect(state.wrongAttempt, isFalse);

      // Advance to step 1
      ctrl.nextStep();
      state = container.read(coursesControllerProvider);
      expect(state.stepIndex, 1);
      expect(state.stepCompleted, isFalse);

      // Correct move for final step
      await ctrl.onUserMove(Move.parse(lesson1.steps[1].expectedMovesUci[0])!);
      state = container.read(coursesControllerProvider);
      expect(state.stepCompleted, isTrue);
      expect(state.lessonCompleted, isTrue);

      final stats = container.read(userStatsProvider);
      expect(stats.completedLessonIds.contains(lesson1.id), isTrue);
      expect(stats.completedCheckpointIds.contains(cp1.id), isTrue);
      expect(stats.xp, greaterThanOrEqualTo(lesson1.xpReward));

      // Test multi-move step with 320ms opponent reply (Chapter 5 Lesson 1 Step 0)
      final ch5 = kCourseChapters.firstWhere((c) => c.order == 5);
      ctrl.loadLesson(ch5, ch5.lessons.first);
      final moveFuture = ctrl.onUserMove(
        Move.parse(ch5.lessons.first.steps[0].expectedMovesUci[0])!,
      );
      state = container.read(coursesControllerProvider);
      expect(state.waitingForOpponent, isTrue);

      await moveFuture;
      state = container.read(coursesControllerProvider);
      expect(state.waitingForOpponent, isFalse);
      expect(state.moveCursor, 2);

      await ctrl.onUserMove(Move.parse(ch5.lessons.first.steps[0].expectedMovesUci[2])!);
      state = container.read(coursesControllerProvider);
      expect(state.stepCompleted, isTrue);
    });
  });

  group('Expanded Endgames dataset verification', () {
    test('contains 60 valid non-terminal endgame drills across all 5 categories', () {
      expect(kEndgameDrills.length, 60);
      expect(kEndgameDrills.map((d) => d.id).toSet().length, 60);

      const requiredIds = [
        'mate_kq_k',
        'mate_kr_k',
        'mate_k2r_k',
        'mate_k2b_k',
        'pawn_opposition_1',
        'pawn_breakthrough',
        'pawn_outside_passer',
        'pawn_stalemate_defense',
        'rook_lucena',
        'rook_philidor',
        'rook_cutoff',
        'rook_vs_pawn',
        'minor_knight_fork',
        'minor_opposite_bishops',
        'queen_vs_7th_pawn',
        'queen_perpetual',
        'pawn_triangulation',
        'pawn_protected_passer',
        'rook_behind_passer',
        'rook_back_rank_cutoff',
        'minor_knight_vs_pawns',
        'queen_vs_bishop_pawn',
      ];
      final allIds = kEndgameDrills.map((d) => d.id).toSet();
      for (final id in requiredIds) {
        expect(allIds.contains(id), isTrue, reason: 'Missing endgame $id');
      }

      for (final cat in kEndgameCategories) {
        expect(
          kEndgameDrills.where((d) => d.category == cat).length,
          greaterThanOrEqualTo(3),
          reason: 'Category $cat should have at least 3 drills',
        );
      }

      for (final drill in kEndgameDrills) {
        final pos = Chess.fromSetup(Setup.parseFen(drill.fen));
        expect(
          pos.isGameOver,
          isFalse,
          reason: 'Endgame ${drill.id} starts already game over',
        );
      }
    });
  });
}
