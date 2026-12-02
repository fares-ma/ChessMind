import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/onboarding_and_auth_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/learn/learn_hub_screen.dart';
import '../../features/openings/opening_tree_screen.dart';
import '../../features/play/play_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/puzzles/puzzles_screen.dart';
import '../../features/review/review_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/train/board_vision_and_rank_screen.dart';
import '../../features/train/flash_positions_screen.dart';
import '../../features/train/mistake_flashcards_screen.dart';
import '../../features/train/placement_test_screen.dart';
import '../../features/train/playout_and_position_lab_screen.dart';
import '../l10n/app_strings.dart';
import '../storage/app_storage.dart';
import '../theme/app_theme.dart';
import '../widgets/brand_widgets.dart';
import '../widgets/responsive_layout.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final settings = ref.read(settingsProvider);
  final stats = ref.read(userStatsProvider);
  final startAtOnboarding =
      !settings.hasCompletedOnboarding && stats.xp == 0 && stats.savedGames.isEmpty;

  return GoRouter(
    initialLocation: startAtOnboarding ? '/onboarding' : '/home',
    routes: [
      GoRoute(
        path: '/onboarding',
        builder: (_, _) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/account',
        builder: (_, _) => const AccountAuthScreen(),
      ),
      GoRoute(
        path: '/flash-positions',
        builder: (_, _) => const FlashPositionsScreen(),
      ),
      GoRoute(
        path: '/opening-tree',
        builder: (_, _) => const OpeningTreeScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _MainShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (_, _) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/learn',
                builder: (_, _) => const LearnHubScreen(),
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
                path: '/puzzles',
                builder: (_, _) => const PuzzlesScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/review',
                builder: (_, _) => const ReviewScreen(),
              ),
            ],
          ),
        ],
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
        path: '/courses',
        builder: (_, _) => const LearnHubScreen(initialTab: 0),
      ),
      GoRoute(
        path: '/openings',
        builder: (_, _) => const LearnHubScreen(initialTab: 1),
      ),
      GoRoute(
        path: '/endgames',
        builder: (_, _) => const LearnHubScreen(initialTab: 2),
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
    final s = AppStrings.of(settings.isArabic);
    final width = MediaQuery.sizeOf(context).width;
    final isTablet = ResponsiveLayout.isTablet(width);
    final isExpanded = ResponsiveLayout.isExpandedTablet(width);

    if (isTablet) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: navigationShell.currentIndex,
                extended: isExpanded,
                labelType: isExpanded
                    ? NavigationRailLabelType.none
                    : NavigationRailLabelType.all,
                onDestinationSelected: _onSelectBranch,
                leading: const Padding(
                  padding: EdgeInsets.only(top: 8, bottom: 8),
                  child: ChessMindBrandLogo(size: 38),
                ),
                destinations: [
                  NavigationRailDestination(
                    icon: const Icon(Icons.home_outlined),
                    selectedIcon: const Icon(Icons.home_rounded),
                    label: Text(s.navHome),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.school_outlined),
                    selectedIcon: const Icon(Icons.school_rounded),
                    label: Text(s.navLearn),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.sports_esports_outlined),
                    selectedIcon: const Icon(Icons.sports_esports_rounded),
                    label: Text(s.navPlay),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.extension_outlined),
                    selectedIcon: const Icon(Icons.extension_rounded),
                    label: Text(s.navPuzzles),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.analytics_outlined),
                    selectedIcon: const Icon(Icons.analytics_rounded),
                    label: Text(s.navReview),
                  ),
                ],
              ),
              const VerticalDivider(width: 1, thickness: 1),
              Expanded(child: navigationShell),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 76),
              child: navigationShell,
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 8,
            child: SafeArea(
              top: false,
              child: FloatingNavBarContainer(
                enableGlass: !settings.reduceVisualEffects,
                child: NavigationBar(
                  selectedIndex: navigationShell.currentIndex,
                  onDestinationSelected: _onSelectBranch,
                  destinations: [
                    NavigationDestination(
                      icon: const Icon(Icons.home_outlined),
                      selectedIcon: const Icon(Icons.home_rounded),
                      label: s.navHome,
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.school_outlined),
                      selectedIcon: const Icon(Icons.school_rounded),
                      label: s.navLearn,
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.sports_esports_outlined),
                      selectedIcon: const Icon(Icons.sports_esports_rounded),
                      label: s.navPlay,
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.extension_outlined),
                      selectedIcon: const Icon(Icons.extension_rounded),
                      label: s.navPuzzles,
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.analytics_outlined),
                      selectedIcon: const Icon(Icons.analytics_rounded),
                      label: s.navReview,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Hybrid Adaptive iOS floating pill container:
/// Uses subtle Apple glass blur when [enableGlass] is true, and zero-GPU flat
/// translucency when Ultra Performance Mode is enabled on weak tablets.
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
        .withValues(alpha: enableGlass ? (isDark ? 0.78 : 0.84) : 0.97);
    final inner = DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: isDark ? 0.12 : 0.08),
          width: 0.6,
        ),
      ),
      child: child,
    );

    if (!enableGlass) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: inner,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: inner,
      ),
    );
  }
}
