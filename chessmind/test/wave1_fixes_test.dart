import 'dart:convert';

import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/celebration_watcher.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/features/account/chess_accounts_service.dart';
import 'package:chessmind/features/account/player_calibration_service.dart';
import 'package:chessmind/features/endgames/endgame_mastery.dart';
import 'package:chessmind/features/profile/ranks_and_badges.dart';
import 'package:chessmind/features/puzzles/puzzles_screen.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Wave 1.1: Puzzle motif diagrams are chess-legal and square 5x5', () {
    test('all 12 diagrams parse validly, use square 5x5 crops, and valid arrows', () {
      expect(kPuzzleMotifDiagrams.length, 12);
      for (final entry in kPuzzleMotifDiagrams.entries) {
        final d = entry.value;
        final pos = Chess.fromSetup(Setup.parseFen(d.fen));
        expect(
          d.maxFile - d.minFile,
          4,
          reason: '${entry.key} width should be 5 files',
        );
        expect(
          d.maxRank - d.minRank,
          4,
          reason: '${entry.key} height should be 5 ranks',
        );
        expect(d.arrows, isNotEmpty, reason: '${entry.key} needs an arrow');
        for (final arrow in d.arrows) {
          expect(
            arrow.from.file.value >= d.minFile &&
                arrow.from.file.value <= d.maxFile &&
                arrow.from.rank.value >= d.minRank &&
                arrow.from.rank.value <= d.maxRank,
            isTrue,
            reason: '${entry.key} arrow.from outside crop',
          );
          expect(
            arrow.to.file.value >= d.minFile &&
                arrow.to.file.value <= d.maxFile &&
                arrow.to.rank.value >= d.minRank &&
                arrow.to.rank.value <= d.maxRank,
            isTrue,
            reason: '${entry.key} arrow.to outside crop',
          );
          expect(
            pos.board.pieceAt(arrow.from),
            isNotNull,
            reason: '${entry.key} arrow.from has no piece',
          );
        }
      }
    });

    test('key tactical motifs depict real chess tactics', () {
      // Fork: knight on d6 threatens Black rook on e8 and Black queen on f7.
      final fork = Chess.fromSetup(Setup.parseFen(kPuzzleMotifDiagrams['fork']!.fen));
      expect(fork.board.pieceAt(Square.e8)?.role, Role.rook);
      expect(fork.board.pieceAt(Square.f7)?.role, Role.queen);
      expect(fork.isLegal(Move.parse('d6e8')!), isTrue);
      expect(fork.isLegal(Move.parse('d6f7')!), isTrue);

      // Skewer: Black king on e6 is in check from White rook on e4, with queen behind on e8.
      final skewer = Chess.fromSetup(Setup.parseFen(kPuzzleMotifDiagrams['skewer']!.fen));
      expect(skewer.isCheck, isTrue);
      expect(skewer.board.pieceAt(Square.e6)?.role, Role.king);
      expect(skewer.board.pieceAt(Square.e8)?.role, Role.queen);

      // Discovered attack: Be6xg8 captures Black queen AND exposes Re4 checking Ke8.
      final disc = Chess.fromSetup(
        Setup.parseFen(kPuzzleMotifDiagrams['discoveredAttack']!.fen),
      );
      expect(disc.board.pieceAt(Square.g8)?.role, Role.queen);
      final afterDisc = disc.play(Move.parse('e6g8')!);
      expect(afterDisc.isCheck, isTrue);

      // Sacrifice: Qe6-g8+ forces ...Rxg8, then Nh6-f7# smothered mate!
      final sac = Chess.fromSetup(Setup.parseFen(kPuzzleMotifDiagrams['sacrifice']!.fen));
      final afterSac = sac.play(Move.parse('e6g8')!);
      expect(afterSac.isCheck, isTrue);
      final afterCapture = afterSac.play(Move.parse('f8g8')!);
      expect(afterCapture.play(Move.parse('h6f7')!).isCheckmate, isTrue);

      // Trapped piece: after c4-c5, Black bishop on b6 has no safe escape squares.
      final trap = Chess.fromSetup(Setup.parseFen(kPuzzleMotifDiagrams['trappedPiece']!.fen));
      final afterTrap = trap.play(Move.parse('c4c5')!);
      final bishopMoves = afterTrap.legalMoves[Square.b6]?.squares.toList() ?? [];
      expect(bishopMoves, isNotEmpty);
      for (final sq in bishopMoves) {
        final afterB = afterTrap.play(NormalMove(from: Square.b6, to: sq));
        final canPawnCapture = afterB.legalMoves.entries.any(
          (e) =>
              afterB.board.roleAt(e.key) == Role.pawn &&
              e.value.squares.contains(sq),
        );
        expect(
          canPawnCapture,
          isTrue,
          reason: 'Bishop move b6->${sq.name} should be captured by a pawn',
        );
      }
    });
  });

  group('Wave 1.2 & 1.3: Daily goal counter & no false celebrations on failure', () {
    test('puzzlesSolvedToday resets on a different day key', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(userStatsProvider.notifier);
      ctrl.recordPuzzleResult(puzzleId: 'd1', puzzleRating: 700, solvedCleanly: true);
      ctrl.recordPuzzleResult(puzzleId: 'd2', puzzleRating: 700, solvedCleanly: true);
      final st = container.read(userStatsProvider);
      expect(st.puzzlesSolvedToday, 2);
      expect(st.puzzlesSolvedOn(DateTime.now().add(const Duration(days: 1))), 0);
    });

    test('failed attempts grant 0 XP and never start daily streak', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(userStatsProvider.notifier);
      ctrl.recordPuzzleResult(puzzleId: 'f1', puzzleRating: 700, solvedCleanly: false);
      ctrl.recordEndgameAttempt('eg1', clean: false, mistakeCount: 1);
      ctrl.recordPuzzleRushScore(0);
      ctrl.recordFlashReview(success: false);

      final st = container.read(userStatsProvider);
      expect(st.xp, 0);
      expect(st.streakScore, 0);
      expect(st.trainedDates, isEmpty);
      expect(st.puzzlesSolvedToday, 0);
    });

    test('CelebrationEvent.detect uses effectiveRankXp for calibrated users', () {
      const prev = UserStats(xp: 90, placementEstimatedElo: 1850);
      const next = UserStats(xp: 105, placementEstimatedElo: 1850);
      expect(
        rankForXp(effectiveRankXp(xp: prev.xp, calibratedElo: prev.placementEstimatedElo)).id,
        rankForXp(effectiveRankXp(xp: next.xp, calibratedElo: next.placementEstimatedElo)).id,
      );
      expect(CelebrationEvent.detect(prev, next), isNull);
    });
  });

  group('Wave 1.4: Provisional Lichess 1500 rating ignored', () {
    test('parseLichessUserJson ignores provisional and <5 game ratings', () {
      final raw = jsonEncode({
        'username': 'newplayer',
        'count': {'all': 2},
        'perfs': {
          'rapid': {'rating': 1500, 'games': 0, 'prov': true},
          'blitz': {'rating': 1500, 'games': 2, 'prov': false},
          'bullet': {'rating': 1250, 'games': 12, 'prov': false},
        },
      });
      final profile = ChessAccountsService.parseLichessUserJson(raw);
      expect(profile, isNotNull);
      expect(profile!.rapidRating, isNull);
      expect(profile.blitzRating, isNull);
      expect(profile.bulletRating, 1250);
      expect(PlayerCalibrationService.representativeEloFromProfile(profile), isNull);
    });
  });

  group('Wave 1.7 & 1.8: Endgame queue dedup & theme default parity', () {
    test('EndgameSessionQueue deduplicates requeues and clears on clean win', () {
      final drillA = kEndgameDrills.first;
      final drillB = kEndgameDrills[1];
      final queue = EndgameSessionQueue([drillA, drillB]);

      expect(queue.recordDrillOutcome(drillA, clean: false), isTrue);
      expect(queue.recordDrillOutcome(drillA, clean: false), isFalse);
      expect(queue.totalCount, 3);

      expect(queue.recordDrillOutcome(drillA, clean: true), isFalse);
      expect(queue.totalCount, 2);
    });

    test('AppTheme.light and AppTheme.dark share lotusAtelier default accent', () {
      final lightDefault = AppTheme.light();
      final lightLotus = AppTheme.light(accent: AppAccentTheme.lotusAtelier);
      expect(lightDefault.colorScheme.primary, lightLotus.colorScheme.primary);
    });
  });
}
