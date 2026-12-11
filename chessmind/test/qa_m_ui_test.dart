// QA-M: Lotus-minimal sweep. No overflow at 360 dp x1.3 (ar RTL + en LTR,
// light + dark) on the simplified screens, one-time intro cards, and the
// calmer endgame drill (plain tablebase line, one primary action).
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/lotus_intro_card.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/features/account/coach_report_screen.dart';
import 'package:chessmind/features/endgames/endgames_screen.dart';
import 'package:chessmind/features/play/play_screen.dart';
import 'package:chessmind/features/profile/profile_screen.dart';
import 'package:chessmind/features/review/review_screen.dart';
import 'package:chessmind/features/settings/settings_screen.dart';
import 'package:chessmind/features/train/mistake_flashcards_screen.dart';
import 'package:chessmind/features/train/placement_test_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _narrow = Size(360, 740);

Future<SharedPreferences> _prefs({
  String locale = 'ar',
  Map<String, Object> extra = const {},
}) async {
  SharedPreferences.setMockInitialValues({
    'settings_locale': locale,
    'settings_sound': false,
    'settings_haptics': false,
    'settings_onboarding_done': true,
    ...extra,
  });
  return SharedPreferences.getInstance();
}

Widget _host(
  SharedPreferences prefs,
  Widget home, {
  required bool isAr,
  double textScale = 1.3,
  bool dark = false,
}) {
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      chessEngineProvider.overrideWithValue(LocalDartEngineService()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: dark
          ? AppTheme.dark(isArabic: isAr)
          : AppTheme.light(isArabic: isAr),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: Directionality(
          textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
          child: child!,
        ),
      ),
      home: home,
    ),
  );
}

void _noErrors(WidgetTester tester, String where) {
  final e = tester.takeException();
  if (e is FlutterError) {
    fail('$where: ${e.diagnostics.map((d) => d.toString()).join(' | ')}');
  }
  expect(e, isNull, reason: where);
}

void _setView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final screens = <String, Widget Function()>{
    'Profile': () => const ProfileScreen(),
    'Settings': () => const SettingsScreen(),
    'CoachReport': () => const CoachReportScreen(),
    'Placement': () => const PlacementTestScreen(),
    'Roadmap': () => const LearningRoadmapScreen(),
    'Flashcards': () => const MistakeFlashcardsScreen(),
    'EndgamesList': () => const EndgamesScreen(),
    'EndgameDrill': () => EndgamePlayScreen(drill: kEndgameDrills.first),
    'Games': () => const ReviewScreen(),
  };

  for (final isAr in [true, false]) {
    final lang = isAr ? 'ar' : 'en';
    for (final entry in screens.entries) {
      testWidgets('[$lang] ${entry.key} at 360dp x1.3 has no overflow '
          '(light + dark)', (tester) async {
        _setView(tester, _narrow);
        for (final dark in [false, true]) {
          await tester.pumpWidget(const SizedBox.shrink());
          final prefs = await _prefs(locale: lang);
          await tester.pumpWidget(
            _host(prefs, entry.value(), isAr: isAr, dark: dark),
          );
          await _settle(tester);
          _noErrors(tester, '${entry.key} dark=$dark');
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('[$lang] intro cards fit 360dp x1.3 (light + dark)', (
      tester,
    ) async {
      _setView(tester, _narrow);
      for (final copy in [
        LotusIntroTexts.openings(isAr),
        LotusIntroTexts.endgames(isAr),
        LotusIntroTexts.play(isAr),
      ]) {
        for (final dark in [false, true]) {
          final prefs = await _prefs(locale: lang);
          await tester.pumpWidget(
            _host(
              prefs,
              Scaffold(body: LotusIntroView(copy: copy, onStart: () {})),
              isAr: isAr,
              dark: dark,
            ),
          );
          await tester.pump();
          _noErrors(tester, '${copy.title} dark=$dark');
          expect(find.text(copy.title), findsOneWidget);
          expect(copy.points, hasLength(3));
          expect(find.byKey(const ValueKey('lotus_intro_start')), findsOne);
        }
      }
    });
  }

  testWidgets('LotusIntroGate shows the card once, then the content', (
    tester,
  ) async {
    final prefs = await _prefs(locale: 'en');
    Widget gate() => _host(
          prefs,
          Scaffold(
            body: LotusIntroGate(
              prefKey: LotusIntroKeys.openings,
              copy: LotusIntroTexts.openings(false),
              child: const Text('CONTENT'),
            ),
          ),
          isAr: false,
          textScale: 1,
        );

    await tester.pumpWidget(gate());
    expect(find.byKey(const ValueKey('lotus_intro_card')), findsOneWidget);
    expect(find.text('CONTENT'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('lotus_intro_start')));
    await tester.pump();
    expect(find.text('CONTENT'), findsOneWidget);
    expect(prefs.getBool(LotusIntroKeys.openings), isTrue);

    // Re-opening the section skips the intro.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(gate());
    expect(find.byKey(const ValueKey('lotus_intro_card')), findsNothing);
    expect(find.text('CONTENT'), findsOneWidget);
  });

  testWidgets('Play tab shows its intro card once', (tester) async {
    _setView(tester, _narrow);
    final prefs = await _prefs(locale: 'ar');
    await tester.pumpWidget(_host(prefs, const PlayScreen(), isAr: true));
    await tester.pump();
    expect(find.text(LotusIntroTexts.play(true).title), findsOneWidget);
    _noErrors(tester, 'play intro');

    await tester.tap(find.byKey(const ValueKey('lotus_intro_start')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('lotus_intro_card')), findsNothing);
    expect(prefs.getBool(LotusIntroKeys.play), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Endgame drill: no Syzygy/DTZ jargon, hint + one primary, '
      'secondary actions in the menu', (tester) async {
    _setView(tester, _narrow);
    final prefs = await _prefs(locale: 'ar');
    await tester.pumpWidget(
      _host(
        prefs,
        EndgamePlayScreen(drill: kEndgameDrills.first),
        isAr: true,
      ),
    );
    await _settle(tester);
    _noErrors(tester, 'endgame drill');
    expect(find.textContaining('Syzygy'), findsNothing);
    expect(find.textContaining('DTZ'), findsNothing);
    expect(find.byKey(const ValueKey('endgame_hint_button')), findsOneWidget);
    expect(find.byKey(const ValueKey('endgame_more_menu')), findsOneWidget);
    // The drill title lives only in the app bar now (no duplicate heading).
    expect(find.text(kEndgameDrills.first.title(true)), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('plain-language tablebase verdicts (no jargon)', () {
    for (final score in [1, 0, -1]) {
      final l = endgameVerdictLine(score);
      for (final txt in [l.fusha, l.egy!, l.en]) {
        expect(txt, isNot(contains('Syzygy')));
        expect(txt, isNot(contains('DTZ')));
        expect(txt.trim(), isNotEmpty);
      }
    }
    expect(endgameVerdictLine(1).egy, 'الوضع ده مكسب مضمون لو لعبت صح.');
  });
}
