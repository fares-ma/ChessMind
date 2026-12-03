import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/chessmind_api_client.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';
import '../profile/ranks_and_badges.dart';
import 'chess_accounts_service.dart';
import 'connect_accounts_sheet.dart';

/// Pure Lotus Profile & Accounts Hub using official Lotus Chess 4.0.6 labels.
/// Keeps online accounts, profile/stats/ranks, and quick preferences clean and
/// zero-duplication, with full settings in [SettingsScreen].
class AccountHubScreen extends ConsumerWidget {
  const AccountHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final settingsCtrl = ref.read(settingsProvider.notifier);
    final stats = ref.watch(userStatsProvider);
    final syncState = ref.watch(accountSyncProvider);
    final isAr = settings.isArabic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final rank = rankForXp(stats.xp);

    final displayName = settings.displayName.trim().isNotEmpty
        ? settings.displayName.trim()
        : (settings.lichessUsername.isNotEmpty
            ? settings.lichessUsername
            : (settings.chessComUsername.isNotEmpty
                ? settings.chessComUsername
                : (isAr ? 'لاعب ChessMind' : 'ChessMind Player')));

    final themeIndex = switch (settings.themeMode) {
      ThemeMode.system => 0,
      ThemeMode.light => 1,
      ThemeMode.dark => 2,
    };

    final apiClient = ref.watch(chessMindApiClientProvider);
    final isCloudActive = settings.useCloudServer &&
        settings.cloudEvalEnabled &&
        !apiClient.isInOfflineCooldown;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'الملف الشخصي' : 'Profile',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 22),
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 14),
            child: LotusPressable(
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      isCloudActive
                          ? (isAr
                              ? 'السيرفر الاختياري مفعّل، مع 983,404 افتتاح و181,309 لغز أوفلاين.'
                              : 'Optional server active. 983,404 openings & 181,309 puzzles stay 100% offline.')
                          : (isAr
                              ? 'أوفلاين 100%: Stockfish 19 Full NNUE • 983,404 افتتاح • 181,309 لغز • 162 درساً على جهازك.'
                              : '100% Offline: Stockfish 19 Full NNUE • 983,404 openings • 181,309 puzzles • 162 lessons on device.'),
                    ),
                  ),
                );
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkSurface
                      : AppColors.lightSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark
                        ? AppColors.darkBorder
                        : AppColors.lightBorder,
                    width: 0.75,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.emerald,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isCloudActive
                          ? (isAr ? 'سحابي' : 'Cloud')
                          : (isAr ? 'أوفلاين' : 'Offline'),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.emerald,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: WideReadingColumn(
          maxWidth: 760,
          horizontalPadding: 20,
          child: ListView(
            padding: const EdgeInsets.only(top: 10, bottom: 36),
            children: [
              // Player Identity & Stats/Ranks Summary Card
              LotusElevatedCard(
                onTap: () => context.push('/profile'),
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.darkSurfaceElevated
                            : AppColors.lightSurfaceElevated,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(rank.icon, size: 26),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontSize: 17,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${rank.title(isAr)} • Elo ${stats.effectiveElo} • ${stats.xp} XP',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: muted.withValues(alpha: 0.7),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // Online Accounts (exact Lotus labels: الحسابات على الإنترنت / اتصال / غير متصل)
              LotusSectionHeader(
                title: isAr ? 'الحسابات على الإنترنت' : 'Online accounts',
              ),
              LotusGroupedList(
                children: [
                  LotusListRow(
                    icon: Icons.public_rounded,
                    title: 'Lichess',
                    subtitle: settings.lichessUsername.isNotEmpty
                        ? settings.lichessUsername
                        : (isAr ? 'غير متصل' : 'Not connected'),
                    trailingText: syncState.isSyncing &&
                            settings.lichessUsername.isNotEmpty
                        ? (isAr ? 'جارٍ...' : 'Sync...')
                        : (settings.lichessUsername.isNotEmpty
                            ? (isAr ? 'تغيير' : 'Edit')
                            : (isAr ? 'اتصال' : 'Connect')),
                    onTap: () => ConnectAccountsSheet.show(
                      context,
                      initialPlatform: 'lichess',
                    ),
                  ),
                  LotusListRow(
                    icon: Icons.grid_view_rounded,
                    title: 'Chess.com',
                    subtitle: settings.chessComUsername.isNotEmpty
                        ? settings.chessComUsername
                        : (isAr ? 'غير متصل' : 'Not connected'),
                    trailingText: syncState.isSyncing &&
                            settings.chessComUsername.isNotEmpty
                        ? (isAr ? 'جارٍ...' : 'Sync...')
                        : (settings.chessComUsername.isNotEmpty
                            ? (isAr ? 'تغيير' : 'Edit')
                            : (isAr ? 'اتصال' : 'Connect')),
                    onTap: () => ConnectAccountsSheet.show(
                      context,
                      initialPlatform: 'chesscom',
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // Quick Appearance & Settings (exact Lotus labels)
              LotusSectionHeader(
                title: isAr ? 'المظهر' : 'Appearance',
              ),
              LotusSegmentedTabs(
                labels: isAr
                    ? const ['النظام', 'فاتح', 'داكن']
                    : const ['System', 'Light', 'Dark'],
                selectedIndex: themeIndex,
                onChanged: (idx) {
                  final mode = switch (idx) {
                    1 => ThemeMode.light,
                    2 => ThemeMode.dark,
                    _ => ThemeMode.system,
                  };
                  settingsCtrl.setThemeMode(mode);
                },
              ),
              const SizedBox(height: 12),
              LotusGroupedList(
                children: [
                  LotusListRow(
                    icon: Icons.translate_rounded,
                    title: isAr ? 'اختر اللغة' : 'Select Language',
                    subtitle: isAr ? 'العربية' : 'English',
                    trailingText: isAr ? 'English' : 'العربية',
                    onTap: settingsCtrl.toggleLocale,
                  ),
                  LotusListRow(
                    icon: Icons.bar_chart_rounded,
                    title: isAr ? 'إحصائيات والرتب' : 'Stats & Ranks',
                    subtitle: isAr
                        ? 'أداء الافتتاحيات، منافسوك، أفضل الانتصارات'
                        : 'Opening performance, rivals & best wins',
                    onTap: () => context.push('/profile'),
                  ),
                  LotusListRow(
                    icon: Icons.settings_outlined,
                    title: isAr ? 'الإعدادات' : 'Settings',
                    subtitle: isAr
                        ? 'الرقعة، الصوت، الألغاز، وضع زن، النسخ الاحتياطي'
                        : 'Board, sound, puzzles, Zen mode & data',
                    onTap: () => context.push('/settings'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
