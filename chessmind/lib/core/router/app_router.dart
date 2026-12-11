import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/account/account_hub_screen.dart';
import '../../features/account/chess_accounts_service.dart';
import '../../features/account/coach_report_screen.dart';
import '../../features/auth/onboarding_and_auth_screen.dart';
import '../../features/boss_battles/boss_catalog.dart';
import '../../features/boss_battles/engine/boss_models.dart';
import '../../features/boss_battles/screens/boss_battle_screen.dart';
import '../../features/boss_battles/screens/boss_map_screen.dart';
import '../../features/courses/courses_screen.dart';
import '../../features/endgames/endgames_screen.dart';
import '../../features/learn/learn_hub_screen.dart';
import '../../features/multiplayer/multiplayer_screen.dart';
import '../../features/openings/opening_tree_screen.dart';
import '../../features/openings/openings_screen.dart';
import '../../features/play/play_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/puzzles/puzzles_screen.dart';
import '../../features/review/post_game_screen.dart';
import '../../features/review/puzzle_theme_link.dart';
import '../../features/review/review_screen.dart';
import '../../features/settings/app_diagnostics_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/social/social_screen.dart';
import '../../features/train/board_vision_and_rank_screen.dart';
import '../../features/train/flash_positions_screen.dart';
import '../../features/train/mistake_flashcards_screen.dart';
import '../../features/train/placement_test_screen.dart';
import '../../features/train/playout_and_position_lab_screen.dart';
import '../../features/train/train_home_screen.dart';
import '../storage/app_storage.dart';
import '../theme/app_theme.dart';
import '../widgets/brand_widgets.dart';
import '../widgets/celebration_watcher.dart';
import '../widgets/shell_transitions.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final settings = ref.read(settingsProvider);
  final stats = ref.read(userStatsProvider);
  final startAtOnboarding =
      !settings.hasCompletedOnboarding && stats.xp == 0 && stats.savedGames.isEmpty;

  return GoRouter(
    initialLocation: startAtOnboarding ? '/onboarding' : '/train',
    errorBuilder: (context, state) {
      final isAr = ref.read(settingsProvider).isArabic;
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.explore_off_rounded, size: 42),
                const SizedBox(height: 12),
                Text(
                  isAr ? 'الصفحة غير موجودة' : 'Page not found',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () => context.go('/train'),
                  child: Text(isAr ? 'العودة للتدريب' : 'Back to Training'),
                ),
              ],
            ),
          ),
        ),
      );
    },
    routes: [
      GoRoute(
        path: '/home',
        redirect: (_, _) => '/train',
      ),
      GoRoute(
        path: '/review',
        redirect: (_, _) => '/games',
      ),
      GoRoute(
        path: '/onboarding',
        builder: (_, _) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/account',
        builder: (_, _) => const AccountHubScreen(),
      ),
      GoRoute(
        path: '/coach-report',
        builder: (_, _) => const CoachReportScreen(),
      ),
      GoRoute(
        path: '/account-auth',
        builder: (_, state) => AccountAuthScreen(
          initialMode: switch (state.uri.queryParameters['mode']) {
            'register' => 1,
            'recover' => 2,
            _ => 0,
          },
        ),
      ),
      GoRoute(
        path: '/puzzles',
        builder: (_, _) => const PuzzlesScreen(),
      ),
      GoRoute(
        path: '/puzzles/theme/:theme',
        builder: (_, state) => PuzzleThemeLinkScreen(
          themeId: state.pathParameters['theme'] ?? '',
        ),
      ),
      GoRoute(
        path: '/post-game',
        builder: (_, _) => const PostGameScreen(),
      ),
      GoRoute(
        path: '/flash-positions',
        builder: (_, _) => const FlashPositionsScreen(),
      ),
      GoRoute(
        path: '/opening-tree',
        builder: (_, _) => const OpeningTreeScreen(),
      ),
      // True Lotus 3-Tab Navigation Shell:
      // 0: المسار (Learn / Snake Path) | 1: اللعب (Play) | 2: المباريات (Games)
      // Profile / Account sits cleanly as a circular avatar button in the top bar.
      StatefulShellRoute(
        builder: (context, state, navigationShell) {
          return _MainShell(navigationShell: navigationShell);
        },
        // Same state preservation as `.indexedStack`, plus a short
        // fade-through when switching tabs (instant under reduce motion).
        navigatorContainerBuilder: (context, navigationShell, children) =>
            FadeThroughBranchContainer(
              currentIndex: navigationShell.currentIndex,
              children: children,
            ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/train',
                builder: (_, _) => const TrainHomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/play',
                builder: (_, _) => const PlayScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/games',
                builder: (_, _) => const ReviewScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/learn',
        builder: (_, _) => const LearnHubScreen(),
      ),
      GoRoute(
        path: '/profile',
        builder: (_, _) => const ProfileScreen(),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, _) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/diagnostics',
        builder: (_, _) => const AppDiagnosticsScreen(),
      ),
      GoRoute(
        path: '/courses',
        builder: (_, _) => const CoursesScreen(),
      ),
      GoRoute(
        path: '/openings',
        builder: (_, _) => const OpeningsScreen(),
      ),
      GoRoute(
        path: '/endgames',
        builder: (_, _) => const EndgamesScreen(),
      ),
      GoRoute(
        path: '/placement',
        builder: (_, _) => const PlacementTestScreen(),
      ),
      GoRoute(
        path: '/roadmap',
        builder: (_, _) => const LearningRoadmapScreen(),
      ),
      GoRoute(
        path: '/flashcards',
        builder: (_, _) => const MistakeFlashcardsScreen(),
      ),
      GoRoute(
        path: '/playout',
        builder: (_, _) => const PlayoutScreen(),
      ),
      GoRoute(
        path: '/position-lab',
        builder: (_, _) => const PositionAnalyzerScreen(),
      ),
      GoRoute(
        path: '/board-vision',
        builder: (_, _) => const BoardVisionScreen(),
      ),
      GoRoute(
        path: '/rank-test',
        builder: (_, _) => const RankTestScreen(),
      ),
      GoRoute(
        path: '/multiplayer',
        builder: (_, _) => const MultiplayerScreen(),
      ),
      GoRoute(
        path: '/boss-battles',
        // Deep link: /boss-battles?stage=<stageId>[&difficulty=<tier>]
        // opens that stage's sheet on the map (used by friend challenges).
        builder: (_, state) {
          final rawStage = state.uri.queryParameters['stage'];
          final rawDiff = state.uri.queryParameters['difficulty'];
          final stage = rawStage == null
              ? null
              : BossStageId.values
                  .where((s) => s.wire == rawStage.trim())
                  .firstOrNull;
          final diff = rawDiff == null
              ? null
              : BossDifficulty.values
                  .where((d) => d.wire == rawDiff.trim())
                  .firstOrNull;
          return BossMapScreen(
            key: ValueKey('boss-map-${stage?.wire}-${diff?.wire}'),
            initialStage: stage,
            initialDifficulty: diff,
          );
        },
      ),
      GoRoute(
        path: '/boss-battles/play/:stageId',
        redirect: (_, state) {
          final stageId = BossStageId.fromWire(
            state.pathParameters['stageId'] ?? 'hex_king',
          );
          final meta = BossCatalog.byId(stageId);
          final unlocked =
              (ref.read(sharedPreferencesProvider).getBool(kBossFreePlayKey) ??
                      false) ||
                  ref.read(userStatsProvider).isBossStageUnlocked(stageId.wire);
          if (!meta.isPlayableInCurrentBuild || !unlocked) {
            return '/boss-battles';
          }
          return null;
        },
        builder: (_, state) {
          final stageId = BossStageId.fromWire(
            state.pathParameters['stageId'] ?? 'hex_king',
          );
          final diff = BossDifficulty.fromWire(
            state.uri.queryParameters['difficulty'] ?? 'easy',
          );
          return BossBattleScreen(stageId: stageId, difficulty: diff);
        },
      ),
      GoRoute(
        path: '/social',
        builder: (_, _) => const SocialScreen(),
      ),
      GoRoute(
        path: '/auth/lichess',
        redirect: (_, state) {
          final done = ref.read(settingsProvider).hasCompletedOnboarding;
          return done ? '/account-auth' : '/onboarding';
        },
      ),
      GoRoute(
        path: '/lichess',
        redirect: (_, state) {
          final done = ref.read(settingsProvider).hasCompletedOnboarding;
          return done ? '/account-auth' : '/onboarding';
        },
      ),
    ],
  );
});

