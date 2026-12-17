import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/voice_coach_service.dart';
import '../../core/coach/coach_orchestrator.dart';
import '../../core/coach/coach_phrases.dart';
import '../../core/services/external_ai_coach_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';

/// Modal bottom sheet for asking the ChessMind coach (BYOK -> Cloud -> Offline)
/// about the active board position.
class AiCoachSheet extends ConsumerStatefulWidget {
  const AiCoachSheet({
    super.key,
    required this.positionContext,
  });

  final AiCoachPositionContext positionContext;

  static Future<void> show(
    BuildContext context, {
    required AiCoachPositionContext positionContext,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AiCoachSheet(positionContext: positionContext),
    );
  }

  @override
  ConsumerState<AiCoachSheet> createState() => _AiCoachSheetState();
}

class _AiCoachSheetState extends ConsumerState<AiCoachSheet> {
  final TextEditingController _questionCtrl = TextEditingController();
  bool _loading = false;
  String? _replyText;
  String? _providerTag;
  String? _errorText;
  bool _serviceUnavailableWarning = false;
  String? _byokWarning;
  bool _isSpeaking = false;
  int _speakToken = 0;
  late final VoiceCoachService _voiceCoach;

  @override
  void initState() {
    super.initState();
    _voiceCoach = ref.read(voiceCoachProvider);
  }

  @override
  void dispose() {
    _voiceCoach.stop();
    _questionCtrl.dispose();
    super.dispose();
  }

  Future<void> _ask(String question) async {
    setState(() {
      _loading = true;
      _errorText = null;
      _serviceUnavailableWarning = false;
      _byokWarning = null;
    });

    try {
      await for (final update in ref.read(chessCoachOrchestratorProvider).ask(
            context: widget.positionContext,
            question: question,
          )) {
        if (!mounted) return;
        setState(() {
          if (update.byokWarning != null) {
            _byokWarning = update.byokWarning;
          }
          if (update.serviceUnavailableWarning) {
            _serviceUnavailableWarning = true;
          }
          if (update.errorText != null) {
            _errorText = update.errorText;
          }
          if (update.answer != null) {
            _replyText = update.answer;
            if (update.isStreaming) {
              _loading = false;
            }
          }
          if (update.providerTag != null) {
            _providerTag = update.providerTag;
          }
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorText = CoachPhrases.aiCoachCannotAnalyze
            .of(ref.read(settingsProvider));
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasPersonalByok = settings.aiProvider != ExternalAiProvider.none &&
        settings.aiApiKey.trim().isNotEmpty;

    final badgeText = _providerTag ??
        (hasPersonalByok
            ? settings.aiProvider.label(isAr)
            : ((settings.useCloudServer || settings.cloudAiCoachEnabled)
                ? (isAr ? 'المدرب الذكي السحابي' : 'Cloud AI Coach')
                : (isAr
                    ? 'مدرب محلي'
                    : 'Local coach')));

    final content = Container(
      decoration: BoxDecoration(
        color: (isDark ? AppColors.darkSurface : AppColors.lightSurface)
            .withValues(alpha: settings.reduceVisualEffects ? 0.98 : 0.88),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(
          top: BorderSide(
            color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.12),
            width: 0.6,
          ),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          18 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).hintColor.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(Icons.chat_bubble_outline_rounded, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isAr ? 'اسأل المدرب' : 'Ask the coach',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  Chip(
                    label: Text(badgeText, style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    label: Text(
                      isAr ? 'ما الخطة الأفضل هنا؟' : 'Best plan here?',
                    ),
                    onPressed: !_loading
                        ? () => _ask(
                              isAr
                                  ? 'ما هي الخطة الاستراتيجية الأفضل في هذا الموقف؟'
                                  : 'What is the best strategic plan in this position?',
                            )
                        : null,
                  ),
                  ActionChip(
                    label: Text(
                      isAr ? 'لماذا هذه النقلة؟' : 'Why this move?',
                    ),
                    onPressed: !_loading
                        ? () => _ask(
                              isAr
                                  ? 'اشرح لي سبب أفضلية نقلة المحرك في هذا الموقف.'
                                  : 'Explain why the engine top move works best here.',
                            )
                        : null,
                  ),
                  ActionChip(
                    label: Text(
                      isAr ? 'ما التهديد القادم؟' : 'Main threat?',
                    ),
                    onPressed: !_loading
                        ? () => _ask(
                              isAr
                                  ? 'ما أخطر تهديد للخصم وكيف أدافع ضده؟'
                                  : 'What is the opponent’s biggest threat and how should I defend?',
                            )
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _questionCtrl,
                      decoration: InputDecoration(
                        hintText: isAr
                            ? 'اسأل المدرب عن هذا الموقف...'
                            : 'Ask the coach about this position...',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: !_loading
                        ? () {
                            final q = _questionCtrl.text.trim();
                            if (q.isNotEmpty) _ask(q);
                          }
                        : null,
                    child: Text(isAr ? 'اسأل' : 'Ask'),
                  ),
                ],
              ),
              if (_loading) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              if (_byokWarning != null && _byokWarning!.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: Theme.of(context).hintColor,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _byokWarning!,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_serviceUnavailableWarning && _errorText != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            color: Theme.of(context).hintColor,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isAr
                                  ? 'المدرب السحابي غير متاح حالياً'
                                  : 'Cloud coach temporarily unavailable',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(_errorText!, style: const TextStyle(fontSize: 12.5)),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          context.push('/settings');
                        },
                        icon: const Icon(Icons.settings_outlined, size: 17),
                        label: Text(
                          isAr
                              ? 'تبديل الموديل أو مفتاح AI من الإعدادات'
                              : 'Switch Model or AI Key in Settings',
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (_errorText != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorText!,
                  style: const TextStyle(color: AppColors.coral),
                ),
              ],
              if (_replyText != null) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text(
                              isAr ? 'شرح المدرب' : 'Coach Explanation',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).hintColor,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: isAr
                                  ? (_isSpeaking ? 'إيقاف الصوت' : 'استماع للشرح')
                                  : (_isSpeaking ? 'Stop audio' : 'Listen'),
                              onPressed: () async {
                                final voice = ref.read(voiceCoachProvider);
                                if (_isSpeaking) {
                                  _speakToken++;
                                  await voice.stop();
                                  if (mounted) setState(() => _isSpeaking = false);
                                  return;
                                }
                                final token = ++_speakToken;
                                setState(() => _isSpeaking = true);
                                final ok = await voice.speak(
                                  _replyText!,
                                  isArabic: isAr,
                                  onFinished: () {
                                    if (mounted && token == _speakToken) {
                                      setState(() => _isSpeaking = false);
                                    }
                                  },
                                );
                                if (!ok && mounted && token == _speakToken) {
                                  setState(() => _isSpeaking = false);
                                }
                              },
                              icon: Icon(
                                _isSpeaking
                                    ? Icons.stop_circle_outlined
                                    : Icons.volume_up_rounded,
                                size: 20,
                                color: _isSpeaking
                                    ? AppColors.coral
                                    : Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _replyText!,
                          style: const TextStyle(height: 1.55, fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(isAr ? 'إغلاق' : 'Close'),
              ),
            ],
          ),
        ),
      ),
    );

    if (settings.reduceVisualEffects) {
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        child: content,
      );
    }
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: content,
      ),
    );
  }
}
