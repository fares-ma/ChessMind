import 'dart:convert';

import 'package:chessmind/core/network/chessmind_api_client.dart';
import 'package:chessmind/core/services/app_update_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/features/account/account_hub_screen.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeReleaseClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final payload = jsonEncode({
      'version': '9.9.0',
      'version_code': 999,
      'updated_at': '2026-12-08',
      'editions': {
        'full': {
          'filename': 'ChessMind-v9.9-Full.apk',
          'size_mb': '160.0',
          'download_path': '/download/chessmind-full.apk',
        },
        'lite': {
          'filename': 'ChessMind-v9.9-Lite.apk',
          'size_mb': '65.0',
          'download_path': '/download/chessmind-lite.apk',
        },
      },
    });
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(payload)),
      200,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Wave 1 — Cloud Turbo Boost, Streaming AI, Sync & Auto-Update', () {
    test('AppSettings keeps useCloudServer=false (offline-first) while enabling cloudAiCoachEnabled=true', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final s = container.read(settingsProvider);
      expect(s.useCloudServer, isFalse);
      expect(s.cloudAiCoachEnabled, isTrue);
    });

    test('GameReviewService.fromServerReport builds report with highlights & repertoire deviation', () {
      const pgn = '[White "Player"]\n[Black "Bot"]\n[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5# 1-0';
      const f0 = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      const f1 = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
      const f2 = 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';

      const apiReport = ApiGameAnalysisResponse(
        whiteName: 'Player',
        blackName: 'Bot',
        result: '1-0',
        initialFen: f0,
        accuracyWhite: 94.5,
        accuracyBlack: 78.2,
        elapsedMs: 120,
        plies: [
          ApiAnalyzedPly(
            ply: 1,
            san: 'e4',
            uci: 'e2e4',
            fenBefore: f0,
            fenAfter: f1,
            moverSide: 'w',
            evalBeforeCp: 20,
            evalAfterCp: 25,
            bestMoveUci: 'e2e4',
            centipawnLoss: 0,
            classification: 'book',
            sampled: true,
          ),
          ApiAnalyzedPly(
            ply: 2,
            san: 'e5',
            uci: 'e7e5',
            fenBefore: f1,
            fenAfter: f2,
            moverSide: 'b',
            evalBeforeCp: 25,
            evalAfterCp: 20,
            bestMoveUci: 'e7e5',
            centipawnLoss: 5,
            classification: 'best',
            sampled: true,
          ),
        ],
      );

      final repKey = GameReviewService.normalizeFen4(f0);
      final report = GameReviewService.fromServerReport(
        apiReport,
        pgn: pgn,
        userRepertoireByFenKey: {
          repKey: const {'d2d4': 'd4'},
        },
        userRating: 1400,
        userSide: Side.white,
      );

      expect(report.whiteAccuracy, closeTo(94.5, 0.01));
      expect(report.moves.length, 2);
      expect(report.firstTheoryDeviationPly, 1);
      expect(report.theoryDeviationExpectedSan, 'd4');
    });

    test('buildSyncStatePayload & applyMergedServerState round-trip accent_theme, app_icon, streak recovery & preferred_moves', () async {
      SharedPreferences.setMockInitialValues({
        'stats_last_streak_recovery': '2026-12-08',
        'openings_preferred_moves': '{"rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -":"c7c5"}',
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      container.read(settingsProvider.notifier).setAccentTheme(AppAccentTheme.lotusViolet);
      container.read(settingsProvider.notifier).setAppIcon(AppIconOption.emerald);

      final payload = container.read(userStatsProvider.notifier).buildSyncStatePayload();
      expect(payload['last_streak_recovery_date'], '2026-12-08');
      expect((payload['preferred_moves'] as Map)['rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -'], 'c7c5');
      expect((payload['settings'] as Map).length, 29);
      expect(payload['accent_theme'], 'lotusViolet');
      expect(payload['app_icon'], 'emerald');

      await container.read(userStatsProvider.notifier).applyMergedServerState({
        'xp': 120,
        'streak_score': 4,
        'last_streak_recovery_date': '2026-12-09',
        'preferred_moves': {'fen4_sample': 'g1f3'},
        'accent_theme': 'lotusOrange',
        'app_icon': 'lotus',
      }, '2026-12-09T10:00:00Z');

      expect(container.read(userStatsProvider).lastStreakRecoveryDate, '2026-12-09');
      expect(container.read(settingsProvider).accentTheme, AppAccentTheme.lotusOrange);
      expect(container.read(settingsProvider).appIcon, AppIconOption.lotus);
      final savedPref = jsonDecode(prefs.getString('openings_preferred_moves')!) as Map<String, dynamic>;
      expect(savedPref['fen4_sample'], 'g1f3');
    });

    test('AvailableUpdateNotifier checks silently & dismisses cleanly', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final res = await container
          .read(availableUpdateProvider.notifier)
          .checkSilentlyIfDue(client: _FakeReleaseClient(), force: true);
      expect(res, isNotNull);
      expect(res!.hasUpdate, isTrue);
      expect(container.read(availableUpdateProvider)?.latestVersion, '9.9.0');

      container.read(availableUpdateProvider.notifier).dismiss();
      expect(container.read(availableUpdateProvider), isNull);
    });

    testWidgets('AccountHubScreen displays Cloud Turbo Boost & Update Banner cleanly at 390x844', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'settings_onboarding_done': true,
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.light(accent: AppAccentTheme.lotusOrange, isArabic: false),
            home: const AccountHubScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Cloud Turbo Boost'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Cloud Turbo Boost'), findsOneWidget);
      expect(find.text('Cloud Sync Account'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
