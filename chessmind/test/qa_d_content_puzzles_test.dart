import 'dart:convert';
import 'dart:io';

import 'package:chessmind/core/platform/platform_compat.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/data/puzzle_theme_catalog.dart';
import 'package:chessmind/data/puzzles_data.dart';
import 'package:chessmind/data/puzzles_database_loader.dart';
import 'package:chessmind/features/puzzles/puzzle_progress_store.dart';
import 'package:chessmind/features/puzzles/puzzles_controller.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _arabic = RegExp(r'[؀-ۿ]');

ChessPuzzle _p(String id, List<String> tags, {int rating = 1500}) => ChessPuzzle(
      id: id,
      fen: '6k1/5ppp/8/8/8/8/5PPP/3R2K1 b - - 0 1',
      movesUci: const ['g8h8', 'd1d8'],
      theme: tags.first,
      rating: rating,
      titleAr: 'ع',
      titleEn: 'e',
      hintAr: 'ع',
      hintEn: 'e',
      tags: tags,
    );

String _key(String fen, String moves) =>
    '${fen.split(' ').take(2).join(' ')}|${moves.split(' ').take(2).join(' ')}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QA-D puzzles: Lotus taxonomy shards', () {
    final manifest = jsonDecode(
      File('assets/data/puzzles/lotus_manifest.json').readAsStringSync(),
    ) as Map<String, dynamic>;

    test('manifest: 24 Lotus themes x 13 bands, provenance kept', () {
      expect(manifest['source'], 'lotus_chess_4.0.6');
      final themes = (manifest['themes'] as Map).keys.toSet();
      expect(themes, kLotusPuzzleThemes.toSet());
      expect(kLotusPuzzleThemes.length, 24);
      final bands = manifest['bands'] as Map<String, dynamic>;
      for (final t in kLotusPuzzleThemes) {
        final b = bands[t] as Map<String, dynamic>;
        // Every app rating bracket 400..3000 has Lotus puzzles for every theme
        // except intermezzo, which Lotus never ships below 600.
        for (final br in kRatingBrackets) {
          if (t == 'intermezzo' && br.id == '400_600') continue;
          // Low bands are thin in Lotus itself (5..60 per motif at 400-600).
          final min = br.id == '400_600' ? 0 : 15;
          expect((b[br.id] as num?) ?? 0, greaterThan(min), reason: '$t ${br.id}');
        }
        expect(
          b.values.fold<num>(0, (a, v) => a + (v as num)),
          (manifest['themes'] as Map)[t],
        );
      }
      // Missing-from-ChessMind themes are now present.
      for (final t in [
        'intermezzo',
        'capturingDefender',
        'exposedKing',
        'advancedPawn',
        'mate',
        'pawnEndgame',
        'rookEndgame',
        'bishopEndgame',
        'knightEndgame',
        'queenEndgame',
        'queenRookEndgame',
      ]) {
        expect(themes, contains(t));
      }
    });

    test('every shard row is tagged, sourced and replays legally (sampled)', () {
      for (final t in kLotusPuzzleThemes) {
        final bytes = File('assets/data/puzzles/lotus_$t.tsv.gz').readAsBytesSync();
        final lines = const LineSplitter()
            .convert(utf8.decode(gzipDecodeBytes(bytes)))
            .where((l) => l.isNotEmpty)
            .toList();
        expect(lines.length, (manifest['themes'] as Map)[t]);
        for (final l in lines) {
          final cols = l.split('\t');
          expect(cols.length, 6);
          expect(cols[5], 'lotus_chess_4.0.6');
          expect(cols[4].split(' ').first, t);
        }
        final puzzles = decodeLotusShardBytes(bytes, t);
        expect(puzzles.length, lines.length, reason: t);
        expect(puzzles.map((p) => p.id).toSet().length, puzzles.length, reason: t);
        for (var i = 0; i < puzzles.length; i += 97) {
          final p = puzzles[i];
          expect(p.theme, t);
          expect(_arabic.hasMatch(p.titleAr), isTrue);
          Position pos = Chess.fromSetup(Setup.parseFen(p.fen));
          for (final uci in p.movesUci) {
            final m = pos.normalizeMove(Move.parse(uci)! as NormalMove);
            expect(pos.isLegal(m), isTrue, reason: '${p.id} $uci');
            pos = pos.play(m);
          }
        }
      }
    });

    test('dedupe: a Lotus row identical to a CC0 puzzle reuses its id', () {
      final cc0 = <String, String>{};
      for (final l in const LineSplitter().convert(utf8.decode(gzipDecodeBytes(
        File('assets/data/puzzles_cc0.tsv.gz').readAsBytesSync(),
      )))) {
        final c = l.split('\t');
        if (c.length >= 5) cc0[_key(c[1], c[2])] = c[0];
      }
      var shared = 0;
      for (final t in ['fork', 'pin', 'mate']) {
        for (final l in const LineSplitter().convert(utf8.decode(gzipDecodeBytes(
          File('assets/data/puzzles/lotus_$t.tsv.gz').readAsBytesSync(),
        )))) {
          final c = l.split('\t');
          if (c.length < 5) continue;
          final existing = cc0[_key(c[1], c[2])];
          if (existing != null) {
            shared++;
            expect(c[0], existing);
          }
        }
      }
      expect(shared, greaterThan(0));
    });

    test('mergePuzzleLists keeps first occurrence and drops duplicate ids', () {
      final a = [_p('x1', ['fork']), _p('x2', ['pin'])];
      final b = [_p('x2', ['pin']), _p('x3', ['skewer'])];
      expect(mergePuzzleLists(a, b).map((p) => p.id), ['x1', 'x2', 'x3']);
    });

    test('Lotus theme query returns the theme within the rating band', () async {
      final db = PuzzlesDatabase.fallback;
      final list = await db.queryAsync(
        theme: 'intermezzo',
        minElo: 1400,
        maxElo: 1600,
      );
      expect(list, isNotEmpty);
      expect(list.every((p) => p.rating >= 1400 && p.rating <= 1600), isTrue);
      expect(list.every((p) => p.effectiveTags.contains('intermezzo')), isTrue);
      // Cached shard is then visible to the synchronous query as well.
      expect(db.query(theme: 'intermezzo'), isNotEmpty);
    });
  });

  group('QA-D puzzle theme catalog', () {
    test('catalog is a bilingual superset of Lotus and the CC0 chips', () {
      final ids = kPuzzleThemeCatalog.map((t) => t.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(ids, containsAll(kLotusPuzzleThemes));
      expect(ids, containsAll(kAll24PuzzleThemes));
      for (final t in kPuzzleThemeCatalog) {
        expect(_arabic.hasMatch(t.titleAr), isTrue, reason: t.id);
        expect(_arabic.hasMatch(t.teachAr), isTrue, reason: t.id);
        expect(t.titleEn.trim(), isNotEmpty);
        expect(t.teachEn.trim(), isNotEmpty);
      }
    });

    test('aliases and primary motif mapping', () {
      expect(canonicalPuzzleTheme('backRank'), 'backRankMate');
      expect(canonicalPuzzleTheme('discoveredCheck'), 'discoveredAttack');
      expect(canonicalPuzzleTheme('short'), isNull);
      expect(primaryCatalogTheme(['advancedPawn', 'pin']), 'pin');
      expect(primaryCatalogTheme(['endgame', 'rookEndgame']), 'rookEndgame');
      expect(primaryCatalogTheme(['crushing', 'long']), isNull);
      expect(puzzleThemeTitle('intermezzo', true), 'النقلة البينية');
      expect(puzzleThemeTitle('capturingDefender', false), 'Capturing the Defender');
    });
  });

  group('QA-D Weakness Radar + daily puzzle persistence', () {
    test('pickWeakestThemes ranks by smoothed success rate', () {
      final stats = {
        'fork': const ThemeStat(attempts: 10, solved: 9),
        'pin': const ThemeStat(attempts: 10, solved: 2),
        'skewer': const ThemeStat(attempts: 5, solved: 1),
        'mate': const ThemeStat(attempts: 8, solved: 4),
        'intermezzo': const ThemeStat(attempts: 1, solved: 0), // too few
      };
      final pick = pickWeakestThemes(stats);
      expect(pick.dataDriven, isTrue);
      expect(pick.themes, ['pin', 'skewer', 'mate']);
    });

    test('thin history is padded with core motifs', () {
      final pick = pickWeakestThemes({
        'fork': const ThemeStat(attempts: 4, solved: 1),
        'intermezzo': const ThemeStat(attempts: 1, solved: 0),
      });
      expect(pick.dataDriven, isFalse);
      expect(pick.themes.length, 3);
      expect(pick.themes.take(2), ['fork', 'intermezzo']);
      expect(pickWeakestThemes(const {}).themes, ['fork', 'pin', 'skewer']);
    });

    test('interleaveThemeBuckets alternates themes and skips duplicates', () {
      final out = interleaveThemeBuckets([
        [_p('a1', ['fork']), _p('a2', ['fork']), _p('a3', ['fork'])],
        [_p('a1', ['fork']), _p('b1', ['pin'])],
        [_p('c1', ['mate'])],
      ], perTheme: 2);
      expect(out.map((p) => p.id), ['a1', 'b1', 'c1', 'a2']);
    });

    test('rated attempts are recorded per theme and persisted', () async {
      SharedPreferences.setMockInitialValues({
        'settings_sound': false,
        'settings_haptics': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      final n = container.read(puzzleThemeStatsProvider.notifier);
      n.recordPuzzle(_p('q1', ['fork', 'short', 'backRank']), solvedCleanly: true);
      n.recordPuzzle(_p('q2', ['fork']), solvedCleanly: false);
      final st = container.read(puzzleThemeStatsProvider);
      expect(st['fork']!.attempts, 2);
      expect(st['fork']!.solved, 1);
      expect(st['backRankMate']!.attempts, 1);
      expect(st.containsKey('short'), isFalse);

      final c2 = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c2.dispose);
      expect(c2.read(puzzleThemeStatsProvider)['fork']!.attempts, 2);
    });

    test('weakness session hides the motif and survives next/retry', () async {
      SharedPreferences.setMockInitialValues({
        'settings_sound': false,
        'settings_haptics': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      final ctrl = container.read(puzzlesControllerProvider.notifier);
      final session = kChessPuzzles.take(6).toList();
      ctrl.startWeaknessSession(session, const ['fork', 'pin', 'skewer']);
      var st = container.read(puzzlesControllerProvider);
      expect(st.isWeaknessSession, isTrue);
      expect(st.hideMotifTitle, isTrue);
      expect(st.currentPuzzle.id, session.first.id);
      ctrl.nextPuzzle();
      st = container.read(puzzlesControllerProvider);
      expect(st.isWeaknessSession, isTrue);
      expect(st.currentPuzzle.id, session[1].id);
      await ctrl.showSolution();
      st = container.read(puzzlesControllerProvider);
      expect(st.hideMotifTitle, isFalse); // revealed after solving
      // The rated (failed) attempt fed the per-theme stats.
      expect(container.read(puzzleThemeStatsProvider), isNotEmpty);
      ctrl.exitWeaknessSession();
      expect(container.read(puzzlesControllerProvider).isWeaknessSession, isFalse);
    });

    test('daily puzzle completion is persisted with a streak', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      final n = container.read(dailyPuzzleProgressProvider.notifier);
      final d1 = DateTime(2026, 12, 10, 9);
      final d2 = DateTime(2026, 12, 11, 20);
      n.markDone('p1', solvedCleanly: true, now: d1);
      n.markDone('p2', solvedCleanly: false, revealed: true, now: d2);
      // A second result on the same day does not overwrite the first.
      n.markDone('p3', solvedCleanly: true, now: d2);
      final st = container.read(dailyPuzzleProgressProvider);
      expect(st.isDoneOn(d2), isTrue);
      expect(st.puzzleId, 'p2');
      expect(st.revealed, isTrue);
      expect(st.solvedCleanly, isFalse);
      expect(st.streak, 2);

      final c2 = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c2.dispose);
      final restored = c2.read(dailyPuzzleProgressProvider);
      expect(restored.isDoneOn(d2), isTrue);
      expect(restored.streak, 2);
      expect(restored.isDoneOn(DateTime(2026, 12, 12)), isFalse);
    });

    test('solving the daily puzzle in the controller marks it done', () async {
      SharedPreferences.setMockInitialValues({
        'settings_sound': false,
        'settings_haptics': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      final ctrl = container.read(puzzlesControllerProvider.notifier);
      ctrl.openCustomPuzzle(kChessPuzzles.first, isDaily: true);
      expect(container.read(puzzlesControllerProvider).hideMotifTitle, isTrue);
      await ctrl.showSolution();
      final d = container.read(dailyPuzzleProgressProvider);
      expect(d.isDoneOn(DateTime.now()), isTrue);
      expect(d.puzzleId, kChessPuzzles.first.id);
      expect(d.revealed, isTrue);
    });
  });
}
