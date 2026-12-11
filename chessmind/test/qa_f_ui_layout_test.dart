// QA-F: no overflow at 360 dp width and text scale 1.3 (ar RTL + en LTR),
// tap targets >= 44 dp, celebrations detect + settle, player card renders.
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/celebration_watcher.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:chessmind/core/widgets/lotus_celebration.dart';
import 'package:chessmind/core/widgets/lotus_components.dart';
import 'package:chessmind/core/widgets/shell_transitions.dart';
import 'package:chessmind/features/profile/player_card_view.dart';
import 'package:chessmind/features/profile/profile_screen.dart';
import 'package:chessmind/features/profile/ranks_and_badges.dart';
import 'package:chessmind/features/settings/settings_screen.dart';
import 'package:chessmind/features/train/train_home_screen.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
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
      locale: Locale(isAr ? 'ar' : 'en'),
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

/// Like `expect(tester.takeException(), isNull)` but prints the overflow
/// diagnostics (offending widget + file:line) when it fails.
void _noErrors(WidgetTester tester) {
  final e = tester.takeException();
  if (e is FlutterError) {
    fail(e.diagnostics.map((d) => d.toString()).join(' | '));
  }
  expect(e, isNull);
}

void _setView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final isAr in [true, false]) {
    final lang = isAr ? 'ar' : 'en';

    testWidgets('[$lang] Profile at 360dp x1.3 has no overflow (light+dark)', (
      tester,
    ) async {
      _setView(tester, _narrow);
      for (final dark in [false, true]) {
        await tester.pumpWidget(const SizedBox.shrink()); // fresh state
        final prefs = await _prefs(
          locale: lang,
          extra: {'stats_xp': 1450, 'stats_streak_score': 4},
        );
        await tester.pumpWidget(
          _host(prefs, const ProfileScreen(), isAr: isAr, dark: dark),
        );
        await tester.pumpAndSettle();
        _noErrors(tester);
        // Expand detailed stats + achievements grid too.
        final toggle = find.byIcon(Icons.keyboard_arrow_down_rounded);
        await tester.scrollUntilVisible(
          toggle,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView).first, const Offset(0, -2400));
        await tester.pumpAndSettle();
        _noErrors(tester);
        expect(find.byType(AchievementBadgeArt), findsWidgets);
      }
    });

    testWidgets('[$lang] Player Card screen at 360dp x1.3 renders cleanly', (
      tester,
    ) async {
      _setView(tester, _narrow);
      final prefs = await _prefs(locale: lang, extra: {'stats_xp': 3200});
      await tester.pumpWidget(_host(prefs, const PlayerCardScreen(), isAr: isAr));
      await tester.pumpAndSettle();
      _noErrors(tester);
      expect(find.byType(PlayerCard), findsOneWidget);
      final card = tester.getSize(find.byType(PlayerCard));
      expect(card.width, lessThanOrEqualTo(_narrow.width));
      expect(card.height / card.width, closeTo(1 / PlayerCard.aspect, 0.02));
      expect(find.byIcon(Icons.ios_share_rounded), findsOneWidget);
    });

    testWidgets('[$lang] Settings + board style sheet at 360dp x1.3', (
      tester,
    ) async {
      _setView(tester, _narrow);
      final prefs = await _prefs(locale: lang);
      await tester.pumpWidget(
        _host(
          prefs,
          const SettingsScreen(),
          isAr: isAr,
          textScale: isAr ? 1.0 : 1.3,
        ),
      );
      await tester.pumpAndSettle();
      _noErrors(tester);
      await tester.tap(
        find.text(isAr ? 'نمط الرقعة والأيقونة' : 'Board style & App icon'),
      );
      await tester.pumpAndSettle();
      _noErrors(tester);
      expect(find.byType(StaticChessboard), findsOneWidget);
    });

    testWidgets('[$lang] Learn header at 360dp x1.3: no overflow, 44dp targets', (
      tester,
    ) async {
      _setView(tester, _narrow);
      final prefs = await _prefs(locale: lang);
      await tester.pumpWidget(_host(prefs, const TrainHomeScreen(), isAr: isAr));
      await tester.pump(const Duration(milliseconds: 400));
      _noErrors(tester);
      for (final tip in isAr
          ? const ['أدوات التدريب', 'الحساب والإعدادات']
          : const ['Training tools', 'Account & Settings']) {
        final btn = find.byTooltip(tip);
        expect(btn, findsOneWidget);
        final size = tester.getSize(btn);
        expect(size.width, greaterThanOrEqualTo(44), reason: tip);
        expect(size.height, greaterThanOrEqualTo(44), reason: tip);
      }
      // Pillar tabs are >= 44 dp tall too.
      final tabs = find.byType(LotusUnderlineTabs);
      expect(tester.getSize(tabs).height, greaterThanOrEqualTo(44));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    });
  }

  group('Celebrations', () {
    UserStats stats({
      int xp = 0,
      int puzzleStreak = 0,
      Set<String> lessons = const {},
    }) => UserStats(xp: xp, puzzleStreak: puzzleStreak, completedLessonIds: lessons);

    test('detects rank-up, lesson done and puzzle-streak milestones', () {
      final rankUp = CelebrationEvent.detect(stats(xp: 90), stats(xp: 110));
      expect(rankUp?.kind, LotusCelebrationKind.rankUp);
      expect(rankUp?.rank?.id, 'beginner');

      final lesson = CelebrationEvent.detect(
        stats(xp: 10, lessons: const {'a'}),
        stats(xp: 30, lessons: const {'a', 'b'}),
      );
      expect(lesson?.kind, LotusCelebrationKind.lessonDone);
      expect(lesson?.count, 2);

      final p5 = CelebrationEvent.detect(
        stats(puzzleStreak: 4),
        stats(puzzleStreak: 5),
      );
      expect(p5?.kind, LotusCelebrationKind.puzzleStreak);
      expect(
        CelebrationEvent.detect(stats(puzzleStreak: 5), stats(puzzleStreak: 6)),
        isNull,
      );
    });

    test('ignores sync/import jumps and XP losses', () {
      expect(CelebrationEvent.detect(stats(xp: 0), stats(xp: 5000)), isNull);
      expect(CelebrationEvent.detect(stats(xp: 300), stats(xp: 50)), isNull);
      expect(
        CelebrationEvent.detect(
          stats(lessons: const {}),
          stats(lessons: const {'a', 'b', 'c'}),
        ),
        isNull,
      );
    });

    test('copy is localised for every kind', () {
      for (final kind in LotusCelebrationKind.values) {
        final e = CelebrationEvent(kind, rank: kChessRanks[3], count: 5);
        expect(e.title(true), isNotEmpty);
        expect(e.title(false), isNotEmpty);
        expect(e.title(true), isNot(e.title(false)));
        expect(e.subtitle(true), isNotEmpty);
      }
    });

    testWidgets('toast shows on the root overlay, settles and self-removes', (
      tester,
    ) async {
      _setView(tester, _narrow);
      final prefs = await _prefs(locale: 'ar');
      await tester.pumpWidget(
        _host(
          prefs,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => LotusCelebrations.show(
                    context,
                    kind: LotusCelebrationKind.rankUp,
                    title: 'رتبة جديدة: خبير متمرّس جداً في الشطرنج',
                    subtitle: 'واصل التدريب لتبلغ الرتبة التالية',
                    badge: RankShieldEmblem(rank: kChessRanks[6], size: 40),
                  ),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
          isAr: true,
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LotusCelebrationToast), findsOneWidget);
      expect(find.byType(LotusStarBurst), findsOneWidget);
      _noErrors(tester);
      await tester.pumpAndSettle();
      expect(find.byType(LotusCelebrationToast), findsNothing);
      expect(LotusCelebrations.isShowing, isFalse);
    });

    testWidgets('watcher celebrates a stats change made anywhere', (tester) async {
      _setView(tester, _narrow);
      final prefs = await _prefs(locale: 'en', extra: {'stats_xp': 95});
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        _host(
          prefs,
          CelebrationWatcher(
            child: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return const Scaffold(body: SizedBox.expand());
              },
            ),
          ),
          isAr: false,
        ),
      );
      await tester.pump();
      capturedRef.read(userStatsProvider.notifier).addXp(20);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(LotusCelebrationToast), findsOneWidget);
      expect(find.textContaining('Rank up'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(LotusCelebrationToast), findsNothing);
    });
  });

  testWidgets('tab container keeps branch state and only shows one tab', (
    tester,
  ) async {
    var index = 0;
    late StateSetter setOuter;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setOuter = setState;
            return FadeThroughBranchContainer(
              currentIndex: index,
              children: const [_Counter('A'), _Counter('B')],
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('A:0'));
    await tester.pump();
    expect(find.text('A:1'), findsOneWidget);
    expect(find.text('B:0'), findsNothing); // offstage

    setOuter(() => index = 1);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('B:0'), findsOneWidget);
    expect(find.text('A:1'), findsNothing);
    await tester.pumpAndSettle();

    setOuter(() => index = 0);
    await tester.pumpAndSettle();
    expect(find.text('A:1'), findsOneWidget, reason: 'state preserved');
  });

  testWidgets('board landing pulse stays inside the board box', (tester) async {
    GameData data(Position p, Move? last) => GameData(
          fen: p.fen,
          playerSide: PlayerSide.both,
          sideToMove: p.turn,
          validMoves: makeLegalMoves(p),
          lastMove: last,
        );
    Widget board(Position p, Move? last) => MaterialApp(
          home: Center(
            child: SizedBox(
              width: 240,
              height: 240,
              child: ChessBoardWrapper(
                size: 320,
                gameData: data(p, last),
                orientation: Side.white,
                boardTheme: BoardThemeOption.lotus,
                pieceSet: PieceSetOption.wood3d,
              ),
            ),
          ),
        );
    final pos = Chess.initial;
    await tester.pumpWidget(board(pos, null));
    const move = NormalMove(from: Square.e2, to: Square.e4);
    await tester.pumpWidget(board(pos.play(move), move));
    await tester.pump(const Duration(milliseconds: 120));
    _noErrors(tester);
    final boardRect = tester.getRect(find.byType(Chessboard));
    expect(boardRect.size, const Size(240, 240));
    final stackRect = tester.getRect(
      find
          .ancestor(of: find.byType(Chessboard), matching: find.byType(Stack))
          .first,
    );
    expect(stackRect, boardRect);
    await tester.pumpAndSettle();
  });
}

class _Counter extends StatefulWidget {
  const _Counter(this.name);
  final String name;

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int n = 0;

  @override
  Widget build(BuildContext context) => Center(
        child: TextButton(
          onPressed: () => setState(() => n++),
          child: Text('${widget.name}:$n'),
        ),
      );
}
