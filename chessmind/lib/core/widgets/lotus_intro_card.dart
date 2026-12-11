import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/app_storage.dart';
import '../theme/app_theme.dart';
import 'lotus_components.dart';

/// SharedPreferences keys of the one-time section intro cards.
abstract final class LotusIntroKeys {
  static const openings = 'intro_seen_openings_v1';
  static const endgames = 'intro_seen_endgames_v1';
  static const play = 'intro_seen_play_v1';
}

/// One benefit line of a [LotusIntroCard].
class LotusIntroPoint {
  const LotusIntroPoint({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;
}

/// Bilingual copy of one intro card.
class LotusIntroCopy {
  const LotusIntroCopy({
    required this.title,
    required this.points,
    required this.cta,
  });

  final String title;
  final List<LotusIntroPoint> points;
  final String cta;
}

/// The three ChessMind intro cards (original copy, Arabic + English).
abstract final class LotusIntroTexts {
  static LotusIntroCopy openings(bool isAr) => LotusIntroCopy(
        title: isAr ? 'افتتاحياتك خطوة بخطوة' : 'Openings, one idea at a time',
        cta: isAr ? 'ابدأ' : 'Start',
        points: [
          LotusIntroPoint(
            icon: Icons.account_tree_outlined,
            title: isAr ? 'فهم قبل الحفظ' : 'Understand, don’t memorise',
            body: isAr
                ? 'تعرف فكرة كل نقلة، فتعرف ماذا تفعل حين يخرج خصمك عن المسار.'
                : 'Learn the idea behind each move, so you know what to do when your opponent leaves the book.',
          ),
          LotusIntroPoint(
            icon: Icons.touch_app_outlined,
            title: isAr ? 'تدريب على الرقعة' : 'Practise on the board',
            body: isAr
                ? 'تلعب النقلات بنفسك ويصحّحك المدرب في الحال.'
                : 'Play the moves yourself and get corrected straight away.',
          ),
          LotusIntroPoint(
            icon: Icons.person_outline_rounded,
            title: isAr ? 'على مقاسك' : 'Made for you',
            body: isAr
                ? 'نقترح افتتاحيات تناسب أسلوبك ومستواك.'
                : 'We suggest openings that suit your style and level.',
          ),
        ],
      );

  static LotusIntroCopy endgames(bool isAr) => LotusIntroCopy(
        title: isAr ? 'أتقِن النهايات' : 'Master the endgame',
        cta: isAr ? 'ابدأ' : 'Start',
        points: [
          LotusIntroPoint(
            icon: Icons.flag_outlined,
            title: isAr ? 'حوّل الأفضلية إلى فوز' : 'Turn an edge into a win',
            body: isAr
                ? 'تعلّم إنهاء المباريات الرابحة دون أن تضيع منك.'
                : 'Learn to finish won games without letting them slip.',
          ),
          LotusIntroPoint(
            icon: Icons.shield_outlined,
            title: isAr ? 'أنقذ المواقف الصعبة' : 'Save difficult positions',
            body: isAr
                ? 'اعرف متى يكون التعادل ممكنًا وكيف تصمد.'
                : 'Know when a draw is possible and how to hold it.',
          ),
          LotusIntroPoint(
            icon: Icons.timer_outlined,
            title: isAr ? 'تمارين قصيرة' : 'Short drills',
            body: isAr
                ? 'كل تمرين دقائق قليلة، مع تلميح عندما تحتاجه.'
                : 'Each drill takes a few minutes, with a hint when you need one.',
          ),
        ],
      );

  static LotusIntroCopy play(bool isAr) => LotusIntroCopy(
        title: isAr ? 'العب مع ChessMind' : 'Play with ChessMind',
        cta: isAr ? 'ابدأ اللعب' : 'Start playing',
        points: [
          LotusIntroPoint(
            icon: Icons.person_outline_rounded,
            title: isAr ? 'خصم على مستواك' : 'An opponent at your level',
            body: isAr
                ? 'اختر قوة الخصم التي تناسبك، من المبتدئ إلى المتقدم.'
                : 'Pick the strength that suits you, from beginner to advanced.',
          ),
          LotusIntroPoint(
            icon: Icons.insights_outlined,
            title: isAr ? 'راجع بعد كل مباراة' : 'Review every game',
            body: isAr
                ? 'اعرف أين أخطأت وما النقلة الأفضل.'
                : 'See where it went wrong and what the better move was.',
          ),
          LotusIntroPoint(
            icon: Icons.all_inclusive_rounded,
            title: isAr ? 'بلا حدود' : 'No limits',
            body: isAr
                ? 'مباريات غير محدودة، بلا إعلانات ولا انتظار.'
                : 'Unlimited games, no ads and no waiting.',
          ),
        ],
      );
}

/// Lotus-style one-time intro: a plain white card with a title, three short
/// benefit lines (one outlined accent icon each) and one primary button.
class LotusIntroCard extends StatelessWidget {
  const LotusIntroCard({super.key, required this.copy, required this.onStart});

  final LotusIntroCopy copy;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = theme.colorScheme.primary;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    return LotusElevatedCard(
      key: const ValueKey('lotus_intro_card'),
      radius: 24,
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            copy.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              fontSize: 22,
            ),
          ),
          const SizedBox(height: 22),
          for (final p in copy.points) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: accent, width: 1.6),
                  ),
                  child: Icon(p.icon, color: accent, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        p.body,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: muted,
                          height: 1.4,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
          ],
          const SizedBox(height: 6),
          LotusPressScale(
            child: FilledButton(
              key: const ValueKey('lotus_intro_start'),
              onPressed: onStart,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                copy.cta,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows [LotusIntroCard] the first time a section opens (flag persisted in
/// SharedPreferences under [prefKey]); afterwards renders [child] directly.
class LotusIntroGate extends ConsumerStatefulWidget {
  const LotusIntroGate({
    super.key,
    required this.prefKey,
    required this.copy,
    required this.child,
  });

  final String prefKey;
  final LotusIntroCopy copy;
  final Widget child;

  /// Whether the intro for [prefKey] was already dismissed.
  static bool isSeen(WidgetRef ref, String prefKey) =>
      ref.read(sharedPreferencesProvider).getBool(prefKey) ?? false;

  static Future<void> markSeen(WidgetRef ref, String prefKey) =>
      ref.read(sharedPreferencesProvider).setBool(prefKey, true);

  @override
  ConsumerState<LotusIntroGate> createState() => _LotusIntroGateState();
}

class _LotusIntroGateState extends ConsumerState<LotusIntroGate> {
  late bool _seen = LotusIntroGate.isSeen(ref, widget.prefKey);

  @override
  Widget build(BuildContext context) {
    if (_seen) return widget.child;
    return LotusIntroView(
      copy: widget.copy,
      onStart: () {
        LotusIntroGate.markSeen(ref, widget.prefKey);
        setState(() => _seen = true);
      },
    );
  }
}

/// Scrollable, centred placement of a [LotusIntroCard] inside a tab body.
class LotusIntroView extends StatelessWidget {
  const LotusIntroView({super.key, required this.copy, required this.onStart});

  final LotusIntroCopy copy;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: c.maxHeight.isFinite ? c.maxHeight - 32 : 0,
          ),
          child: Align(
            alignment: const Alignment(0, -0.35),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: LotusIntroCard(copy: copy, onStart: onStart),
            ),
          ),
        ),
      ),
    );
  }
}
