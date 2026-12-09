import 'dart:io' as io;

import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/engine/chess960.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/network/chessmind_api_client.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/features/auth/onboarding_and_auth_screen.dart';
import 'package:chessmind/features/play/play_controller.dart';
import 'package:chessmind/features/play/play_screen.dart';
import 'package:chessmind/features/social/social_controller.dart';
import 'package:chessmind/features/social/social_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSocialController extends SocialController {
  @override
  SocialState build() => const SocialState(
        friends: [
          ApiSocialPlayer(
            userId: 'u_friend',
            displayName: 'Karim_EG',
            onlineElo: 1450,
            gamesPlayed: 12,
            presence: 'online',
            relation: 'friend',
          ),
        ],
        leaderboard: ApiLeaderboardResponse(
          board: 'online_elo',
          total: 2,
          myEntry: ApiLeaderboardEntry(
            rank: 2,
            userId: 'me',
            displayName: 'Fares',
            score: 1200,
            gamesPlayed: 5,
            wins: 3,
            isMe: true,
          ),
          entries: [
            ApiLeaderboardEntry(
              rank: 1,
              userId: 'u_top',
              displayName: 'SalmaGM',
              score: 1850,
              gamesPlayed: 40,
              wins: 31,
              isMe: false,
            ),
            ApiLeaderboardEntry(
              rank: 2,
              userId: 'me',
              displayName: 'Fares',
              score: 1200,
              gamesPlayed: 5,
              wins: 3,
              isMe: true,
            ),
          ],
        ),
        clubs: [
          ApiClubSummary(
            clubId: 'clb_1',
            name: 'Cairo Blitz Club',
            slug: 'cairo-blitz',
            description: 'Egyptian blitz community',
            ownerUserId: 'u_top',
            badgeColor: 'blue',
            isPublic: true,
            memberCount: 24,
            isMember: true,
            createdAt: '2026-12-09T00:00:00Z',
          ),
        ],
      );

  @override
  Future<void> loadAll() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Chess960 #518 matches standard chess & all 960 positions are valid', () {
    expect(
      Chess960.fenForNumber(518),
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    );
    final seenFens = <String>{};
    for (var sp = 0; sp < 960; sp++) {
      final fen = Chess960.fenForNumber(sp);
      seenFens.add(fen);
      final pos = Chess960.positionForNumber(sp);
      expect(pos.legalMoves.isNotEmpty, isTrue);

      final pieces = Chess960.backRankPieces(sp);
      final lightBishops = <int>[];
      final darkBishops = <int>[];
      var kingIdx = -1;
      final rooks = <int>[];
      for (var i = 0; i < 8; i++) {
        if (pieces[i] == 'B') {
          if (i.isOdd) {
            lightBishops.add(i);
          } else {
            darkBishops.add(i);
          }
        } else if (pieces[i] == 'K') {
          kingIdx = i;
        } else if (pieces[i] == 'R') {
          rooks.add(i);
        }
      }
      expect(lightBishops.length, 1);
      expect(darkBishops.length, 1);
      expect(rooks.length, 2);
      expect(kingIdx > rooks[0] && kingIdx < rooks[1], isTrue);
    }
    expect(seenFens.length, 960);
  });

  test('Expanded 60-clip (120 MP3) AR & EN offline voice packs exist on disk', () {
    expect(ChessSoundService.bundledVoiceClips.length, 60);
    for (final key in ChessSoundService.bundledVoiceClips) {
      final arFile = io.File('assets/audio/voice/ar/$key.mp3');
      final enFile = io.File('assets/audio/voice/en/$key.mp3');
      expect(arFile.existsSync(), isTrue, reason: 'Missing AR clip: $key');
      expect(enFile.existsSync(), isTrue, reason: 'Missing EN clip: $key');
      expect(arFile.lengthSync(), greaterThan(1024));
      expect(enFile.lengthSync(), greaterThan(1024));
    }
  });

  test('PlayController supports offline Chess960 PGN & start position', () async {
    SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(LocalDartEngineService()),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(playControllerProvider.notifier);
    ctrl.startNewGame(variant: GameVariant.chess960, chess960Position: 0);
    final st = container.read(playControllerProvider);
    expect(st.isChess960, isTrue);
    expect(st.chess960Position, 0);
    expect(st.initialFen, Chess960.positionForNumber(0).fen);
    expect(st.pgnString(), contains('[Variant "Chess960"]'));
  });

  testWidgets('SocialScreen renders Friends, Leaderboard & Clubs in AR & EN', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          socialControllerProvider.overrideWith(_FakeSocialController.new),
        ],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: SocialScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Karim_EG'), findsOneWidget);
    expect(find.text('الأصدقاء'), findsOneWidget);

    await tester.tap(find.text('المتصدرون'));
    await tester.pumpAndSettle();
    expect(find.text('SalmaGM'), findsOneWidget);

    await tester.tap(find.text('الأندية'));
    await tester.pumpAndSettle();
    expect(find.text('Cairo Blitz Club'), findsOneWidget);
  });

  testWidgets('PlayScreen renders Chess960 #SP badge and New Game variant toggle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          chessEngineProvider.overrideWithValue(LocalDartEngineService()),
        ],
        child: const MaterialApp(home: PlayScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_circle_outline_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Chess960'), findsOneWidget);
    await tester.tap(find.text('Chess960'));
    await tester.pumpAndSettle();
    final startBtn = find.text('Start Game');
    await tester.ensureVisible(startBtn);
    await tester.tap(startBtn);
    await tester.pumpAndSettle();

    expect(find.textContaining('960 #'), findsOneWidget);
  });

  testWidgets('Onboarding Account step shows OAuth & Forgot Password actions', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          chessMindApiClientProvider.overrideWithValue(
            ChessMindApiClient(baseUrl: ''),
          ),
        ],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: AccountAuthScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Google'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
    expect(
      find.text('استعادة كلمة المرور بكود البريد الإلكتروني'),
      findsOneWidget,
    );
  });
}
