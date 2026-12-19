import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../data/puzzle_theme_catalog.dart';
import '../../data/puzzles_data.dart';
import '../../data/puzzles_database_loader.dart';
import 'puzzle_progress_store.dart';
import 'puzzles_controller.dart';

/// Number of puzzles drawn from each weak theme in one session.
const int kWeaknessPuzzlesPerTheme = 4;

/// Builds a mixed Weakness Radar session: [kWeaknessPuzzlesPerTheme] puzzles
/// near the learner's rating from each of [themes], interleaved.
Future<List<ChessPuzzle>> buildWeaknessSession(
  PuzzlesDatabase db,
  List<String> themes, {
  required int userElo,
  Set<String> excludeIds = const {},
}) async {
  final buckets = <List<ChessPuzzle>>[];
  for (final theme in themes) {
    var list = await db.queryAsync(
      theme: theme,
      minElo: (userElo - 250).clamp(400, 2700),
      maxElo: (userElo + 250).clamp(700, 3000),
      excludeIds: excludeIds,
    );
    if (list.length < kWeaknessPuzzlesPerTheme) {
      list = mergePuzzleLists(
        list,
        await db.queryAsync(theme: theme, excludeIds: excludeIds),
      );
    }
    buckets.add(list);
  }
  return interleaveThemeBuckets(buckets, perTheme: kWeaknessPuzzlesPerTheme);
}

/// "Weakness Radar": per-theme strengths (radar + bars) and a one-tap mixed
/// session built from the three weakest motifs.
class WeaknessRadarScreen extends ConsumerStatefulWidget {
  const WeaknessRadarScreen({super.key});

  @override
  ConsumerState<WeaknessRadarScreen> createState() =>
      _WeaknessRadarScreenState();
}

class _WeaknessRadarScreenState extends ConsumerState<WeaknessRadarScreen> {
  bool _building = false;
  String? _error;

