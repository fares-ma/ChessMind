import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/chessmind_api_client.dart';
import '../../core/platform/platform_compat.dart';
import '../../core/services/app_update_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';
import '../auth/auth_error_text.dart';
import '../profile/ranks_and_badges.dart';
import 'chess_accounts_service.dart';
import 'connect_accounts_sheet.dart';
import '../../core/audio/app_haptics.dart';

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
    final availableUpdate = ref.watch(availableUpdateProvider);
    final isCloudActive = settings.useCloudServer &&
        !apiClient.isInOfflineCooldown;
    const engineEditionLabel = 'Stockfish 19 Full NNUE';

    return Scaffold(
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        leading: const LotusBackOrHomeButton(),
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
                              ? 'أوفلاين 100%: $engineEditionLabel • 983,404 افتتاح • 181,309 لغز • 162 درساً على جهازك.'
                              : '100% Offline: $engineEditionLabel • 983,404 openings • 181,309 puzzles • 162 lessons on device.'),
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
                        color: isCloudActive ? AppColors.emerald : muted,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isCloudActive
                          ? (isAr ? 'سحابي' : 'Cloud')
                          : (MediaQuery.sizeOf(context).width < 390
                              ? (isAr ? 'أوفلاين' : 'Offline')
                              : (isAr ? 'أوفلاين 100%' : '100% Offline')),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isCloudActive
                            ? AppColors.emerald
                            : theme.colorScheme.onSurfaceVariant,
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
              if (!isIosPlatform &&
                  availableUpdate != null &&
                  availableUpdate.hasUpdate) ...[
                LotusElevatedCard(
                  onTap: () => context.push('/diagnostics'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.system_update_rounded,
                        color: theme.colorScheme.primary,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAr
                                  ? 'يتوفر تحديث جديد v${availableUpdate.latestVersion}'
                                  : 'Update available: v${availableUpdate.latestVersion}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              isAr
                                  ? 'اضغط للتنزيل وتحديث نسختك'
                                  : 'Tap to download for your edition',
                              style: TextStyle(fontSize: 11.5, color: muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: isAr ? 'إغلاق' : 'Dismiss',
                        onPressed: () =>
                            ref.read(availableUpdateProvider.notifier).dismiss(),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              // Player Identity & Stats/Ranks Summary Card
              LotusElevatedCard(
                onTap: () => context.push('/profile'),
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    RankShieldEmblem(
                      rank: rank,
                      size: 52,
                      active: true,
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
                    LotusChevron(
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

              LotusSectionHeader(
                title: isAr ? 'السحابة والمزامنة' : 'Cloud & Sync',
              ),
              LotusGroupedList(
                children: [
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile.adaptive(
                      secondary: Icon(
                        Icons.bolt_rounded,
                        color: settings.useCloudServer
                            ? AppColors.emerald
                            : muted,
                      ),
                      title: Text(
                        isAr ? 'تسريع السيرفر السحابي' : 'Cloud Turbo Boost',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14.5,
                        ),
                      ),
                      subtitle: Text(
                        isAr
                            ? 'تحليل أعمق وأسرع + Syzygy 7-Piece + مزامنة تلقائية'
                            : 'Faster deep review, 7-piece Syzygy & cloud sync when online',
                        style: const TextStyle(fontSize: 12),
                      ),
                      value: settings.useCloudServer,
                      onChanged: settingsCtrl.setUseCloudServer,
                    ),
                  ),
                  LotusListRow(
                    icon: Icons.cloud_sync_outlined,
                    title: isAr ? 'حساب المزامنة السحابية' : 'Cloud Sync Account',
                    subtitle: settings.isRegisteredAccount
                        ? (settings.accountEmail.isNotEmpty
                            ? settings.accountEmail
                            : settings.displayName)
                        : (isAr
                              ? 'احفظ تقدمك والترسانة بين أجهزتك'
                              : 'Sync progress & repertoire across devices'),
                    trailingText: settings.isRegisteredAccount
                        ? (isAr ? 'متصل' : 'Synced')
                        : (isAr ? 'تسجيل' : 'Sign in'),
                    onTap: () => context.push('/account-auth'),
                  ),
                  if (settings.isRegisteredAccount)
                    LotusListRow(
                      icon: Icons.lock_reset_rounded,
                      title: isAr ? 'تغيير كلمة المرور' : 'Change Password',
                      subtitle: isAr
                          ? 'تحديث كلمة مرور حسابك السحابي'
                          : 'Update your cloud account password',
                      onTap: () => _openChangePasswordDialog(context, ref, isAr),
                    ),
                  LotusListRow(
                    icon: Icons.groups_rounded,
                    title: isAr ? 'الأصدقاء والأندية والمتصدرون' : 'Friends, Clubs & Leaderboards',
                    subtitle: isAr
                        ? 'أضف أصدقاء، انضم للأندية، ونافس عالمياً'
                        : 'Add friends, join clubs & climb leaderboards',
                    onTap: () {
                      appHaptic(ref);
                      context.push('/social');
                    },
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
                    subtitle: isAr ? 'اللغة الحالية: العربية' : 'Current: English',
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
                  LotusListRow(
                    icon: Icons.public_rounded,
                    title: isAr ? 'اللعب المباشر (أونلاين)' : 'Live Online Multiplayer',
                    subtitle: isAr
                        ? 'غرف خاصة، تحدي الأصدقاء، وبحث سريع'
                        : 'Private rooms, friend challenges & quick pairing',
                    onTap: () {
                      appHaptic(ref);
                      context.push('/multiplayer');
                    },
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

Future<void> _openChangePasswordDialog(
  BuildContext context,
  WidgetRef ref,
  bool isAr,
) async {
  final currentCtrl = TextEditingController();
  final newCtrl = TextEditingController();
  var busy = false;
  String? error;

  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(isAr ? 'تغيير كلمة المرور' : 'Change Password'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: currentCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: isAr ? 'كلمة المرور الحالية' : 'Current Password',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: isAr ? 'كلمة المرور الجديدة (8+ أحرف)' : 'New Password (8+ chars)',
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(
                  error!,
                  style: const TextStyle(color: AppColors.coral, fontSize: 12.5),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(ctx).pop(),
              child: Text(isAr ? 'إلغاء' : 'Cancel'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (newCtrl.text.length < 8 || currentCtrl.text.isEmpty) {
                        setD(() => error = isAr
                            ? 'أدخل كلمة المرور الحالية والجديدة (8+ أحرف)'
                            : 'Enter current & 8+ char new password');
                        return;
                      }
                      setD(() {
                        busy = true;
                        error = null;
                      });
                      final res = await ref
                          .read(chessMindApiClientProvider)
                          .changePassword(
                            currentPassword: currentCtrl.text,
                            newPassword: newCtrl.text,
                          );
                      if (!ctx.mounted) return;
                      setD(() => busy = false);
                      if (!res.success) {
                        setD(
                          () => error = authErrorText(
                            res.error,
                            isAr: isAr,
                            action: AuthAction.changePassword,
                          ),
                        );
                        return;
                      }
                      Navigator.of(ctx).pop();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isAr
                                  ? 'تم تحديث كلمة المرور بنجاح ✓'
                                  : 'Password updated successfully ✓',
                            ),
                          ),
                        );
                      }
                    },
              child: Text(isAr ? 'حفظ' : 'Save'),
            ),
          ],
        ),
      ),
    );
  } finally {
    currentCtrl.dispose();
    newCtrl.dispose();
  }
}
