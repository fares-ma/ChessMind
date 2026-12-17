import 'dart:convert';
import 'dart:io';

import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/network/chessmind_api_client.dart';
import 'package:chessmind/core/services/daily_reminder_service.dart';
import 'package:chessmind/core/services/external_ai_coach_service.dart';
import 'package:chessmind/core/services/syzygy_tablebase_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:chessmind/data/eco_database_loader.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/data/lotus_courses_loader.dart';
import 'package:chessmind/data/sample_games_data.dart';
import 'package:chessmind/features/profile/player_rarity.dart';
import 'package:chessmind/features/review/online_import_service.dart';
import 'package:chessmind/features/review/review_screen.dart';
import 'package:chessmind/features/train/board_vision_and_rank_screen.dart';
import 'package:chessmind/features/train/mistake_flashcards_screen.dart';
import 'package:chessmind/features/train/mistake_flashcards_service.dart';
import 'package:chessmind/features/train/placement_and_roadmap.dart';
import 'package:chessmind/features/train/placement_test_screen.dart';
import 'package:chessmind/features/train/playout_and_position_lab_screen.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v6.0 Smart Features & Telemetry Studio', () {
    test('Placement Test Elo calibration & 90-day Elo projection boundaries', () {
      expect(PlacementTestHelper.estimateElo(-1), 100);
      expect(PlacementTestHelper.estimateElo(0), 100);
      expect(PlacementTestHelper.estimateElo(3), 850);
      expect(PlacementTestHelper.estimateElo(5), 1350);
      expect(PlacementTestHelper.estimateElo(99), 1950);

      final proj = SkillCalibrator.computeEloProjection(
        currentElo: 1210,
        completedItems: 10,
        totalItems: 40,
        lessonsPerDay: 0,
      );
      expect(proj.lessonsPerDay, 1);
      expect(proj.targetElo, 1500);
      expect(proj.estimatedWeeks, inInclusiveRange(2, 16));
      expect(kLearningRoadmapStages.length, 6);
    });

    test('3-box Mistake Flashcards state transitions & canonical key', () {
      const fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
      expect(
        ChessMindApiClient.normalizeMistakeKey(fen, 'E7E5'),
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -|e7e5',
      );

      var card = const PersonalMistakeCard(
        id: 'tmp',
        sourceTitle: 'Test',
        fen: fen,
        bestMoveUci: 'e7e5',
        playedUci: 'a7a6',
        playedSan: 'a6',
        bestSan: 'e5',
        explanationAr: 'الوسط',
        explanationEn: 'Center',
        centipawnLoss: 150,
        addedAtIso: '2026-12-01T00:00:00Z',
        updatedAtIso: '2026-12-01T00:00:00Z',
      );

      card = card.recordAttempt(false);
      expect(card.bucket, MistakeBucket.mistake);
      expect(card.points, 0);

      card = card.recordAttempt(true);
      expect(card.bucket, MistakeBucket.unsure);
      expect(card.points, 2);

      card = card.recordAttempt(true);
      card = card.recordAttempt(true);
      card = card.recordAttempt(true);
      expect(card.points, 6);
      expect(card.bucket, MistakeBucket.mastered);

      // Relapse back to Mistake on error
      card = card.recordAttempt(false);
      expect(card.bucket, MistakeBucket.mistake);
      expect(card.points, 4);
    });

    test('6-tier Spectral Rarity 3-criterion gate & Forgiving Streak (+1/-1)', () {
      expect(
        PlayerRarityCalculator.compute(
          totalGames: 0,
          streakScore: 0,
          masteryPointsTotal: 0,
        ).key,
        'base',
      );
      expect(
        PlayerRarityCalculator.compute(
          totalGames: 3,
          streakScore: 2,
          masteryPointsTotal: 6,
        ).key,
        'bronze',
      );
      expect(
        PlayerRarityCalculator.compute(
          totalGames: 60,
          streakScore: 30,
          masteryPointsTotal: 120,
        ).key,
        'prismatic',
      );

      expect(
        PlayerRarityCalculator.computeForgivingStreak(
          currentScore: 5,
          lastTrainedDateKey: '2026-11-29',
          todayDateKey: '2026-12-01',
        ),
        4,
      );
      expect(
        PlayerRarityCalculator.computeForgivingStreak(
          currentScore: 5,
          lastTrainedDateKey: '2026-01-01',
          todayDateKey: '2026-12-01',
        ),
        0,
      );
    });

    test('Deep online analytics computes Strongest/Weakest opening, Rivals, and 90d Elo gain', () {
      final games = [
        const OnlineImportedGame(
          id: '1',
          source: 'lichess',
          white: 'Fares',
          black: 'RivalA',
          whiteRating: 1400,
          blackRating: 1480,
          result: '1-0',
          timeClass: 'rapid',
          openingName: 'Italian Game: Giuoco Piano',
          playedAtIso: '2026-12-01T10:00:00Z',
          pgn: '1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 1-0',
          moveCount: 3,
        ),
        const OnlineImportedGame(
          id: '2',
          source: 'lichess',
          white: 'Fares',
          black: 'RivalA',
          whiteRating: 1410,
          blackRating: 1490,
          result: '1-0',
          timeClass: 'rapid',
          openingName: 'Italian Game: Two Knights',
          playedAtIso: '2026-12-01T11:00:00Z',
          pgn: '1. e4 e5 2. Nf3 Nc6 3. Bc4 Nf6 1-0',
          moveCount: 3,
        ),
        const OnlineImportedGame(
          id: '3',
          source: 'lichess',
          white: 'RivalB',
          black: 'Fares',
          whiteRating: 1420,
          blackRating: 1405,
          result: '1-0',
          timeClass: 'rapid',
          openingName: 'Sicilian Defense: Najdorf',
          playedAtIso: '2026-12-01T12:00:00Z',
          pgn: '1. e4 c5 2. Nf3 d6 1-0',
          moveCount: 2,
        ),
        const OnlineImportedGame(
          id: '4',
          source: 'lichess',
          white: 'RivalB',
          black: 'Fares',
          whiteRating: 1430,
          blackRating: 1400,
          result: '1-0',
          timeClass: 'rapid',
          openingName: 'Sicilian Defense: Dragon',
          playedAtIso: '2026-12-01T13:00:00Z',
          pgn: '1. e4 c5 2. Nf3 d6 1-0',
          moveCount: 2,
        ),
      ];

      final res = OnlineAnalyticsExtension.analyzeGames(games, username: 'Fares');
      expect(res.strongestOpening?.name, 'Italian Game');
      expect(res.weakestOpening?.name, 'Sicilian Defense');
      expect(res.expectedEloGain90Days, greaterThanOrEqualTo(55));
      expect(res.longestWinStreak, 2);
      expect(res.rivals.length, 2);
      expect(res.bestWins.first.opponentRating, 1490);
    });

    test('TutorialBoardState handles kingless Lotus FEN (move_four_times)', () {
      var board = TutorialBoardState.fromFen('8/8/8/8/4R3/8/8/8 w - - 0 0');
      expect(board.isTutorialKingless, isTrue);
      final m1 = Move.parse('e4e8')!;
      expect(board.isLegalMove(m1), isTrue);
      board = board.playMove(m1, keepSideIfOpponentHasNoPieces: true);
      expect(board.sideToMove, Side.white);
      expect(board.isLegalMove(Move.parse('e8a8')!), isTrue);
    });

    test('Syzygy >7 piece guard & RankTestDeck & AI Coach empty key guard', () async {
      expect(SyzygyTablebaseService.pieceCount(Chess.initial.fen), 32);
      expect(
        SyzygyTablebaseService.pieceCount('8/8/8/8/8/4k3/4P3/4K3 w - - 0 1'),
        3,
      );
      final syz = SyzygyTablebaseService(ChessMindApiClient());
      expect(await syz.probe(Chess.initial.fen), isNull);

      final deck = buildRankTestDeck();
      expect(deck.length, greaterThanOrEqualTo(5));

      final coach = ExternalAiCoachService();
      final reply = await coach.askCoach(
        provider: ExternalAiProvider.gemini,
        apiKey: '',
        context: AiCoachPositionContext(fen: Chess.initial.fen, isArabic: false),
        question: 'Explain',
      );
      expect(reply.success, isFalse);

      final reminder = DailyReminderService();
      expect(await reminder.scheduleDaily(hour: 25, isArabic: true), isTrue);
    });

    test('Royal Slate & Emerald palette & /v1/sync preserves local UserStats on 403', () async {
      expect(AppColors.darkBg.toARGB32(), 0xFF0D1117);
      expect(AppColors.lightBg.toARGB32(), 0xFFF7F6F3);
      expect(AppColors.emerald.toARGB32(), 0xFF0F8A65);
      expect(AppColors.sky.toARGB32(), 0xFF38BDF8);

      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((req) async {
          if (req.uri.path == '/v1/health') {
            req.response.statusCode = 200;
            req.response.headers.contentType = ContentType.json;
            req.response.write(jsonEncode({
              'status': 'ok',
              'version': '1.0.0',
              'stockfish_ready': true,
              'stockfish_version': 'Stockfish 17',
              'puzzles_count': 183954,
              'openings_count': 250000,
              'syzygy_cached_count': 0,
              'active_analyses': 0,
              'max_concurrent_analyses': 2,
            }));
          } else {
            req.response.statusCode = 403;
            req.response.headers.contentType = ContentType.json;
            req.response.write(jsonEncode({
              'error': {'code': 'AUTH_INVALID', 'message': 'Invalid key'},
            }));
          }
          await req.response.close();
        });

        try {
          SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
          final prefs = await SharedPreferences.getInstance();
          final container = ProviderContainer(
            overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          );
          addTearDown(container.dispose);

          container.read(settingsProvider.notifier).setServerConfig(
                baseUrl: 'http://127.0.0.1:${server.port}',
                apiKey: 'wrong-key',
              );
          container.read(userStatsProvider.notifier).addXp(500);

          final health = await container.read(chessMindApiClientProvider).getHealth();
          expect(health.success, isTrue);
          expect(health.data?.puzzlesCount, 183954);

          final syncRes = await container.read(userStatsProvider.notifier).syncNow();
          expect(syncRes.success, isFalse);
          expect(syncRes.error?.httpStatus, 403);
          expect(container.read(userStatsProvider).xp, 500);
        } finally {
          await server.close(force: true);
        }
      }, _RealHttpOverrides());
    });

    test('LotusCoursesDatabase, Endgames_60, and MasterGames_17 load from assets', () async {
      final db = await LotusCoursesDatabase.loadFromAssets();
      expect(db.totalChapters, 14);
      expect(db.totalSections, 42);
      expect(db.totalLessons, 162);
      expect(db.totalSnippets, 5297);
      expect(db.totalQuizzes, 148);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final eg = await container.read(endgamesDatabaseProvider.future);
      expect(eg.length, greaterThanOrEqualTo(60));
      final mg = await container.read(masterGamesDatabaseProvider.future);
      expect(mg.length, greaterThanOrEqualTo(17));
    });

    testWidgets('All ported v6.0 screens render with zero overflow', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        'settings_locale': 'ar',
        'settings_sound': false,
        'settings_haptics': false,
      });
      final prefs = await SharedPreferences.getInstance();

      for (final screen in const <Widget>[
        PlacementTestScreen(),
        LearningRoadmapScreen(),
        PlayoutScreen(),
        PositionAnalyzerScreen(),
        BoardVisionScreen(),
        RankTestScreen(),
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              chessEngineProvider.overrideWithValue(LocalDartEngineService()),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: screen,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
      'BoardVision touch overlay stays LTR (a-file left, h-file right) under Arabic RTL',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({
          'settings_locale': 'ar',
          'settings_sound': false,
          'settings_haptics': false,
        });
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: const Directionality(
                textDirection: TextDirection.rtl,
                child: BoardVisionScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final a1Center = tester.getCenter(find.byKey(const ValueKey('board_vision_a1')));
        final h1Center = tester.getCenter(find.byKey(const ValueKey('board_vision_h1')));
        final a8Center = tester.getCenter(find.byKey(const ValueKey('board_vision_a8')));
        expect(a1Center.dx, lessThan(h1Center.dx));
        expect(a8Center.dy, lessThan(a1Center.dy));
      },
    );

    test(
      '/v1/sync emits exact 27 OpenAPI settings keys, UTC Z timestamps, chesscom mode, and applies merged state preserving secrets',
      () async {
        SharedPreferences.setMockInitialValues({
          'settings_locale': 'ar',
          'settings_lichess_token': 'secret-lichess-tok',
          'settings_ai_api_key': 'secret-ai-key',
          'openings_custom_lines': jsonEncode([
            {
              'id': 'custom_1',
              'eco': 'B20',
              'nameAr': 'صقلي خاص',
              'nameEn': 'My Sicilian',
              'side': 'b',
              'category': 'semiOpen',
              'movesUci': ['e2e4', 'c7c5'],
              'movesSan': ['e4', 'c5'],
              'ideaAr': 'فكرة',
              'ideaEn': 'Idea',
              'keyTrapAr': '',
              'keyTrapEn': '',
              'difficulty': 2,
              'isCustom': true,
            },
          ]),
        });
        final prefs = await SharedPreferences.getInstance();
        final container = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        );
        addTearDown(container.dispose);

        final statsCtrl = container.read(userStatsProvider.notifier);
        statsCtrl.saveGame(
          const SavedGame(
            id: 'g_chesscom_1',
            title: 'Online Game',
            white: 'Me',
            black: 'Rival',
            result: '1-0',
            pgn: '1. e4 e5 1-0',
            playedAtIso: '2026-12-01T10:00:00',
            mode: 'chess.com',
            moveCount: 2,
          ),
        );

        final payload = statsCtrl.buildSyncStatePayload();
        final settingsMap = payload['settings'] as Map<String, dynamic>;
        const expected27Keys = <String>{
          'updated_at',
          'locale',
          'theme_preference',
          'board_theme',
          'piece_style',
          'text_size',
          'sound_enabled',
          'haptics_enabled',
          'show_coordinates',
          'show_eval_bar',
          'puzzle_retry_after_mistake',
          'voice_coach_enabled',
          'voice_auto_read',
          'reduce_motion',
          'blindfold_training',
          'adaptive_puzzles',
          'cloud_eval_enabled',
          'daily_reminder_enabled',
          'daily_reminder_hour',
          'has_completed_onboarding',
          'preferred_focus',
          'active_online_platform',
          'lichess_username',
          'chesscom_username',
          'ai_provider',
          'ai_model',
          'ai_custom_endpoint',
          'play_mode',
          'display_name',
        };
        expect(settingsMap.keys.toSet(), expected27Keys);
        expect((settingsMap['updated_at'] as String).endsWith('Z'), isTrue);
        expect(
          DateTime.parse(settingsMap['updated_at'] as String),
          DateTime.utc(1970),
        );

        final savedGames =
            (payload['profile_stats'] as Map<String, dynamic>)['saved_games']
                as List<dynamic>;
        expect(savedGames.length, 1);
        final g0 = savedGames.first as Map<String, dynamic>;
        expect(g0['mode'], 'chesscom');
        expect((g0['played_at'] as String).endsWith('Z'), isTrue);
        expect((g0['updated_at'] as String).endsWith('Z'), isTrue);

        final customLines = payload['custom_lines'] as List<dynamic>;
        expect(customLines.length, 1);
        expect((customLines.first as Map)['category'], 'semi_open');

        // Seed a local mistake card that server marks deleted=true
        const delFen =
            'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
        final delKey = ChessMindApiClient.normalizeMistakeKey(delFen, 'e7e5');
        statsCtrl.upsertMistakeCard(
          PersonalMistakeCard(
            id: delKey,
            sourceTitle: 'Old',
            fen: delFen,
            bestMoveUci: 'e7e5',
            playedUci: 'a7a6',
            playedSan: 'a6',
            bestSan: 'e5',
            explanationAr: 'شرح',
            explanationEn: 'Exp',
            centipawnLoss: 150,
            addedAtIso: '2026-12-01T00:00:00Z',
            updatedAtIso: '2026-12-01T00:00:00Z',
          ),
        );

        await statsCtrl.applyMergedServerState({
          'xp': 999,
          'repertoire_ids': ['sicilian_najdorf'],
          'learned_lines': {
            'sicilian_najdorf': {
              'line_id': 'sicilian_najdorf',
              'repetitions': 3,
              'interval_days': 6,
              'ease_factor': 2.6,
              'next_due_utc': 1796100000,
              'total_reviews': 4,
              'correct_reviews': 3,
              'mastery_points': 7,
              'lotus_updated_at': '2026-12-01T12:00:00Z',
              'sm2_updated_at': '2026-12-01T12:00:00Z',
              'deleted': false,
            },
          },
          'custom_lines': [
            {
              'id': 'srv_custom_2',
              'eco': 'C50',
              'name_ar': 'إيطالي من السيرفر',
              'name_en': 'Server Italian',
              'player_side': 'w',
              'category': 'open',
              'moves_uci': ['e2e4', 'e7e5'],
              'moves_san': ['e4', 'e5'],
              'deleted': false,
            },
          ],
          'line_notes': {
            'sicilian_najdorf': {
              'text': 'Push e5 early',
              'updated_at': '2026-12-01T12:00:00Z',
              'deleted': false,
            },
          },
          'mistake_cards': {
            delKey: {
              'id': delKey,
              'fen': delFen,
              'best_move_uci': 'e7e5',
              'deleted': true,
              'updated_at': '2026-12-01T13:00:00Z',
            },
          },
          'profile_stats': {
            'puzzle_elo': 1420,
            'saved_games': [
              {
                'id': 'srv_game_1',
                'title': 'Synced Game',
                'white': 'A',
                'black': 'B',
                'result': '1-0',
                'pgn': '1. d4 d5 1-0',
                'played_at': '2026-12-01T14:00:00Z',
                'mode': 'lichess',
                'move_count': 2,
                'updated_at': '2026-12-01T14:00:00Z',
                'deleted': false,
              },
            ],
          },
          'settings': {
            'locale': 'en',
            'theme_preference': 'light',
            'show_eval_bar': false,
            'blindfold_training': true,
            'updated_at': '2026-12-01T15:00:00Z',
          },
        }, '2026-12-01T15:00:00Z');

        final mergedStats = container.read(userStatsProvider);
        expect(mergedStats.xp, 999);
        expect(mergedStats.mistakeCards.containsKey(delKey), isFalse);
        expect(
          mergedStats.savedGames.any((g) => g.id == 'srv_game_1'),
          isTrue,
        );
        expect(
          prefs.getStringList('openings_repertoire_ids'),
          contains('sicilian_najdorf'),
        );
        expect(
          jsonDecode(prefs.getString('openings_sm2_cards')!),
          contains('sicilian_najdorf'),
        );
        expect(
          jsonDecode(prefs.getString('openings_custom_lines')!),
          hasLength(1),
        );

        final mergedSettings = container.read(settingsProvider);
        expect(mergedSettings.locale.languageCode, 'en');
        expect(mergedSettings.themeMode, ThemeMode.light);
        expect(mergedSettings.showEvalBarInPlay, isFalse);
        expect(mergedSettings.blindfoldTrainingEnabled, isTrue);
        // Secrets strictly preserved!
        expect(mergedSettings.lichessApiToken, 'secret-lichess-tok');
        expect(mergedSettings.aiApiKey, 'secret-ai-key');
      },
    );

    testWidgets(
      'OnlineAnalyticsPanel renders deep analytics and launches Best Win PGN analysis',
      (tester) async {
        final games = [
          const OnlineImportedGame(
            id: 'g1',
            source: 'lichess',
            white: 'fares',
            black: 'gm_rival',
            whiteRating: 1650,
            blackRating: 1920,
            result: '1-0',
            timeClass: 'rapid',
            openingName: 'Italian Game: Giuoco Piano',
            playedAtIso: '2026-12-01T10:00:00Z',
            pgn: '1. e4 e5 2. Nf3 Nc6 3. Bc4 1-0',
            moveCount: 3,
          ),
          const OnlineImportedGame(
            id: 'g2',
            source: 'lichess',
            white: 'gm_rival',
            black: 'fares',
            whiteRating: 1910,
            blackRating: 1655,
            result: '1-0',
            timeClass: 'rapid',
            openingName: 'Sicilian Defense: Najdorf',
            playedAtIso: '2026-12-01T11:00:00Z',
            pgn: '1. e4 c5 1-0',
            moveCount: 1,
          ),
        ];
        final analytics = OnlineAnalyticsExtension.analyzeGames(
          games,
          username: 'fares',
        );
        String? tappedPgn;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: OnlineAnalyticsPanel(
                  analytics: analytics,
                  isAr: false,
                  onAnalyzePgn: (pgn) => tappedPgn = pgn,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Italian Game'), findsOneWidget);
        expect(find.textContaining('Sicilian Defense'), findsOneWidget);
        expect(find.textContaining('gm_rival'), findsWidgets);

        await tester.tap(find.textContaining('Best Win: gm_rival'));
        await tester.pump();
        expect(tappedPgn, '1. e4 e5 2. Nf3 Nc6 3. Bc4 1-0');
      },
    );

    testWidgets(
      'MistakeFlashcardsScreen keeps solved card visible until explicit Next tap',
      (tester) async {
        tester.view.physicalSize = const Size(420, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({
          'settings_locale': 'en',
          'settings_sound': false,
          'settings_haptics': false,
        });
        final prefs = await SharedPreferences.getInstance();
        final container = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        );
        addTearDown(container.dispose);

        const fen = '6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1';
        final key = ChessMindApiClient.normalizeMistakeKey(fen, 'a1a8');
        container.read(userStatsProvider.notifier).upsertMistakeCard(
              PersonalMistakeCard(
                id: key,
                sourceTitle: 'Back-Rank Blunder',
                fen: fen,
                bestMoveUci: 'a1a8',
                playedUci: 'g1f1',
                playedSan: 'Kf1',
                bestSan: 'Ra8#',
                explanationAr: 'كش مات الصف الأخير',
                explanationEn: 'Back-rank mate with Ra8#!',
                centipawnLoss: 900,
                addedAtIso: '2026-12-01T00:00:00Z',
                updatedAtIso: '2026-12-01T00:00:00Z',
              ),
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: const MistakeFlashcardsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Back-Rank Blunder'), findsOneWidget);
        expect(find.textContaining('Back-rank mate with Ra8#!'), findsNothing);

        // Play the winning move a1a8 directly via ChessBoardWrapper.onMove
        final wrapper = tester.widget<ChessBoardWrapper>(
          find.byType(ChessBoardWrapper),
        );
        wrapper.onMove!(const NormalMove(from: Square.a1, to: Square.a8));
        await tester.pumpAndSettle();

        // Card moved to Unsure in storage, yet stays pinned with explanation until Next!
        expect(
          container.read(userStatsProvider).mistakeCards[key]?.bucket,
          MistakeBucket.unsure,
        );
        expect(find.textContaining('Back-Rank Blunder'), findsOneWidget);
        expect(find.textContaining('Back-rank mate with Ra8#!'), findsOneWidget);
        expect(find.textContaining('Correct!'), findsOneWidget);

        // Now tap Next -> advances cleanly to empty Mistake bucket inbox
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.textContaining('No cards in this bucket'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    test('EcoDatabase loads arabic_openings.json.gz on isolate without error', () async {
      final db = await EcoDatabase.loadFromAsset();
      expect(db.allLines.length, greaterThan(100));
    });
  });
}
