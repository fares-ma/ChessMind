import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/motion/app_motion.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/config/app_edition.dart';
import '../../core/platform/platform_compat.dart';
import '../../core/services/app_update_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';
import '../auth/auth_error_text.dart';
import '../profile/player_card_view.dart';
import '../profile/profile_screen.dart';
import '../settings/settings_screen.dart';

/// Unified 2-tab Profile & Settings screen (`الرتب` | `الإعدادات`),
/// matching Lotus Chess's calm single-destination account & preferences hub.
class AccountHubScreen extends ConsumerStatefulWidget {
  const AccountHubScreen({super.key, this.initialTab = 1});

  /// `0` = Ranks / Profile (`الرتب`), `1` = Settings (`الإعدادات`).
  final int initialTab;

  @override
  ConsumerState<AccountHubScreen> createState() => _AccountHubScreenState();
}

class _AccountHubScreenState extends ConsumerState<AccountHubScreen> {
  late int _tab = widget.initialTab.clamp(0, 1);

  @override
  void didUpdateWidget(covariant AccountHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _tab = widget.initialTab.clamp(0, 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(settingsProvider.select((s) => s.isArabic));
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final availableUpdate = ref.watch(availableUpdateProvider);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        leading: const LotusBackOrHomeButton(),
        title: Text(
          _tab == 0
              ? (isAr ? 'الملف الشخصي' : 'Profile')
              : (isAr ? 'الإعدادات' : 'Settings'),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 22),
        ),
        actions: [
          if (_tab == 0)
            IconButton(
              tooltip: isAr ? 'مشاركة بطاقة اللاعب' : 'Share Player Card',
              onPressed: () => PlayerCardScreen.open(context),
              icon: const Icon(Icons.ios_share_rounded),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (!isIosPlatform &&
                AppEditionConfig.enableApkSelfUpdate &&
                availableUpdate != null &&
                availableUpdate.hasUpdate)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: LotusElevatedCard(
                  onTap: kDebugMode ? () => context.push('/diagnostics') : null,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.system_update_rounded,
                        color: theme.colorScheme.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isAr
                              ? 'يتوفر تحديث جديد v${availableUpdate.latestVersion}'
                              : 'Update available: v${availableUpdate.latestVersion}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: muted,
                          ),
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
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: AnimatedSlidingPillTabs(
                  key: const ValueKey('profile_settings_tabs'),
                  labels: isAr
                      ? const ['الرتب', 'الإعدادات']
                      : const ['Ranks', 'Settings'],
                  icons: const [
                    Icons.workspace_premium_outlined,
                    Icons.settings_outlined,
                  ],
                  selectedIndex: _tab,
                  onChanged: (idx) => setState(() => _tab = idx),
                ),
              ),
            ),
            Expanded(
              child: _tab == 0
                  ? const ProfileScreen(embedded: true)
                  : const SettingsScreen(embedded: true),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> openChangePasswordDialog(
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
                  labelText: isAr
                      ? 'كلمة المرور الجديدة (8+ أحرف)'
                      : 'New Password (8+ chars)',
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
