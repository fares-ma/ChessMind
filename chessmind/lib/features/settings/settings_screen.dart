import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_edition.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/platform/platform_compat.dart';
import '../../core/services/daily_reminder_service.dart';
import '../../core/services/external_ai_coach_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../account/account_hub_screen.dart' show openChangePasswordDialog;
import '../account/chess_accounts_service.dart';
import '../account/connect_accounts_sheet.dart';
import '../../core/audio/app_haptics.dart';
import '../../core/audio/audio_mix.dart';
import '../../core/audio/chess_sound_service.dart';
import '../../core/audio/review_voice/review_voice_pack.dart';
import '../../core/audio/review_voice/review_voice_samples.dart';
import '../../core/audio/voice_coach_service.dart';
import 'board_style_picker.dart';

/// Pure Lotus Monochrome Settings Screen — uses official Lotus Chess 4.0.6
/// Arabic & English terminology, zero developer jargon on the main surface,
/// and all optional server / external AI fields tucked inside Advanced Settings.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.embedded = false});

  /// When true, renders the scrollable body without wrapping in a nested
  /// [Scaffold]/[AppBar] (used inside the unified 2-tab [AccountHubScreen]).
  final bool embedded;

  String _maskToken(String token) {
    final trimmed = token.trim();
    if (trimmed.isEmpty) return '-';
    if (trimmed.length <= 8) return '••••••••';
    return '${trimmed.substring(0, 4)}••••${trimmed.substring(trimmed.length - 4)}';
  }

  Future<void> _editTextValue(
    BuildContext context, {
    required String title,
    required String current,
    required String hintText,
    required AppStrings s,
    required void Function(String) onSave,
    bool obscureText = false,
  }) async {
    final textCtrl = TextEditingController(text: current);
    var hidden = obscureText;
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: textCtrl,
            obscureText: hidden,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              hintText: hintText,
              suffixIcon: obscureText
                  ? IconButton(
                      tooltip: hidden
                          ? (s.isArabic ? 'إظهار' : 'Show')
                          : (s.isArabic ? 'إخفاء' : 'Hide'),
                      icon: Icon(
                        hidden
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () =>
                          setDialogState(() => hidden = !hidden),
                    )
                  : null,
            ),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(textCtrl.text.trim()),
              child: Text(s.confirm),
            ),
          ],
        ),
      ),
    );
    textCtrl.dispose();
    if (res != null) {
      onSave(res);
    }
  }

  Future<void> _exportBackup(
    BuildContext context,
    WidgetRef ref,
    AppStrings s,
  ) async {
    final json = ref.read(userStatsProvider.notifier).exportBackupJson();
    var copied = true;
    try {
      await Clipboard.setData(ClipboardData(text: json));
    } catch (_) {
      // Web browsers may block clipboard writes (no focus / permission).
      copied = false;
    }
    if (!context.mounted) return;
    if (copied) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.backupCopied)),
      );
      return;
    }
    final isAr = ref.read(settingsProvider).isArabic;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'انسخ النسخة الاحتياطية' : 'Copy your backup'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isAr
                    ? 'لم يسمح المتصفح بالنسخ التلقائي. حدّد النص بالكامل وانسخه، ثم احفظه في مكان آمن.'
                    : 'Your browser blocked automatic copying. Select all of the text below, copy it, and keep it somewhere safe.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: SingleChildScrollView(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText(
                      json,
                      style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.confirm),
          ),
        ],
      ),
    );
  }

  Future<void> _importBackup(
    BuildContext context,
    WidgetRef ref,
    AppStrings s,
  ) async {
    final textCtrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.importProgress),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: textCtrl,
            minLines: 4,
            maxLines: 8,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              hintText: s.pasteBackupHint,
              border: const OutlineInputBorder(),
            ),
            autofocus: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(textCtrl.text),
            child: Text(s.confirm),
          ),
        ],
      ),
    );
    textCtrl.dispose();
    if (raw == null || raw.trim().isEmpty) return;

    final ok = await ref.read(userStatsProvider.notifier).importBackupJson(raw);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? s.backupRestored : s.backupInvalid),
        backgroundColor: ok ? AppColors.emerald : AppColors.coral,
      ),
    );
  }

  void _openBoardStyleSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => Consumer(
        builder: (ctx, sheetRef, _) {
          final settings = sheetRef.watch(settingsProvider);
          final ctrl = sheetRef.read(settingsProvider.notifier);
          final isAr = settings.isArabic;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isAr ? 'نمط الرقعة' : 'Board style',
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  BoardStylePicker(
                    isArabic: isAr,
                    boardTheme: settings.boardTheme,
                    pieceSet: settings.pieceSet,
                    onBoardTheme: (opt) {
                      appHaptic(ref);
                      ctrl.setBoardTheme(opt);
                    },
                    onPieceSet: (opt) {
                      appHaptic(ref);
                      ChessBoardWrapper.preloadPieceSet(
                        opt,
                        MediaQuery.maybeDevicePixelRatioOf(ctx),
                      );
                      ctrl.setPieceSet(opt);
                    },
                  ),
                  const SizedBox(height: 22),
                  LotusSectionHeader(
                    title: isAr ? 'لون التطبيق' : 'App color',
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ...AppAccentTheme.curated,
                      if (!AppAccentTheme.curated.contains(settings.accentTheme))
                        settings.accentTheme,
                    ].map((accent) {
                      return ChoiceChip(
                        avatar: CircleAvatar(
                          radius: 7,
                          backgroundColor: accent.primary,
                        ),
                        label: Text(accent.label(isAr)),
                        selected: settings.accentTheme == accent,
                        onSelected: (_) {
                          appHaptic(ref);
                          ctrl.setAccentTheme(accent);
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),
                  LotusSectionHeader(
                    title: isAr ? 'أيقونة التطبيق (7 ألوان)' : 'App icon (7 colors)',
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AppIconOption.values.map((iconOpt) {
                      final selected = settings.appIcon == iconOpt;
                      return ChoiceChip(
                        avatar: ChessMindBrandLogo(
                          size: 22,
                          iconOption: iconOpt,
                        ),
                        label: Text(iconOpt.label(isAr)),
                        selected: selected,
                        onSelected: (_) async {
                          appHaptic(ref);
                          final applied = await ctrl.setAppIcon(iconOpt);
                          if (!ctx.mounted) return;
                          Navigator.of(ctx).pop();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                applied
                                    ? (isAr
                                        ? 'تم تغيير أيقونة التطبيق إلى «${iconOpt.label(true)}» — ستتحدث على الشاشة الرئيسية خلال ثوانٍ بعد الخروج.'
                                        : 'App icon switched to "${iconOpt.label(false)}" — your home screen refreshes shortly after leaving the app.')
                                    : (isAr
                                        ? 'تم حفظ اختيار الأيقونة «${iconOpt.label(true)}» داخل التطبيق.'
                                        : 'Saved in-app icon "${iconOpt.label(false)}".'),
                              ),
                              behavior: SnackBarBehavior.floating,
                              duration: const Duration(seconds: 3),
                            ),
                          );
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final ctrl = ref.read(settingsProvider.notifier);
    final engine = ref.watch(chessEngineProvider);
    final s = AppStrings.of(settings.isArabic);
    final isAr = settings.isArabic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    // Local notifications are only wired natively on Android / iOS; on web and
    // desktop the switch would silently do nothing.
    final remindersSupported = isAndroidPlatform || isIosPlatform;

    final themeIndex = switch (settings.themeMode) {
      ThemeMode.system => 0,
      ThemeMode.light => 1,
      ThemeMode.dark => 2,
    };

    final engineBadge = engine is StockfishEngineService
        ? (engine.isNativeStockfish
            ? engine.engineDisplayName
            : 'Stockfish')
        : engine.engineDisplayName;
    final syncState = ref.watch(accountSyncProvider);

    final body = WideReadingColumn(
      maxWidth: 760,
      horizontalPadding: 20,
      child: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 40),
        children: [
              // 1) Appearance & Language (exact Lotus terminology)
              LotusSectionHeader(
                title: isAr ? 'المظهر' : 'Appearance',
              ),
              LotusSegmentedTabs(
                labels: isAr
                    ? const ['النظام', 'فاتح', 'داكن']
                    : const ['System', 'Light', 'Dark'],
                selectedIndex: themeIndex,
                onChanged: (idx) {
                  ctrl.setThemeMode(switch (idx) {
                    1 => ThemeMode.light,
                    2 => ThemeMode.dark,
                    _ => ThemeMode.system,
                  });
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
                    onTap: ctrl.toggleLocale,
                  ),
                  LotusListRow(
                    icon: Icons.palette_outlined,
                    title: isAr ? 'نمط الرقعة والأيقونة' : 'Board style & App icon',
                    subtitle:
                        '${settings.boardTheme.label(isAr)} • ${settings.pieceSet.label(isAr)} • ${settings.accentTheme.label(isAr)}',
                    onTap: () => _openBoardStyleSheet(context, ref),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              // 2) Audio & Coach (core everyday controls only)
              LotusSectionHeader(
                title: isAr ? 'الصوت والتدريب' : 'Sound & Training',
              ),
              LotusGroupedList(
                children: [
                  LotusListRow(
                    icon: Icons.volume_up_outlined,
                    title: isAr ? 'المؤثرات الصوتية' : 'Sound effects',
                    trailing: Switch.adaptive(
                      value: settings.soundEnabled,
                      onChanged: ctrl.setSoundEnabled,
                    ),
                  ),
                  if (settings.soundEnabled)
                    _AudioVolumeRow(
                      key: const ValueKey('settings-sfx-volume'),
                      icon: Icons.music_note_rounded,
                      label: isAr ? 'مستوى المؤثرات' : 'Effects volume',
                      value: ref.watch(audioMixProvider).sfxVolume,
                      onChanged: ref.read(audioMixProvider.notifier).setSfxVolume,
                      onChangeEnd: (_) => ref.read(soundServiceProvider).play(
                            ChessSoundType.move,
                            soundEnabled: true,
                            hapticsEnabled: false,
                          ),
                    ),
                  LotusListRow(
                    icon: Icons.record_voice_over_outlined,
                    title: isAr ? 'التعليق الصوتي' : 'Voice-over',
                    subtitle: isAr
                        ? 'قراءة شرح النقلات والدروس صوتياً'
                        : 'Read move & lesson explanations aloud',
                    trailing: Switch.adaptive(
                      value: settings.voiceCoachEnabled,
                      onChanged: ctrl.setVoiceCoachEnabled,
                    ),
                  ),
                  if (isAr)
                    LotusListRow(
                      key: const ValueKey('settings-coach-dialect'),
                      icon: Icons.forum_rounded,
                      title: 'لهجة المدرب',
                      mergeSemantics: false,
                      subtitle: settings.coachEgyptian
                          ? 'عامية مصرية (نص وصوت باللهجة المصرية)'
                          : 'فصحى مبسّطة',
                      trailing: SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: false, label: Text('فصحى')),
                          ButtonSegment(value: true, label: Text('عامية')),
                        ],
                        selected: {settings.coachEgyptian},
                        onSelectionChanged: (v) => ctrl.setCoachEgyptian(v.first),
                      ),
                    ),
                  if (settings.voiceCoachEnabled) ...[
                    LotusListRow(
                      icon: Icons.play_circle_outline_rounded,
                      title: isAr ? 'تشغيل تلقائي للشرح' : 'Auto-play voice-over',
                      trailing: Switch.adaptive(
                        value: settings.voiceAutoRead,
                        onChanged: ctrl.setVoiceAutoRead,
                      ),
                    ),
                    _AudioVolumeRow(
                      key: const ValueKey('settings-voice-volume'),
                      icon: Icons.record_voice_over_rounded,
                      label: isAr ? 'مستوى صوت المدرب' : 'Voice volume',
                      value: ref.watch(audioMixProvider).voiceVolume,
                      onChanged: ref.read(audioMixProvider.notifier).setVoiceVolume,
                    ),
                  ],
                  LotusListRow(
                    icon: Icons.vibration_rounded,
                    title: isAr ? 'الاهتزازات' : 'Vibrations',
                    trailing: Switch.adaptive(
                      value: settings.hapticsEnabled,
                      onChanged: ctrl.setHapticsEnabled,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              // 3) Board & Play Preferences (clean everyday subset)
              LotusSectionHeader(
                title: isAr ? 'الرقعة واللعب' : 'Board & Play',
              ),
              LotusGroupedList(
                children: [
                  LotusListRow(
                    icon: Icons.grid_3x3_rounded,
                    title: isAr ? 'الإحداثيات' : 'Coordinates',
                    subtitle: isAr
                        ? 'عرض الحروف والأرقام (a-h / 1-8) على حواف الرقعة'
                        : 'Show file letters and rank numbers on board edges',
                    trailing: Switch.adaptive(
                      value: settings.showCoordinates,
                      onChanged: ctrl.setShowCoordinates,
                    ),
                  ),
                  LotusListRow(
                    icon: Icons.adjust_rounded,
                    title: isAr ? 'إظهار النقلات الممكنة' : 'Show possible moves',
                    subtitle: isAr
                        ? 'يعرض نقاطاً على المربعات القانونية عند لمس أي قطعة'
                        : 'Highlight legal destination squares when tapping a piece',
                    trailing: Switch.adaptive(
                      value: settings.showPossibleMoves,
                      onChanged: ctrl.setShowPossibleMoves,
                    ),
                  ),
                  LotusListRow(
                    icon: Icons.bar_chart_rounded,
                    title: isAr ? 'شريط التقييم' : 'Evaluation bar',
                    trailing: Switch.adaptive(
                      value: settings.showEvalBarInPlay,
                      onChanged: ctrl.setShowEvalBarInPlay,
                    ),
                  ),
                  LotusListRow(
                    icon: Icons.self_improvement_rounded,
                    title: isAr ? 'وضع زن' : 'Zen mode',
                    subtitle: isAr
                        ? 'إخفاء شريط التقييم والتقييمات أثناء اللعب للتركيز الكامل'
                        : 'Hide eval bar & ratings during play for full focus',
                    trailing: Switch.adaptive(
                      value: settings.zenMode,
                      onChanged: ctrl.setZenMode,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              // 4) Online Accounts, Cloud & Notifications
              LotusSectionHeader(
                title: isAr ? 'الحسابات والسحابة والتنبيهات' : 'Accounts, Cloud & Reminders',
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
                  LotusListRow(
                    icon: Icons.bolt_rounded,
                    title: isAr ? 'تسريع السيرفر السحابي' : 'Cloud Turbo Boost',
                    subtitle: isAr
                        ? 'تحليل أعمق ومزامنة تلقائية عند الاتصال'
                        : 'Deeper analysis & automatic sync when online',
                    trailing: Switch.adaptive(
                      value: settings.useCloudServer,
                      onChanged: ctrl.setUseCloudServer,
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
                            ? 'احفظ تقدمك وافتتاحياتك بين أجهزتك'
                            : 'Sync your progress & openings across devices'),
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
                      onTap: () => openChangePasswordDialog(context, ref, isAr),
                    ),
                  LotusListRow(
                    icon: Icons.notifications_outlined,
                    title: isAr ? 'الإشعارات' : 'Notifications',
                    subtitle: !remindersSupported
                        ? (isAr
                            ? 'التذكير اليومي متاح في تطبيق أندرويد وiOS'
                            : 'Daily reminders are available in the Android & iOS apps')
                        : settings.dailyReminderEnabled
                        ? '${settings.dailyReminderHour.toString().padLeft(2, '0')}:${settings.dailyReminderMinute.toString().padLeft(2, '0')}'
                        : (isAr ? 'تذكير يومي وتنبيهات تحليل المباريات' : 'Daily reminders & game analysis alerts'),
                    trailing: Switch.adaptive(
                      value: remindersSupported && settings.dailyReminderEnabled,
                      onChanged: !remindersSupported ? null : (enabled) async {
                        final svc = ref.read(dailyReminderServiceProvider);
                        if (enabled) {
                          ctrl.setDailyReminder(enabled: true);
                          final ok = await svc.scheduleDaily(
                            hour: settings.dailyReminderHour,
                            minute: settings.dailyReminderMinute,
                            isArabic: isAr,
                          );
                          if (!ok) {
                            ctrl.setDailyReminder(enabled: false);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    isAr
                                        ? 'يرجى تفعيل الإشعارات من إعدادات الجهاز.'
                                        : 'Enable notifications from your device settings.',
                                  ),
                                ),
                              );
                            }
                          }
                        } else {
                          ctrl.setDailyReminder(enabled: false);
                          await svc.cancelDaily();
                        }
                      },
                    ),
                  ),
                  if (remindersSupported && settings.dailyReminderEnabled)
                    LotusListRow(
                      icon: Icons.schedule_rounded,
                      title: isAr ? 'وقت التذكير اليومي' : 'Daily reminder time',
                      mergeSemantics: false,
                      trailing: DropdownButton<int>(
                        value: settings.dailyReminderHour,
                        underline: const SizedBox.shrink(),
                        items: List.generate(
                          24,
                          (h) => DropdownMenuItem(
                            value: h,
                            child: Text('${h.toString().padLeft(2, '0')}:00'),
                          ),
                        ),
                        onChanged: (h) async {
                          if (h == null) return;
                          ctrl.setDailyReminder(
                            enabled: settings.dailyReminderEnabled,
                            hour: h,
                          );
                          await ref
                              .read(dailyReminderServiceProvider)
                              .scheduleDaily(hour: h, isArabic: isAr);
                        },
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 18),

              // 5) Quietly tucked Optional / Advanced Settings (zero clutter on main screen)
              LotusElevatedCard(
                padding: EdgeInsets.zero,
                child: Material(
                  type: MaterialType.transparency,
                  child: Theme(
                  data: theme.copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    key: const ValueKey('settings_advanced_tile'),
                    leading: Icon(Icons.tune_rounded, color: muted, size: 20),
                    title: Text(
                      isAr ? 'خيارات متقدمة (اختيارية)' : 'Advanced options (Optional)',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      isAr
                          ? 'خيارات إضافية والنسخ الاحتياطي'
                          : 'Extra options & backup',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        fontSize: 12,
                      ),
                    ),
                    children: [
                      if (kDebugMode)
                        ListTile(
                          leading: const Icon(Icons.memory_rounded, size: 20),
                          title: Text(engineBadge),
                          subtitle: Text(
                            isAr
                                ? 'الافتتاحيات والألغاز والدروس تعمل دون إنترنت'
                                : 'Openings, puzzles and lessons work offline',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      SwitchListTile.adaptive(
                        title: Text(
                          isAr
                              ? 'التدريب التلقائي الموجّه'
                              : 'Auto-Pilot Guided Coach',
                        ),
                        value: settings.autoCoachEnabled,
                        onChanged: ctrl.setAutoCoachEnabled,
                      ),
                      SwitchListTile.adaptive(
                        title: Text(
                          isAr
                              ? 'الألغاز: حاول مجددًا بعد الخطأ'
                              : 'Puzzles: try again after a mistake',
                        ),
                        value: settings.puzzleRetryAfterMistake,
                        onChanged: ctrl.setPuzzleRetryAfterMistake,
                      ),
                      SwitchListTile.adaptive(
                        key: const ValueKey('settings_smart_brake_switch'),
                        title: Text(
                          isAr
                              ? 'فرملة الـ 3 ثوانٍ الذكية'
                              : 'Smart 3-Second Brake',
                        ),
                        subtitle: Text(
                          isAr
                              ? 'تذكير لطيف بالتأني بعد خطأين متتاليين بسرعة'
                              : 'Gentle pause cue after 2 rapid mistakes in a row',
                        ),
                        value: settings.smartBrakeEnabled,
                        onChanged: ctrl.setSmartBrakeEnabled,
                      ),
                      SwitchListTile.adaptive(
                        title: Text(isAr ? 'نقلات سريعة' : 'Fast moves'),
                        value: settings.fastMoves,
                        onChanged: ctrl.setFastMoves,
                      ),
                      SwitchListTile.adaptive(
                        title: Text(isAr ? 'وضع عمى الألوان' : 'Color blind mode'),
                        value: settings.colorBlindMode,
                        onChanged: ctrl.setColorBlindMode,
                      ),
                      SwitchListTile.adaptive(
                        title: Text(isAr ? 'التدريب الأعمى' : 'Blindfold training'),
                        value: settings.blindfoldTrainingEnabled,
                        onChanged: ctrl.setBlindfoldTrainingEnabled,
                      ),
                      SwitchListTile.adaptive(
                        title: Text(
                          isAr ? 'تقليل المؤثرات البصرية' : 'Reduce visual effects',
                        ),
                        value: settings.reduceVisualEffects,
                        onChanged: ctrl.setReduceVisualEffects,
                      ),
                      if (settings.voiceCoachEnabled)
                        ListTile(
                          leading: const Icon(Icons.reviews_outlined, size: 20),
                          title: Text(
                            isAr ? 'تجربة مراجعة المباراة الصوتية' : 'Preview voiced game review',
                          ),
                          onTap: () async {
                            appHaptic(ref);
                            final egyptian = isAr && settings.coachEgyptian;
                            final pack = isAr
                                ? (egyptian
                                    ? (await ReviewVoicePack.load('ar_eg') ??
                                        await ReviewVoicePack.load('ar'))
                                    : await ReviewVoicePack.load('ar'))
                                : null;
                            final script = ReviewVoiceSamples.sample(
                              isArabic: isAr,
                              coachEgyptian: egyptian,
                              has: pack?.has ?? (_) => false,
                            );
                            await ref.read(voiceCoachProvider).speakNarration(script);
                          },
                        ),
                      ListTile(
                        leading: const Icon(Icons.graphic_eq_rounded, size: 20),
                        title: Text(
                          isAr ? 'تجربة صوت المدرب' : 'Preview Voice Coach',
                        ),
                        onTap: () {
                          appHaptic(ref);
                          ref.read(soundServiceProvider).playVoiceClip(
                                'welcome_coach',
                                isArabic: isAr,
                                voiceEnabled: true,
                              );
                        },
                      ),
                      if (remindersSupported && settings.dailyReminderEnabled)
                        ListTile(
                          leading: const Icon(Icons.notifications_active_outlined, size: 20),
                          title: Text(
                            isAr ? 'تجربة الإشعار الآن' : 'Send Test Notification',
                          ),
                          onTap: () async {
                            final ok = await ref
                                .read(dailyReminderServiceProvider)
                                .sendTest(isArabic: isAr);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  ok
                                      ? (isAr
                                          ? 'تم إرسال الإشعار التجريبي بنجاح ✓'
                                          : 'Test notification sent ✓')
                                      : (isAr
                                          ? 'الإشعارات الأصلية تعمل على Android وiOS.'
                                          : 'Native notifications run on Android & iOS.'),
                                ),
                              ),
                            );
                          },
                        ),
                      ListTile(
                        leading: const Icon(Icons.upload_outlined, size: 20),
                        title: Text(isAr ? 'تصدير بياناتي' : 'Export my data'),
                        onTap: () => _exportBackup(context, ref, s),
                      ),
                      ListTile(
                        leading: const Icon(Icons.download_outlined, size: 20),
                        title: Text(isAr ? 'استيراد بياناتي' : 'Import my data'),
                        onTap: () => _importBackup(context, ref, s),
                      ),
                      if (kDebugMode)
                        ListTile(
                          leading: const Icon(Icons.health_and_safety_outlined, size: 20),
                          title: Text(
                            isAr ? 'صحة التطبيق والتحديثات' : 'App Health & Updates',
                          ),
                          subtitle: Text(
                            '${AppEditionConfig.label(isAr)} • v${AppEditionConfig.appVersionName}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: const LotusChevron(size: 18),
                          onTap: () => context.push('/diagnostics'),
                        ),
                      SwitchListTile.adaptive(
                        title: Text(
                          isAr
                              ? 'تفعيل سيرفر المزامنة الاختياري'
                              : 'Enable Optional Cloud Server',
                        ),
                        subtitle: Text(
                          isAr
                              ? 'مغلق افتراضياً — التطبيق يعمل بالكامل أوفلاين بدونه'
                              : 'Off by default — runs 100% offline without it',
                          style: const TextStyle(fontSize: 12),
                        ),
                        value: settings.useCloudServer,
                        onChanged: ctrl.setUseCloudServer,
                      ),
                      SwitchListTile.adaptive(
                        title: Text(
                          isAr
                              ? 'المدرب الذكي السحابي'
                              : 'Cloud AI Coach',
                        ),
                        subtitle: Text(
                          isAr
                              ? 'تفسير متقدّم للمواقف عند سؤال المدرب عبر الإنترنت'
                              : 'Enhanced cloud move explanations when asking the coach online',
                          style: const TextStyle(fontSize: 12),
                        ),
                        value: settings.cloudAiCoachEnabled,
                        onChanged: ctrl.setCloudAiCoachEnabled,
                      ),
                      if (kDebugMode) ...[
                        if (settings.useCloudServer) ...[
                          ListTile(
                            leading: const Icon(Icons.health_and_safety_outlined, size: 20),
                            title: Text(isAr ? 'فحص اتصال السيرفر' : 'Check Server Health'),
                            trailing: const LotusChevron(size: 18),
                            onTap: () async {
                              final res = await ref
                                  .read(chessMindApiClientProvider)
                                  .getHealth();
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    res.success
                                        ? (isAr
                                            ? 'متصل بالسيرفر ✓ — ${res.data!.stockfishVersion}'
                                            : 'Server connected ✓ — ${res.data!.stockfishVersion}')
                                        : (isAr
                                            ? 'تعذّر الوصول إلى السيرفر. تحقّق من الرابط والاتصال.'
                                            : 'Can’t reach the server. Check the URL and your connection.'),
                                  ),
                                ),
                              );
                            },
                          ),
                          ListTile(
                            leading: const Icon(Icons.dns_outlined, size: 20),
                            title: Text(isAr ? 'رابط السيرفر' : 'Server URL'),
                            subtitle: Text(settings.serverBaseUrl),
                            trailing: const Icon(Icons.edit_outlined, size: 18),
                            onTap: () => _editTextValue(
                              context,
                              title: isAr ? 'رابط السيرفر' : 'Server URL',
                              current: settings.serverBaseUrl,
                              hintText: ChessMindApiClient.defaultBaseUrl,
                              s: s,
                              onSave: (v) => ctrl.setServerConfig(
                                baseUrl: v,
                                apiKey: settings.serverApiKey,
                              ),
                            ),
                          ),
                        ],
                      ],
                      ListTile(
                          leading: const Icon(Icons.key_rounded, size: 20),
                          title: Text(s.lichessTokenLabel),
                          subtitle: Text(_maskToken(settings.lichessApiToken)),
                          trailing: const Icon(Icons.edit_outlined, size: 18),
                          onTap: () => _editTextValue(
                            context,
                            title: s.lichessTokenLabel,
                            current: settings.lichessApiToken,
                            hintText: s.lichessTokenHint,
                            s: s,
                            obscureText: true,
                            onSave: ctrl.setLichessApiToken,
                          ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.key_outlined, size: 20),
                          title: Text(
                            isAr ? 'مفتاح ذكاء اصطناعي خارجي (اختياري)' : 'External AI Coach Key (Optional)',
                          ),
                          subtitle: Text(
                            '${settings.aiProvider.label(isAr)} • ${_maskToken(settings.aiApiKey)}',
                          ),
                          trailing: const Icon(Icons.edit_outlined, size: 18),
                          onTap: () => _editTextValue(
                            context,
                            title: isAr
                                ? 'مفتاح Gemini / OpenAI / Claude'
                                : 'Gemini / OpenAI / Claude Key',
                            current: settings.aiApiKey,
                            hintText: 'AIza... / sk-...',
                            s: s,
                            obscureText: true,
                            onSave: (key) => ctrl.setExternalAiConfig(
                              provider: settings.aiProvider == ExternalAiProvider.none
                                  ? ExternalAiProvider.gemini
                                  : settings.aiProvider,
                              apiKey: key,
                              model: settings.aiModel,
                              customEndpoint: settings.aiCustomEndpoint,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                          child: DropdownButtonFormField<ExternalAiProvider>(
                            initialValue: settings.aiProvider,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: isAr ? 'مزود الذكاء الاصطناعي' : 'AI Provider',
                              isDense: true,
                            ),
                            items: [
                              for (final p in ExternalAiProvider.values)
                                DropdownMenuItem(
                                  value: p,
                                  child: Text(
                                    p.label(isAr),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (p) {
                              if (p == null) return;
                              ctrl.setExternalAiConfig(
                                provider: p,
                                apiKey: settings.aiApiKey,
                                model: p == settings.aiProvider ? settings.aiModel : '',
                                customEndpoint: settings.aiCustomEndpoint,
                              );
                            },
                          ),
                        ),
                        if (settings.aiProvider != ExternalAiProvider.none)
                          ListTile(
                            leading: const Icon(Icons.memory_rounded, size: 20),
                            title: Text(isAr ? 'اسم الموديل' : 'Model Name'),
                            subtitle: Text(
                              settings.aiModel.isEmpty
                                  ? settings.aiProvider.defaultModel
                                  : settings.aiModel,
                            ),
                            trailing: const Icon(Icons.edit_outlined, size: 18),
                            onTap: () => _editTextValue(
                              context,
                              title: isAr ? 'اسم الموديل' : 'Model Name',
                              current: settings.aiModel,
                              hintText: settings.aiProvider.defaultModel,
                              s: s,
                              onSave: (m) => ctrl.setExternalAiConfig(
                                provider: settings.aiProvider,
                                apiKey: settings.aiApiKey,
                                model: m,
                                customEndpoint: settings.aiCustomEndpoint,
                              ),
                            ),
                          ),
                        if (settings.aiProvider == ExternalAiProvider.customOpenAiCompatible)
                          ListTile(
                            leading: const Icon(Icons.link_rounded, size: 20),
                            title: Text(isAr ? 'رابط المزود المخصّص' : 'Custom OpenAI Endpoint'),
                            subtitle: Text(
                              settings.aiCustomEndpoint.isEmpty
                                  ? 'https://api.example.com/v1/chat/completions'
                                  : settings.aiCustomEndpoint,
                            ),
                            trailing: const Icon(Icons.edit_outlined, size: 18),
                            onTap: () => _editTextValue(
                              context,
                              title: isAr ? 'رابط المزود' : 'Custom Endpoint URL',
                              current: settings.aiCustomEndpoint,
                              hintText: 'https://.../v1/chat/completions',
                              s: s,
                              onSave: (ep) => ctrl.setExternalAiConfig(
                                provider: settings.aiProvider,
                                apiKey: settings.aiApiKey,
                                model: settings.aiModel,
                                customEndpoint: ep,
                              ),
                            ),
                          ),
                      ListTile(
                        leading: const Icon(Icons.privacy_tip_outlined, size: 20),
                        title: Text(
                          isAr
                              ? 'سياسة الخصوصية وحذف البيانات'
                              : 'Privacy Policy & Data Deletion',
                        ),
                        subtitle: const Text(
                          'chess.digitbox.tech/privacy',
                          style: TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                        onTap: () => launchUrl(
                          Uri.parse('https://chess.digitbox.tech/privacy'),
                          mode: LaunchMode.externalApplication,
                        ),
                      ),
                    ],
                  ),
                ),
                ),
              ),

              const SizedBox(height: 18),

              // 7) Reset Progress (exact Lotus label)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.coral,
                  side: BorderSide(color: AppColors.coral.withValues(alpha: 0.6)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(isAr ? 'إعادة تعيين التقدّم' : 'Reset Progress'),
                      content: Text(s.clearProgressConfirm),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(false),
                          child: Text(isAr ? 'إلغاء' : 'Cancel'),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.coral,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => Navigator.of(ctx).pop(true),
                          child: Text(isAr ? 'مسح التقدّم' : 'Erase progress'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    ref.read(userStatsProvider.notifier).resetAll();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isAr
                              ? 'تم مسح التقدّم على هذا الجهاز.'
                              : 'Progress erased on this device.',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.delete_outline_rounded, size: 19),
                label: Text(isAr ? 'إعادة تعيين التقدّم' : 'Reset Progress'),
              ),
            ],
          ),
        );
    if (embedded) return body;
    return Scaffold(
      appBar: AppBar(
        leading: const LotusBackOrHomeButton(),
        title: Text(
          isAr ? 'الإعدادات' : 'Settings',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 22),
        ),
      ),
      body: SafeArea(child: body),
    );
  }
}

/// Volume slider row of the Sound & Training section.
class _AudioVolumeRow extends StatelessWidget {
  const _AudioVolumeRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
  });

  final IconData icon;
  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: Theme.of(context).colorScheme.onSurface),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${(value * 100).round()}%',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          Slider.adaptive(
            value: value.clamp(0.0, 1.0),
            divisions: 20,
            label: '${(value * 100).round()}%',
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ],
      ),
    );
  }
}
