import 'dart:ui';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/account/account_hub_screen.dart';
import '../../features/account/chess_accounts_service.dart';
import '../../features/account/coach_report_screen.dart';
import '../../features/auth/onboarding_and_auth_screen.dart';
import '../../features/boss_battles/boss_catalog.dart';
import '../../features/boss_battles/engine/boss_models.dart';
import '../../features/boss_battles/nemesis_boss_generator.dart';
import '../../features/boss_battles/screens/boss_battle_screen.dart';
import '../../features/boss_battles/screens/boss_map_screen.dart';
import '../../features/multiplayer/multiplayer_screen.dart';
import '../../features/openings/openings_screen.dart';
import '../../features/play/play_screen.dart';
import '../../features/puzzles/puzzles_screen.dart';
import '../../features/review/post_game_screen.dart';
import '../../features/review/puzzle_theme_link.dart';
import '../../features/review/review_screen.dart';
import '../../features/settings/app_diagnostics_screen.dart';
import '../../features/social/social_screen.dart';
import '../../features/train/board_vision_and_rank_screen.dart';
import '../../features/train/flash_positions_screen.dart';
import '../../features/train/mistake_flashcards_screen.dart';
import '../../features/train/placement_test_screen.dart';
import '../../features/train/playout_and_position_lab_screen.dart';
import '../../features/train/train_home_screen.dart';
import '../motion/app_motion.dart';
import '../storage/app_storage.dart';
import 'shell_nav_state.dart';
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
        pageBuilder: (_, state) => AppMotion.sheetPage(
          state: state,
          child: const AccountHubScreen(initialTab: 1),
        ),
      ),
      GoRoute(
        path: '/coach-report',
        pageBuilder: (_, state) =>
            AppMotion.sheetPage(state: state, child: const CoachReportScreen()),
      ),
      GoRoute(
        path: '/account-auth',
        pageBuilder: (_, state) => AppMotion.sheetPage(
          state: state,
          child: AccountAuthScreen(
            initialMode: switch (state.uri.queryParameters['mode']) {
              'register' => 1,
              'recover' => 2,
              _ => 0,
            },
          ),
        ),
      ),
      GoRoute(
        path: '/puzzles/theme/:theme',
        pageBuilder: (_, state) => AppMotion.matchPage(
          state: state,
          child: PuzzleThemeLinkScreen(
            themeId: state.pathParameters['theme'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/post-game',
        pageBuilder: (_, state) =>
            AppMotion.matchPage(state: state, child: const PostGameScreen()),
      ),
      GoRoute(
        path: '/flash-positions',
        pageBuilder: (_, state) => AppMotion.drillPage(
          state: state,
          child: const FlashPositionsScreen(),
        ),
      ),
      GoRoute(
        path: '/opening-tree',
        redirect: (_, _) => '/openings',
      ),
      // 4-Tab Morphing Navigation Shell:
      // 0: تعلّم (Learn) | 1: ألغاز (Puzzles) | 2: العب (Play) | 3: مباريات (Games)
      // Profile / Account sits cleanly in the top bar.
      StatefulShellRoute(
        builder: (context, state, navigationShell) {
          return _MainShell(navigationShell: navigationShell);
        },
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
                builder: (_, state) {
                  final tab = switch (state.uri.queryParameters['tab']) {
                    'courses' || 'foundations' => 0,
                    'openings' => 1,
                    'endgames' => 2,
                    _ => null,
                  };
                  return TrainHomeScreen(initialTab: tab);
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/puzzles',
                builder: (_, _) => const PuzzlesScreen(inShell: true),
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
        redirect: (_, _) => '/train',
      ),
      GoRoute(
        path: '/profile',
        pageBuilder: (_, state) => AppMotion.sheetPage(
          state: state,
          child: const AccountHubScreen(initialTab: 0),
        ),
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (_, state) => AppMotion.sheetPage(
          state: state,
          child: const AccountHubScreen(initialTab: 1),
        ),
      ),
      GoRoute(
        path: '/diagnostics',
        redirect: (_, _) => kDebugMode ? null : '/train',
        pageBuilder: (_, state) => AppMotion.sheetPage(
          state: state,
          child: const AppDiagnosticsScreen(),
        ),
      ),
      GoRoute(
        path: '/courses',
        redirect: (_, _) => '/train?tab=courses',
      ),
      GoRoute(
        path: '/openings',
        pageBuilder: (_, state) => AppMotion.drillPage(
          state: state,
          child: const OpeningsScreen(autoStartWhenIdle: true),
        ),
      ),
      GoRoute(
        path: '/endgames',
        redirect: (_, _) => '/train?tab=endgames',
      ),
      GoRoute(
        path: '/placement',
        pageBuilder: (_, state) => AppMotion.drillPage(
          state: state,
          child: const PlacementTestScreen(),
        ),
      ),
      GoRoute(
        path: '/roadmap',
        pageBuilder: (_, state) => AppMotion.sheetPage(
          state: state,
          child: const LearningRoadmapScreen(),
        ),
      ),
      GoRoute(
        path: '/flashcards',
        pageBuilder: (_, state) => AppMotion.drillPage(
          state: state,
          child: const MistakeFlashcardsScreen(),
        ),
      ),
      GoRoute(
        path: '/playout',
        pageBuilder: (_, state) =>
            AppMotion.drillPage(state: state, child: const PlayoutScreen()),
      ),
      GoRoute(
        path: '/position-lab',
        pageBuilder: (_, state) => AppMotion.drillPage(
          state: state,
          child: const PositionAnalyzerScreen(),
        ),
      ),
      GoRoute(
        path: '/board-vision',
        pageBuilder: (_, state) => AppMotion.drillPage(
          state: state,
          child: const BoardVisionScreen(),
        ),
      ),
      GoRoute(
        path: '/rank-test',
        pageBuilder: (_, state) =>
            AppMotion.drillPage(state: state, child: const RankTestScreen()),
      ),
      GoRoute(
        path: '/multiplayer',
        pageBuilder: (_, state) => AppMotion.matchPage(
          state: state,
          child: const MultiplayerScreen(),
        ),
      ),
      GoRoute(
        path: '/boss-battles',
        // Deep link: /boss-battles?stage=<stageId>[&difficulty=<tier>]
        // opens that stage's sheet on the map (used by friend challenges).
        pageBuilder: (_, state) {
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
          return AppMotion.matchPage(
            state: state,
            child: BossMapScreen(
              key: ValueKey('boss-map-${stage?.wire}-${diff?.wire}'),
              initialStage: stage,
              initialDifficulty: diff,
            ),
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
                  ref.read(userStatsProvider).isBossStageUnlocked(stageId.wire) ||
                  (state.uri.queryParameters['nemesis'] == '1' &&
                      stageId ==
                          NemesisBossGenerator.generate(
                            stats: ref.read(userStatsProvider),
                          ).stage.id);
          if (!meta.isPlayableInCurrentBuild || !unlocked) {
            return '/boss-battles';
          }
          return null;
        },
        pageBuilder: (_, state) {
          final stageId = BossStageId.fromWire(
            state.pathParameters['stageId'] ?? 'hex_king',
          );
          final diff = BossDifficulty.fromWire(
            state.uri.queryParameters['difficulty'] ?? 'easy',
          );
          return AppMotion.matchPage(
            state: state,
            child: BossBattleScreen(stageId: stageId, difficulty: diff),
          );
        },
      ),
      GoRoute(
        path: '/social',
        pageBuilder: (_, state) =>
            AppMotion.sheetPage(state: state, child: const SocialScreen()),
      ),
      GoRoute(
        path: '/auth/lichess',
        redirect: (_, state) {
          final done = ref.read(settingsProvider).hasCompletedOnboarding;
          final q = state.uri.query;
          final base = done ? '/account-auth' : '/onboarding';
          return q.isEmpty ? base : '$base?$q';
        },
      ),
      GoRoute(
        path: '/lichess',
        redirect: (_, state) {
          final done = ref.read(settingsProvider).hasCompletedOnboarding;
          final q = state.uri.query;
          final base = done ? '/account-auth' : '/onboarding';
          return q.isEmpty ? base : '$base?$q';
        },
      ),
    ],
  );
});

class _MainShell extends ConsumerWidget {
  const _MainShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _onSelectBranch(WidgetRef ref, int idx) {
    ref.read(shellNavBranchMapProvider.notifier).clearBranch(idx);
    navigationShell.goBranch(
      idx,
      initialLocation: idx == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shellUi = ref.watch(
      settingsProvider.select(
        (st) => (
          isArabic: st.isArabic,
          reduceVisualEffects: st.reduceVisualEffects,
        ),
      ),
    );
    final isAr = shellUi.isArabic;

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

    final screenSize = MediaQuery.sizeOf(context);
    final useSlimRail =
        screenSize.width >= 960 && screenSize.width > screenSize.height;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final navItems = [
      FloatingNavTabItem(
        label: isAr ? 'تعلّم' : 'Learn',
        icon: Icons.school_outlined,
        selectedIcon: Icons.school_rounded,
      ),
      FloatingNavTabItem(
        label: isAr ? 'ألغاز' : 'Puzzles',
        icon: Icons.extension_outlined,
        selectedIcon: Icons.extension_rounded,
      ),
      FloatingNavTabItem(
        label: isAr ? 'العب' : 'Play',
        icon: Icons.sports_esports_outlined,
        selectedIcon: Icons.sports_esports_rounded,
      ),
      FloatingNavTabItem(
        label: isAr ? 'مباريات' : 'Games',
        icon: Icons.analytics_outlined,
        selectedIcon: Icons.analytics_rounded,
      ),
    ];

    final hideNav = ref.watch(
      shellNavBranchMapProvider.select(
        (map) => map[navigationShell.currentIndex] ?? false,
      ),
    );
    Widget? bottomBar;
    if (!useSlimRail && !hideNav) {
      bottomBar = FloatingGlassNavBar(
        items: navItems,
        selectedIndex: navigationShell.currentIndex,
        onSelected: (idx) => _onSelectBranch(ref, idx),
        reduceMotion: shellUi.reduceVisualEffects,
      );
    }

    return Scaffold(
      body: Row(
        children: [
          if (useSlimRail && !hideNav) ...[
            SafeArea(
              left: !isRtl,
              right: isRtl,
              child: NavigationRail(
                minWidth: 76,
                selectedIndex: navigationShell.currentIndex,
                extended: false,
                labelType: NavigationRailLabelType.all,
                groupAlignment: -0.6,
                onDestinationSelected: (idx) => _onSelectBranch(ref, idx),
                leading: const Padding(
                  padding: EdgeInsets.only(top: 12, bottom: 18),
                  child: ChessMindBrandLogo(size: 34),
                ),
                trailing: Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: IconButton(
                        tooltip:
                            isAr ? 'الحساب والإعدادات' : 'Account & Settings',
                        onPressed: () => context.push('/account'),
                        icon: const Icon(Icons.person_outline_rounded),
                      ),
                    ),
                  ),
                ),
                destinations: List.generate(navItems.length, (i) {
                  return NavigationRailDestination(
                    icon: Icon(navItems[i].icon),
                    selectedIcon: Icon(navItems[i].selectedIcon),
                    label: Text(navItems[i].label),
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
