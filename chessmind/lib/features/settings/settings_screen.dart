import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/engine/chess_engine_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/services/daily_reminder_service.dart';
import '../../core/services/external_ai_coach_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/responsive_layout.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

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
  }) async {
    final textCtrl = TextEditingController(text: current);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: textCtrl,
          decoration: InputDecoration(
            hintText: hintText,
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
    await Clipboard.setData(ClipboardData(text: json));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(s.backupCopied)),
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final ctrl = ref.read(settingsProvider.notifier);
    final stats = ref.watch(userStatsProvider);
    final engine = ref.watch(chessEngineProvider);
    final s = AppStrings.of(settings.isArabic);
    final isAr = settings.isArabic;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.navSettings,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ResponsiveContentBox(
          maxWidth: 1080,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // ChessMind Account & Automatic Cloud Sync Card (Zero manual API keys!)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const ChessMindBrandLogo(size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              settings.isRegisteredAccount
                                  ? (settings.displayName.isNotEmpty
                                      ? settings.displayName
                                      : settings.accountEmail)
                                  : (isAr
                                      ? 'حساب ضيف متصل تلقائياً'
                                      : 'Auto-Connected Guest Session'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14.5,
                              ),
                            ),
                            Text(
                              settings.isRegisteredAccount
                                  ? settings.accountEmail
                                  : (isAr
                                      ? 'متصل تلقائياً بسيرفر chess.digitbox.tech بلا مفاتيح'
                                      : 'Connected automatically to chess.digitbox.tech'),
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).hintColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (stats.pendingSyncDirty)
                        Chip(
                          label: Text(isAr ? 'معلّق' : 'Pending'),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => context.push('/account'),
                        icon: Icon(
                          settings.isRegisteredAccount
                              ? Icons.manage_accounts_rounded
                              : Icons.login_rounded,
                          size: 18,
                        ),
                        label: Text(
                          settings.isRegisteredAccount
                              ? (isAr ? 'إدارة الحساب' : 'Manage Account')
                              : (isAr ? 'تسجيل الدخول / إنشاء حساب' : 'Sign In / Register'),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final res = await ref
                              .read(userStatsProvider.notifier)
                              .syncNow();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                res.success
                                    ? (isAr
                                        ? 'تمت المزامنة السحابية بنجاح ✓'
                                        : 'Cloud synced cleanly ✓')
                                    : (res.error?.message ?? 'Offline'),
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.sync_rounded, size: 18),
                        label: Text(isAr ? 'مزامنة الآن' : 'Sync Now'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final res = await ref
                              .read(chessMindApiClientProvider)
                              .getHealth();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                res.success
                                    ? '${res.data!.stockfishVersion} • ${res.data!.puzzlesCount} puzzles'
                                    : (res.error?.message ?? 'Offline'),
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.health_and_safety_outlined, size: 18),
                        label: Text(isAr ? 'فحص السيرفر' : 'Server Health'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(s.language, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'ar', label: Text(s.arabic)),
              ButtonSegment(value: 'en', label: Text(s.english)),
            ],
            selected: {settings.locale.languageCode},
            onSelectionChanged: (val) => ctrl.setLocale(Locale(val.first)),
          ),
          const SizedBox(height: 18),
          Text(s.appearance, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          SegmentedButton<ThemeMode>(
            segments: [
              ButtonSegment(
                value: ThemeMode.dark,
                icon: const Icon(Icons.dark_mode_outlined),
                label: Text(s.darkTheme),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                icon: const Icon(Icons.light_mode_outlined),
                label: Text(s.lightTheme),
              ),
              ButtonSegment(
                value: ThemeMode.system,
                icon: const Icon(Icons.brightness_auto_outlined),
                label: Text(s.systemTheme),
              ),
            ],
            selected: {settings.themeMode},
            onSelectionChanged: (val) => ctrl.setThemeMode(val.first),
          ),
          const SizedBox(height: 18),
          Text(
            isAr ? 'لون الهوية البصرية (الثيم)' : 'App Accent Theme',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AppAccentTheme.values.map((accent) {
              return ChoiceChip(
                avatar: CircleAvatar(
                  radius: 8,
                  backgroundColor: accent.primary,
                ),
                label: Text(accent.label(isAr)),
                selected: settings.accentTheme == accent,
                onSelected: (_) => ctrl.setAccentTheme(accent),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          Text(s.boardTheme, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: BoardThemeOption.values.map((opt) {
              final selected = settings.boardTheme == opt;
              return ChoiceChip(
                avatar: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    gradient: LinearGradient(
                      colors: [opt.scheme.lightSquare, opt.scheme.darkSquare],
                    ),
                  ),
                ),
                label: Text(opt.label(isAr)),
                selected: selected,
                onSelected: (_) => ctrl.setBoardTheme(opt),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          Text(s.pieceSet, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: PieceSetOption.values.map((opt) {
              return ChoiceChip(
                label: Text(opt.label(isAr)),
                selected: settings.pieceSet == opt,
                onSelected: (_) => ctrl.setPieceSet(opt),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(s.soundEffects),
                  value: settings.soundEnabled,
                  onChanged: ctrl.setSoundEnabled,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: Text(s.hapticFeedback),
                  value: settings.hapticsEnabled,
                  onChanged: ctrl.setHapticsEnabled,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: Text(s.showCoordinates),
                  value: settings.showCoordinates,
                  onChanged: ctrl.setShowCoordinates,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: Text(s.showEvalBar),
                  value: settings.showEvalBarInPlay,
                  onChanged: ctrl.setShowEvalBarInPlay,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: Text(s.voiceCoach),
                  value: settings.voiceCoachEnabled,
                  onChanged: ctrl.setVoiceCoachEnabled,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: Text(s.voiceAutoRead),
                  value: settings.voiceAutoRead,
                  onChanged: settings.voiceCoachEnabled
                      ? ctrl.setVoiceAutoRead
                      : null,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: Text(
                    isAr
                        ? 'وضع الأداء الفائق (إطفاء ضبابية الزجاج)'
                        : 'Ultra Performance Mode (Disable Glass Blur)',
                  ),
                  subtitle: Text(
                    isAr
                        ? 'موصى به للأجهزة اللوحية ذات الإمكانات الضعيفة لثبات 60fps'
                        : 'Recommended for low-spec tablets for locked 60fps',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  value: settings.reduceVisualEffects,
                  onChanged: ctrl.setReduceVisualEffects,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(
                    Icons.cloud_done_outlined,
                    color: AppColors.emerald,
                  ),
                  title: Text(s.cloudEvalEnabled),
                  value: settings.cloudEvalEnabled,
                  onChanged: ctrl.setCloudEvalEnabled,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.cloud_download_outlined, color: AppColors.sky),
                  title: Text('${s.lichessTab} (${s.usernameHint})'),
                  subtitle: Text(
                    settings.lichessUsername.isEmpty
                        ? '-'
                        : settings.lichessUsername,
                  ),
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: () => _editTextValue(
                    context,
                    title: s.lichessTab,
                    current: settings.lichessUsername,
                    hintText: s.usernameHint,
                    s: s,
                    onSave: ctrl.setLichessUsername,
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.public_rounded, color: AppColors.emerald),
                  title: Text('${s.chessComTab} (${s.usernameHint})'),
                  subtitle: Text(
                    settings.chessComUsername.isEmpty
                        ? '-'
                        : settings.chessComUsername,
                  ),
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: () => _editTextValue(
                    context,
                    title: s.chessComTab,
                    current: settings.chessComUsername,
                    hintText: s.usernameHint,
                    s: s,
                    onSave: ctrl.setChessComUsername,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.visibility_off_outlined),
                  title: Text(
                    isAr
                        ? 'التدريب الأعمى (Blindfold)'
                        : 'Blindfold Training Mode',
                  ),
                  value: settings.blindfoldTrainingEnabled,
                  onChanged: ctrl.setBlindfoldTrainingEnabled,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_active_outlined),
                  title: Text(
                    isAr ? 'تذكير التدريب اليومي' : 'Daily Training Reminder',
                  ),
                  subtitle: Text(
                    '${settings.dailyReminderHour.toString().padLeft(2, '0')}:${settings.dailyReminderMinute.toString().padLeft(2, '0')}',
                  ),
                  value: settings.dailyReminderEnabled,
                  onChanged: (enabled) async {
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
                                    ? 'تعذّر تفعيل التذكير — يرجى منح إذن الإشعارات.'
                                    : 'Could not schedule reminder — please allow notifications.',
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
                ListTile(
                  title: Text(isAr ? 'ساعة التذكير' : 'Reminder Hour'),
                  trailing: DropdownButton<int>(
                    value: settings.dailyReminderHour,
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
                      if (settings.dailyReminderEnabled) {
                        final ok = await ref
                            .read(dailyReminderServiceProvider)
                            .scheduleDaily(
                              hour: h,
                              isArabic: isAr,
                            );
                        if (!ok) {
                          ctrl.setDailyReminder(enabled: false);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isAr
                                      ? 'تعذّر تحديث وقت التذكير — يرجى التحقق من إذن الإشعارات.'
                                      : 'Could not reschedule reminder — check notification permissions.',
                                ),
                              ),
                            );
                          }
                        }
                      }
                    },
                  ),
                ),
                ExpansionTile(
                  leading: const Icon(Icons.tune_rounded),
                  title: Text(
                    isAr
                        ? 'إعدادات متقدمة (اختيارية)'
                        : 'Advanced Settings (Optional)',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    isAr
                        ? 'مفتاح AI شخصي (BYOK) • رمز Lichess • رابط السيرفر'
                        : 'Optional BYOK LLM Key • Lichess Token • Custom Server',
                    style: const TextStyle(fontSize: 12),
                  ),
                  children: [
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
                    ListTile(
                      leading: const Icon(Icons.key_rounded, color: AppColors.amber, size: 20),
                      title: Text(s.lichessTokenLabel),
                      subtitle: Text(_maskToken(settings.lichessApiToken)),
                      trailing: const Icon(Icons.edit_outlined, size: 18),
                      onTap: () => _editTextValue(
                        context,
                        title: s.lichessTokenLabel,
                        current: settings.lichessApiToken,
                        hintText: s.lichessTokenHint,
                        s: s,
                        onSave: ctrl.setLichessApiToken,
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.auto_awesome_outlined, color: AppColors.sky, size: 20),
                      title: Text(
                        isAr ? 'مدرب AI الشخصي (BYOK)' : 'External AI Coach (BYOK)',
                      ),
                      subtitle: Text(
                        '${settings.aiProvider.label(isAr)} • ${_maskToken(settings.aiApiKey)}',
                      ),
                      trailing: const Icon(Icons.edit_outlined, size: 18),
                      onTap: () => _editTextValue(
                        context,
                        title: 'Gemini / OpenAI / Claude Key',
                        current: settings.aiApiKey,
                        hintText: 'AIza... / sk-...',
                        s: s,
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
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: DropdownButtonFormField<ExternalAiProvider>(
                        initialValue: settings.aiProvider,
                        decoration: InputDecoration(
                          labelText: isAr ? 'مزود الذكاء الاصطناعي' : 'AI Provider',
                          isDense: true,
                        ),
                        items: [
                          for (final p in ExternalAiProvider.values)
                            DropdownMenuItem(
                              value: p,
                              child: Text(p.label(isAr)),
                            ),
                        ],
                        onChanged: (p) {
                          if (p == null) return;
                          ctrl.setExternalAiConfig(
                            provider: p,
                            apiKey: settings.aiApiKey,
                            model: settings.aiModel,
                            customEndpoint: settings.aiCustomEndpoint,
                          );
                        },
                      ),
                    ),
                    if (settings.aiProvider != ExternalAiProvider.none) ...[
                      ListTile(
                        leading: const Icon(Icons.memory_rounded, size: 20),
                        title: Text(isAr ? 'اسم الموديل (Model)' : 'AI Model Name'),
                        subtitle: Text(
                          settings.aiModel.isEmpty
                              ? settings.aiProvider.defaultModel
                              : settings.aiModel,
                        ),
                        trailing: const Icon(Icons.edit_outlined, size: 18),
                        onTap: () => _editTextValue(
                          context,
                          title: isAr ? 'اسم الموديل' : 'AI Model Name',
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
                    ],
                    if (settings.aiProvider == ExternalAiProvider.customOpenAiCompatible)
                      ListTile(
                        leading: const Icon(Icons.link_rounded, size: 20),
                        title: Text(isAr ? 'رابط المزود المخصّص (Base URL)' : 'Custom OpenAI Endpoint'),
                        subtitle: Text(
                          settings.aiCustomEndpoint.isEmpty
                              ? 'https://backend.sovereigneg.com/v1/chat/completions'
                              : settings.aiCustomEndpoint,
                        ),
                        trailing: const Icon(Icons.edit_outlined, size: 18),
                        onTap: () => _editTextValue(
                          context,
                          title: isAr ? 'رابط Endpoint' : 'Custom Endpoint URL',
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
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.sync_rounded,
                        color: AppColors.sky,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.syncBackupTitle,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.syncBackupDesc,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Theme.of(context).hintColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => _exportBackup(context, ref, s),
                        icon: const Icon(Icons.copy_all_rounded, size: 18),
                        label: Text(s.exportProgress),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _importBackup(context, ref, s),
                        icon: const Icon(
                          Icons.restore_page_outlined,
                          size: 18,
                        ),
                        label: Text(s.importProgress),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.memory_rounded, color: AppColors.emerald),
              title: Text(s.engineInfo),
              subtitle: Text(
                engine.isNativeStockfish ? s.engineStockfish : s.engineDart,
              ),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.coral,
              side: const BorderSide(color: AppColors.coral),
            ),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(s.clearProgress),
                  content: Text(s.clearProgressConfirm),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: Text(s.cancel),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: Text(s.confirm),
                    ),
                  ],
                ),
              );
              if (ok == true) {
                ref.read(userStatsProvider.notifier).resetAll();
              }
            },
            icon: const Icon(Icons.delete_sweep_outlined),
            label: Text(s.clearProgress),
          ),
        ],
          ),
        ),
      ),
    );
  }
}