class _MainShell extends ConsumerWidget {
  const _MainShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _onSelectBranch(int idx) {
    navigationShell.goBranch(
      idx,
      initialLocation: idx == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;

    ref.listen<AccountSyncState>(accountSyncProvider, (prev, next) {
      if ((prev?.isSyncing ?? false) &&
          !next.isSyncing &&
          next.newlyAddedCount > 0 &&
          context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 3),
              behavior: SnackBarBehavior.floating,
              content: Text(
                isAr
                    ? 'تمت مزامنة ${next.newlyAddedCount} مباراة جديدة تلقائياً ✓'
                    : 'Auto-synced ${next.newlyAddedCount} new games ✓',
              ),
            ),
          );
      }
    });

    final width = MediaQuery.sizeOf(context).width;
    final useSlimRail = width >= 720;

    final tabLabels = isAr
        ? const ['تعلّم', 'العب', 'مباريات']
        : const ['Learn', 'Play', 'Games'];

    // Lotus Chess 4.0.6 tab glyphs (assets/icons/tab_bar/*_solid.svg),
    // tinted by the bar's selected / unselected icon theme.
    const tabIcons = [
      ('assets/icons/tab_bar/learn_solid.svg', Icons.route_rounded),
      ('assets/icons/tab_bar/play_solid.svg', Icons.sports_esports_rounded),
      ('assets/icons/tab_bar/games_solid.svg', Icons.insert_chart_rounded),
    ];

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    Widget? bottomBar;
    if (!useSlimRail) {
      // Lotus-style floating pill: three calm items, the selected one sits
      // on a soft grey capsule. No glass blur, no colour fills.
      final onSurface = theme.colorScheme.onSurface;
      bottomBar = SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                color: onSurface.withValues(alpha: isDark ? 0.08 : 0.06),
                width: 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.08),
                  blurRadius: 18,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: NavigationBarTheme(
                data: NavigationBarThemeData(
                  height: 60,
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  indicatorColor: onSurface.withValues(alpha: 0.07),
                  indicatorShape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                  ),
                  labelBehavior:
                      NavigationDestinationLabelBehavior.alwaysShow,
                  labelTextStyle: WidgetStateProperty.resolveWith(
                    (states) => TextStyle(
                      fontSize: 11,
                      fontWeight: states.contains(WidgetState.selected)
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: states.contains(WidgetState.selected)
                          ? onSurface
                          : onSurface.withValues(alpha: 0.45),
                    ),
                  ),
                ),
                child: NavigationBar(
                  elevation: 0,
                  selectedIndex: navigationShell.currentIndex,
                  onDestinationSelected: _onSelectBranch,
                  destinations: List.generate(3, (i) {
                    return NavigationDestination(
                      icon: ShellTabIcon(
                          asset: tabIcons[i].$1, fallback: tabIcons[i].$2),
                      selectedIcon: ShellTabIcon(
                        asset: tabIcons[i].$1,
                        fallback: tabIcons[i].$2,
                        selected: true,
                      ),
                      label: tabLabels[i],
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: Row(
        children: [
          if (useSlimRail) ...[
            SafeArea(
              right: false,
              child: NavigationRail(
                minWidth: 76,
                selectedIndex: navigationShell.currentIndex,
                extended: false,
                labelType: NavigationRailLabelType.all,
                groupAlignment: -0.6,
                onDestinationSelected: _onSelectBranch,
                leading: const Padding(
                  padding: EdgeInsets.only(top: 12, bottom: 18),
                  child: ChessMindBrandLogo(size: 34),
                ),
                trailing: Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: isAr ? 'المجتمع والأندية' : 'Social & Clubs',
                            onPressed: () => context.push('/social'),
                            icon: const Icon(Icons.groups_rounded),
                          ),
                          const SizedBox(height: 6),
                          IconButton(
                            tooltip: isAr ? 'اللعب أونلاين' : 'Online Multiplayer',
                            onPressed: () => context.push('/multiplayer'),
                            icon: const Icon(Icons.public_rounded),
                          ),
                          const SizedBox(height: 6),
                          IconButton(
                            tooltip:
                                isAr ? 'الحساب والإعدادات' : 'Account & Settings',
                            onPressed: () => context.push('/account'),
                            icon: const Icon(Icons.person_outline_rounded),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                destinations: List.generate(3, (i) {
                  return NavigationRailDestination(
                    icon: ShellTabIcon(
                      asset: tabIcons[i].$1,
                      fallback: tabIcons[i].$2,
                    ),
                    selectedIcon: ShellTabIcon(
                      asset: tabIcons[i].$1,
                      fallback: tabIcons[i].$2,
                      selected: true,
                    ),
                    label: Text(tabLabels[i]),
                  );
                }),
              ),
            ),
            const VerticalDivider(width: 0.7, thickness: 0.7),
          ],
          Expanded(child: CelebrationWatcher(child: navigationShell)),
        ],
      ),
      bottomNavigationBar: bottomBar,
    );
  }
}

/// Preserved exported helper widget for backward test compatibility.
class FloatingNavBarContainer extends StatelessWidget {
  const FloatingNavBarContainer({
    super.key,
    required this.child,
    this.enableGlass = true,
  });

  final Widget child;
  final bool enableGlass;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = (isDark ? AppColors.darkSurface : AppColors.lightSurface)
        .withValues(alpha: enableGlass ? (isDark ? 0.82 : 0.88) : 0.97);
    final inner = DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: (isDark ? AppColors.darkBorder : AppColors.lightBorder)
              .withValues(alpha: 0.8),
          width: 0.6,
        ),
      ),
      child: child,
    );

    if (!enableGlass) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: inner,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: inner,
      ),
    );
  }
}
