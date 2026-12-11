import 'package:chessmind/core/network/chessmind_api_client.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/widgets/lotus_components.dart';
import 'package:chessmind/features/account/player_calibration_service.dart';
import 'package:chessmind/features/auth/auth_error_text.dart';
import 'package:chessmind/features/auth/onboarding_and_auth_screen.dart';
import 'package:chessmind/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// QA (agent A) regression tests for first-run onboarding and account flows.
void main() {
  group('authErrorText', () {
    const wrongPassword = ChessMindApiError(
      httpStatus: 401,
      code: 'INVALID_CREDENTIALS',
      message: 'Invalid email or password.',
    );
    const offline = ChessMindApiError(
      httpStatus: 503,
      code: 'NETWORK_UNREACHABLE',
      message: 'Failed to fetch',
      isNetworkError: true,
    );

    test('never leaks the English server / browser message into Arabic', () {
      for (final action in AuthAction.values) {
        for (final err in [wrongPassword, offline, null]) {
          final text = authErrorText(err, isAr: true, action: action);
          expect(text, isNot(contains('Invalid')));
          expect(text, isNot(contains('Failed to fetch')));
          expect(RegExp(r'[؀-ۿ]').hasMatch(text), isTrue);
        }
      }
    });

    test('INVALID_CREDENTIALS depends on the action', () {
      expect(
        authErrorText(wrongPassword, isAr: false, action: AuthAction.login),
        contains('email and password'),
      );
      expect(
        authErrorText(
          wrongPassword,
          isAr: false,
          action: AuthAction.changePassword,
        ),
        contains('current password'),
      );
      expect(
        authErrorText(wrongPassword, isAr: false, action: AuthAction.recover),
        contains('recovery code'),
      );
    });

    test('maps EMAIL_TAKEN and network errors to friendly copy', () {
      expect(
        authErrorText(
          const ChessMindApiError(
            httpStatus: 409,
            code: 'EMAIL_TAKEN',
            message: 'An account with this email already exists.',
          ),
          isAr: false,
          action: AuthAction.register,
        ),
        contains('Sign in instead'),
      );
      expect(
        authErrorText(offline, isAr: false, action: AuthAction.login),
        contains('Can’t reach the server'),
      );
    });
  });

  test('Synced-game calibration prefers rapid over a newer bullet rating', () {
    SavedGame game(String id, int elo, String tc) => SavedGame(
          id: id,
          title: 'hikaru vs opp',
          white: 'hikaru',
          black: 'opp',
          result: '1-0',
          pgn: '[WhiteElo "$elo"]\n[TimeControl "$tc"]\n1. e4 e5 1-0',
          playedAtIso: '2026-12-01T10:00:00.000Z',
          mode: 'chess.com',
          moveCount: 20,
        );
    final summary = PlayerCalibrationService.analyzeSavedGames(
      [game('b1', 3400, '60'), game('z1', 3300, '180+1'), game('r1', 2800, '600')],
      usernames: {'hikaru'},
    );
    expect(summary!.estimatedElo, 2800);

    final bulletOnly = PlayerCalibrationService.analyzeSavedGames(
      [game('b1', 3400, '60'), game('b2', 3390, '60')],
      usernames: {'hikaru'},
    );
    expect(bulletOnly!.estimatedElo, 3400);
  });

  test('formatLocalSyncTime converts UTC ISO to local YYYY-MM-DD HH:MM', () {
    expect(formatLocalSyncTime(null), isNull);
    expect(formatLocalSyncTime('garbage'), isNull);
    final utc = DateTime.utc(2026, 12, 10, 20, 17);
    final local = utc.toLocal();
    final expected =
        '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    expect(formatLocalSyncTime(utc.toIso8601String()), expected);
  });

  Future<GoRouter> pumpOnboarding(
    WidgetTester tester, {
    String locale = 'ar',
    Size size = const Size(360, 760),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'settings_locale': locale});
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(
      initialLocation: '/onboarding',
      routes: [
        GoRoute(
          path: '/onboarding',
          builder: (_, _) => const OnboardingScreen(),
        ),
        GoRoute(
          path: '/placement',
          builder: (_, _) =>
              const Scaffold(body: Center(child: Text('PLACEMENT'))),
        ),
        GoRoute(
          path: '/train',
          builder: (_, _) => const Scaffold(body: Center(child: Text('TRAIN'))),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> openStartChoices(WidgetTester tester) async {
    final primary = find.byKey(const ValueKey('onboarding_primary'));
    await tester.ensureVisible(primary);
    await tester.tap(primary);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Arabic onboarding at 360px shows all three start paths untruncated',
      (tester) async {
    await pumpOnboarding(tester);
    expect(tester.takeException(), isNull);
    await openStartChoices(tester);

    for (final key in [
      'onboarding_path_beginner',
      'onboarding_path_placement',
      'onboarding_path_pick_level',
    ]) {
      final finder = find.byKey(ValueKey(key));
      await tester.ensureVisible(finder);
      expect(finder, findsOneWidget);
    }
    // Full label, no ellipsis truncation of the beginner path.
    final beginner = tester.widget<Text>(find.text('مبتدئ من الصفر (المرحلة 1)'));
    expect(beginner.maxLines, isNull);
    expect(beginner.overflow, isNot(TextOverflow.ellipsis));
  });

  testWidgets('Beginner path goes straight to the Learn tab (not placement)',
      (tester) async {
    await pumpOnboarding(tester);
    await openStartChoices(tester);
    final beginner = find.byKey(const ValueKey('onboarding_path_beginner'));
    await tester.ensureVisible(beginner);
    await tester.tap(beginner);
    await tester.pumpAndSettle();
    expect(find.text('TRAIN'), findsOneWidget);
    expect(find.text('PLACEMENT'), findsNothing);
  });

  testWidgets('Pick-my-level sets a calibrated start and shows the reveal',
      (tester) async {
    await pumpOnboarding(tester, locale: 'en');
    await openStartChoices(tester);
    final pick = find.byKey(const ValueKey('onboarding_path_pick_level'));
    await tester.ensureVisible(pick);
    await tester.tap(pick);
    await tester.pumpAndSettle();

    final level = find.byKey(const ValueKey('self_level_1200'));
    await tester.ensureVisible(level);
    await tester.tap(level);
    await tester.pumpAndSettle();

    expect(find.text('Your Personalized Path is Ready.'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(OnboardingScreen)),
    );
    expect(container.read(userStatsProvider).placementEstimatedElo, 1200);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Back from the email step returns to the reveal, not the start',
      (tester) async {
    await pumpOnboarding(tester, locale: 'en');
    await openStartChoices(tester);
    final pick = find.byKey(const ValueKey('onboarding_path_pick_level'));
    await tester.ensureVisible(pick);
    await tester.tap(pick);
    await tester.pumpAndSettle();
    final level = find.byKey(const ValueKey('self_level_800'));
    await tester.ensureVisible(level);
    await tester.tap(level);
    await tester.pumpAndSettle();

    final emailLink =
        find.text('Or save progress across devices with Email (optional)');
    await tester.ensureVisible(emailLink);
    await tester.tap(emailLink);
    await tester.pumpAndSettle();
    expect(find.text('Sync Progress Across Your Devices'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Your Personalized Path is Ready.'), findsOneWidget);
  });

  testWidgets('Deep-linked Settings has a back button that goes home',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'settings_locale': 'en',
      'settings_onboarding_done': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
        GoRoute(
          path: '/train',
          builder: (_, _) => const Scaffold(body: Center(child: Text('TRAIN'))),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(LotusBackOrHomeButton), findsOneWidget);
    await tester.tap(find.byType(LotusBackOrHomeButton));
    await tester.pumpAndSettle();
    expect(find.text('TRAIN'), findsOneWidget);
  });
}
