import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/account/account_hub_screen.dart';
import '../../features/account/chess_accounts_service.dart';
import '../../features/account/coach_report_screen.dart';
import '../../features/auth/onboarding_and_auth_screen.dart';
import '../../features/courses/courses_screen.dart';
import '../../features/endgames/endgames_screen.dart';
import '../../features/learn/learn_hub_screen.dart';
import '../../features/multiplayer/multiplayer_screen.dart';
import '../../features/openings/opening_tree_screen.dart';
import '../../features/openings/openings_screen.dart';
import '../../features/play/play_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/puzzles/puzzles_screen.dart';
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

final appRouterProvider = Provider<GoRouter>((ref) {
  final settings = ref.read(settingsProvider);
  final stats = ref.read(userStatsProvider);
  final startAtOnboarding =
      !settings.hasCompletedOnboarding && stats.xp == 0 && stats.savedGames.isEmpty;

  return GoRouter(
    initialLocation: startAtOnboarding ? '/onboarding' : '/train',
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
        builder: (_, _) => const AccountAuthScreen(),
      ),
      GoRoute(
        path: '/puzzles',
        builder: (_, _) => const PuzzlesScreen(),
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
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _MainShell(navigationShell: navigationShell);
        },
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

    const tabIcons = [
      (Icons.route_outlined, Icons.route_rounded),
      (Icons.sports_esports_outlined, Icons.sports_esports_rounded),
      (Icons.history_rounded, Icons.history_rounded),
    ];

    if (useSlimRail) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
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
                            tooltip: isAr ? 'الحساب والإعدادات' : 'Account & Settings',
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
                    icon: Icon(tabIcons[i].$1),
                    selectedIcon: Icon(tabIcons[i].$2),
                    label: Text(tabLabels[i]),
                  );
                }),
              ),
              const VerticalDivider(width: 0.7, thickness: 0.7),
              Expanded(child: navigationShell),
            ],
          ),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: (isDark ? AppColors.darkBg : AppColors.lightSurface)
              .withValues(alpha: 0.96),
          border: Border(
            top: BorderSide(
              color: (isDark ? AppColors.darkBorder : AppColors.lightBorder)
                  .withValues(alpha: 0.8),
              width: 0.6,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: NavigationBar(
            selectedIndex: navigationShell.currentIndex,
            onDestinationSelected: _onSelectBranch,
            destinations: List.generate(3, (i) {
              return NavigationDestination(
                icon: Icon(tabIcons[i].$1),
                selectedIcon: Icon(tabIcons[i].$2),
                label: tabLabels[i],
              );
            }),
          ),
        ),
      ),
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