  Future<void> _start(WeaknessPick pick, bool isAr) async {
    if (_building) return;
    setState(() {
      _building = true;
      _error = null;
    });
    try {
      final db = await ref.read(puzzlesDatabaseProvider.future);
      final stats = ref.read(userStatsProvider);
      final session = await buildWeaknessSession(
        db,
        pick.themes,
        userElo: stats.puzzleElo,
        excludeIds: stats.puzzlesSolvedIds,
      );
      if (!mounted) return;
      if (session.isEmpty) {
        setState(() => _error = isAr
            ? 'تعذّر العثور على ألغاز لهذه المواضيع.'
            : 'No puzzles found for these themes.');
        return;
      }
      ref
          .read(puzzlesControllerProvider.notifier)
          .startWeaknessSession(session, pick.themes);
      Navigator.of(context).maybePop();
    } finally {
      if (mounted) setState(() => _building = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(settingsProvider).isArabic;
    final stats = ref.watch(puzzleThemeStatsProvider);
    final pick = pickWeakestThemes(stats);
    final theme = Theme.of(context);

    final practised = stats.entries.where((e) => e.value.attempts > 0).toList()
      ..sort((a, b) => a.value.smoothedRate.compareTo(b.value.smoothedRate));
    final radarThemes = (stats.entries.where((e) => e.value.attempts > 0).toList()
          ..sort((a, b) => b.value.attempts.compareTo(a.value.attempts)))
        .take(8)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'رادار نقاط الضعف' : 'Weakness Radar',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Text(
                isAr
                    ? 'نحلّل نسبة نجاحك في كل موضوع تكتيكي، ونبني لك جلسة مختلطة من أضعف 3 مواضيع.'
                    : 'We track your success rate per tactical theme and build a mixed session from your 3 weakest.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.hintColor,
                ),
              ),
              const SizedBox(height: 14),
              _WeakestCard(
                pick: pick,
                stats: stats,
                isAr: isAr,
                building: _building,
                onStart: () => _start(pick, isAr),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: AppColors.coral,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              if (radarThemes.length >= 3) ...[
                Text(
                  isAr ? 'خريطة القوة' : 'Strength map',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 280,
                  child: _ThemeRadar(entries: radarThemes, isAr: isAr),
                ),
                const SizedBox(height: 18),
              ],
              Text(
                isAr ? 'نسبة النجاح لكل موضوع' : 'Success rate by theme',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              if (practised.isEmpty)
                Text(
                  isAr
                      ? 'لا توجد بيانات بعد — حلّ بعض الألغاز المصنّفة وسيظهر الرادار هنا.'
                      : 'No data yet — solve a few rated puzzles and your radar will appear here.',
                  style: TextStyle(color: theme.hintColor),
                )
              else
                for (final e in practised)
                  _ThemeBar(
                    themeId: e.key,
                    stat: e.value,
                    isAr: isAr,
                    weak: pick.dataDriven && pick.themes.contains(e.key),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeakestCard extends StatelessWidget {
  const _WeakestCard({
    required this.pick,
    required this.stats,
    required this.isAr,
    required this.building,
    required this.onStart,
  });

  final WeaknessPick pick;
  final Map<String, ThemeStat> stats;
  final bool isAr;
  final bool building;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final total = pick.themes.length * kWeaknessPuzzlesPerTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.radar_rounded, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    pick.dataDriven
                        ? (isAr ? 'أضعف 3 مواضيع لديك' : 'Your 3 weakest themes')
                        : (isAr
                            ? 'بيانات قليلة — سنبدأ بمواضيع أساسية'
                            : 'Little data yet — starting with core motifs'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in pick.themes)
                  Chip(
                    avatar: Icon(
                      Icons.trending_down_rounded,
                      size: 16,
                      color: Theme.of(context).hintColor,
                    ),
                    label: Text(
                      stats[t] == null || stats[t]!.attempts == 0
                          ? puzzleThemeTitle(t, isAr)
                          : '${puzzleThemeTitle(t, isAr)} • ${(stats[t]!.rate * 100).round()}%',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: building ? null : onStart,
              icon: building
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.play_arrow_rounded),
              label: Text(
                isAr
                    ? 'ابدأ جلسة مختلطة ($total لغزًا)'
                    : 'Start mixed session ($total puzzles)',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeBar extends StatelessWidget {
  const _ThemeBar({
    required this.themeId,
    required this.stat,
    required this.isAr,
    required this.weak,
  });

  final String themeId;
  final ThemeStat stat;
  final bool isAr;
  final bool weak;

  @override
  Widget build(BuildContext context) {
    final pct = (stat.rate * 100).round();
    // One accent for every bar; weak rows are marked by the label only.
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  puzzleThemeTitle(themeId, isAr),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: weak ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
              if (weak)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: Text(
                    isAr ? 'ضعيف' : 'weak',
                    style: TextStyle(
                      color: Theme.of(context).hintColor,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  '${stat.solved}/${stat.attempts} • $pct%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: stat.rate,
              minHeight: 8,
              color: color,
              backgroundColor: color.withValues(alpha: 0.15),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeRadar extends StatelessWidget {
  const _ThemeRadar({required this.entries, required this.isAr});

  final List<MapEntry<String, ThemeStat>> entries;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grid = theme.dividerColor;
    final n = entries.length;
    // Two invisible sets pin the scale to 0..100 %.
    RadarDataSet scale(double v) => RadarDataSet(
          dataEntries: List.generate(n, (_) => RadarEntry(value: v)),
          fillColor: Colors.transparent,
          borderColor: Colors.transparent,
          borderWidth: 0,
          entryRadius: 0,
        );
    return Semantics(
      label: isAr ? 'رادار نسب النجاح' : 'Success-rate radar',
      child: RepaintBoundary(
        child: RadarChart(
          RadarChartData(
            radarShape: RadarShape.polygon,
            isMinValueAtCenter: true,
            tickCount: 4,
            ticksTextStyle: const TextStyle(color: Colors.transparent, fontSize: 8),
            tickBorderData: BorderSide(color: grid),
            gridBorderData: BorderSide(color: grid),
            radarBorderData: BorderSide(color: grid),
            titlePositionPercentageOffset: 0.12,
            titleTextStyle: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: theme.textTheme.bodyMedium?.color,
            ),
            getTitle: (index, angle) => RadarChartTitle(
              text:
                  '${puzzleThemeTitle(entries[index].key, isAr)}\n${(entries[index].value.rate * 100).round()}%',
            ),
            dataSets: [
              scale(0),
              scale(100),
              RadarDataSet(
                dataEntries: [
                  for (final e in entries) RadarEntry(value: e.value.rate * 100),
                ],
                fillColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.18),
                borderColor: Theme.of(context).colorScheme.primary,
                borderWidth: 2,
                entryRadius: 3,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
