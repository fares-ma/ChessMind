import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../data/endgames_data.dart';
import 'endgame_mastery.dart';
import 'endgames_screen.dart';

Future<void> showProEndgamePickerSheet(
  BuildContext context, {
  required List<EndgameDrill> allDrills,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => ProEndgamePickerSheet(allDrills: allDrills),
  );
}

enum _EndgamePickerTab { recommended, due, all, mastered }

enum _EndgameStatusFilter { all, fresh, due, mastered }

class ProEndgamePickerSheet extends ConsumerStatefulWidget {
  const ProEndgamePickerSheet({super.key, required this.allDrills});

  final List<EndgameDrill> allDrills;

  @override
  ConsumerState<ProEndgamePickerSheet> createState() =>
      _ProEndgamePickerSheetState();
}

class _ProEndgamePickerSheetState
    extends ConsumerState<ProEndgamePickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  _EndgamePickerTab _tab = _EndgamePickerTab.recommended;
  String? _categoryFilter;
  EndgameGoal? _goalFilter;
  _EndgameStatusFilter _statusFilter = _EndgameStatusFilter.all;
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openSingleDrill(BuildContext context, EndgameDrill drill) {
    Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            EndgamePlayScreen(drill: drill, allDrills: widget.allDrills),
      ),
    );
  }

  void _launchSessionQueue(BuildContext context, List<EndgameDrill> queue) {
    if (queue.isEmpty) return;
    Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EndgamePlayScreen(
          drill: queue.first,
          allDrills: widget.allDrills,
          sessionQueue: queue,
        ),
      ),
    );
  }

  bool _matchesQuery(EndgameDrill d, String qLower) {
    if (qLower.isEmpty) return true;
    return d.titleEn.toLowerCase().contains(qLower) ||
        d.titleAr.toLowerCase().contains(qLower) ||
        d.tipEn.toLowerCase().contains(qLower) ||
        d.tipAr.toLowerCase().contains(qLower) ||
        d.sectionEn.toLowerCase().contains(qLower) ||
        d.sectionAr.toLowerCase().contains(qLower);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(userStatsProvider);
    final isAr = settings.isArabic;
    final s = AppStrings.of(isAr);
    final theme = Theme.of(context);
    final hint = theme.hintColor;
    final now = DateTime.now().toUtc();
    final all = widget.allDrills;
    final qLower = _query.trim().toLowerCase();

    final recs = recommendEndgamesForUser(
      allDrills: all,
      completedIds: stats.completedEndgameIds,
      masteryMap: stats.endgameMastery,
      userElo: stats.puzzleElo,
      now: now,
      limit: 15,
    );
    final filteredRecs = recs
        .where((r) => _matchesQuery(r.drill, qLower))
        .toList(growable: false);

    final dueDrills = all.where((d) {
      final rec = stats.endgameMastery[d.id];
      final isDue = rec != null && (rec.needsRedrill || rec.isDue(now));
      return isDue && _matchesQuery(d, qLower);
    }).toList(growable: false);

    final masteredDrills = all.where((d) {
      final rec = stats.endgameMastery[d.id];
      final isDone = stats.completedEndgameIds.contains(d.id) &&
          !(rec?.needsRedrill ?? false);
      return isDone && _matchesQuery(d, qLower);
    }).toList(growable: false);

    final filteredAll = all.where((d) {
      if (_categoryFilter != null && d.category != _categoryFilter) {
        return false;
      }
      if (_goalFilter != null && d.goal != _goalFilter) return false;
      final rec = stats.endgameMastery[d.id];
      final needsRev = rec != null && (rec.needsRedrill || rec.isDue(now));
      final done = stats.completedEndgameIds.contains(d.id) && !needsRev;
      switch (_statusFilter) {
        case _EndgameStatusFilter.all:
          break;
        case _EndgameStatusFilter.fresh:
          if (done || needsRev) return false;
        case _EndgameStatusFilter.due:
          if (!needsRev) return false;
        case _EndgameStatusFilter.mastered:
          if (!done) return false;
      }
      return _matchesQuery(d, qLower);
    }).toList(growable: false);

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.88,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Row(
              children: [
                const Icon(
                  Icons.flag_rounded,
                  color: AppColors.emerald,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isAr ? 'اختر النهاية' : 'Choose Endgame',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.emerald.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    isAr ? '${all.length} نهاية' : '${all.length} drills',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.emerald,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              key: const ValueKey('pro_endgame_search'),
              controller: _searchCtrl,
              onChanged: (v) {
                setState(() {
                  _query = v;
                  if (v.trim().isNotEmpty &&
                      _tab == _EndgamePickerTab.recommended) {
                    _tab = _EndgamePickerTab.all;
                  }
                });
              },
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      )
                    : null,
                hintText: isAr
                    ? 'ابحث عن نهاية (لوتشينا، المقابلة، بيدق، رخ)...'
                    : 'Search endgames (Lucena, opposition, rook, pawn)...',
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final pair in [
                  (
                    _EndgamePickerTab.recommended,
                    isAr ? 'مقترحة لك' : 'Recommended',
                  ),
                  (
                    _EndgamePickerTab.due,
                    isAr
                        ? 'مراجعة (${dueDrills.length})'
                        : 'Review (${dueDrills.length})',
                  ),
                  (
                    _EndgamePickerTab.all,
                    isAr ? 'الكل (${all.length})' : 'All (${all.length})',
                  ),
                  (
                    _EndgamePickerTab.mastered,
                    isAr
                        ? 'متقنة (${masteredDrills.length})'
                        : 'Mastered (${masteredDrills.length})',
                  ),
                ])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      key: ValueKey('pro_endgame_tab_${pair.$1.name}'),
                      label: Text(pair.$2),
                      selected: _tab == pair.$1,
                      onSelected: (_) => setState(() => _tab = pair.$1),
                    ),
                  ),
              ],
            ),
          ),
          if (_tab == _EndgamePickerTab.all) ...[
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text(isAr ? 'كل الأقسام' : 'All Sections'),
                    selected: _categoryFilter == null,
                    onSelected: (_) => setState(() => _categoryFilter = null),
                  ),
                  for (final cat in kEndgameCategories) ...[
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text(s.endgameCategoryLabel(cat)),
                      selected: _categoryFilter == cat,
                      onSelected: (_) =>
                          setState(() => _categoryFilter = cat),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text(isAr ? 'كل الأهداف' : 'Any Goal'),
                    selected: _goalFilter == null,
                    onSelected: (_) => setState(() => _goalFilter = null),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text(isAr ? 'فوز' : 'Win'),
                    selected: _goalFilter == EndgameGoal.win,
                    onSelected: (_) =>
                        setState(() => _goalFilter = EndgameGoal.win),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text(isAr ? 'تعادل' : 'Draw'),
                    selected: _goalFilter == EndgameGoal.draw,
                    onSelected: (_) =>
                        setState(() => _goalFilter = EndgameGoal.draw),
                  ),
                  const SizedBox(width: 10),
                  ChoiceChip(
                    label: Text(isAr ? 'الكل' : 'All'),
                    selected: _statusFilter == _EndgameStatusFilter.all,
                    onSelected: (_) =>
                        setState(() => _statusFilter = _EndgameStatusFilter.all),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text(isAr ? 'جديد' : 'New'),
                    selected: _statusFilter == _EndgameStatusFilter.fresh,
                    onSelected: (_) => setState(
                      () => _statusFilter = _EndgameStatusFilter.fresh,
                    ),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text(isAr ? 'مراجعة' : 'Review'),
                    selected: _statusFilter == _EndgameStatusFilter.due,
                    onSelected: (_) =>
                        setState(() => _statusFilter = _EndgameStatusFilter.due),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text(isAr ? 'متقن' : 'Mastered'),
                    selected: _statusFilter == _EndgameStatusFilter.mastered,
                    onSelected: (_) => setState(
                      () => _statusFilter = _EndgameStatusFilter.mastered,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const Divider(height: 14),
          Expanded(
            child: switch (_tab) {
              _EndgamePickerTab.recommended => Column(
                  children: [
                    if (filteredRecs.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: FilledButton.icon(
                          key: const ValueKey('pro_endgame_start_session_btn'),
                          onPressed: () => _launchSessionQueue(
                            context,
                            filteredRecs
                                .take(5)
                                .map((r) => r.drill)
                                .toList(growable: false),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: Text(
                            isAr
                                ? 'ابدأ جلسة ${filteredRecs.length >= 5 ? 5 : filteredRecs.length} نهايات'
                                : 'Start ${filteredRecs.length >= 5 ? 5 : filteredRecs.length}-Endgame Session',
                          ),
                        ),
                      ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                        itemCount: filteredRecs.length,
                        itemBuilder: (ctx, i) {
                          final rec = filteredRecs[i];
                          return _EndgamePickerTile(
                            drill: rec.drill,
                            subtitle: rec.reason(isAr),
                            mastery: stats.endgameMastery[rec.drill.id],
                            completed: stats.completedEndgameIds
                                .contains(rec.drill.id),
                            isAr: isAr,
                            s: s,
                            onTap: () => _openSingleDrill(context, rec.drill),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              _EndgamePickerTab.due => dueDrills.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          isAr
                              ? 'لا توجد نهايات مستحقة للمراجعة الآن.'
                              : 'No endgames due for review right now.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: hint),
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: FilledButton.icon(
                            onPressed: () => _launchSessionQueue(
                              context,
                              dueDrills.take(8).toList(growable: false),
                            ),
                            icon: const Icon(Icons.replay_rounded, size: 18),
                            label: Text(
                              isAr
                                  ? 'ابدأ جلسة المراجعة (${dueDrills.length})'
                                  : 'Start Review Session (${dueDrills.length})',
                            ),
                          ),
                        ),
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                            itemCount: dueDrills.length,
                            itemBuilder: (ctx, i) => _EndgamePickerTile(
                              drill: dueDrills[i],
                              subtitle: dueDrills[i].tipText(isAr),
                              mastery: stats.endgameMastery[dueDrills[i].id],
                              completed: stats.completedEndgameIds
                                  .contains(dueDrills[i].id),
                              isAr: isAr,
                              s: s,
                              onTap: () =>
                                  _openSingleDrill(context, dueDrills[i]),
                            ),
                          ),
                        ),
                      ],
                    ),
              _EndgamePickerTab.all => filteredAll.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          isAr
                              ? 'لا توجد نهايات مطابقة لهذا الفلتر.'
                              : 'No matching endgames for this filter.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: hint),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                      itemCount: filteredAll.length,
                      itemBuilder: (ctx, i) => _EndgamePickerTile(
                        drill: filteredAll[i],
                        subtitle: filteredAll[i].tipText(isAr),
                        mastery: stats.endgameMastery[filteredAll[i].id],
                        completed: stats.completedEndgameIds
                            .contains(filteredAll[i].id),
                        isAr: isAr,
                        s: s,
                        onTap: () => _openSingleDrill(context, filteredAll[i]),
                      ),
                    ),
              _EndgamePickerTab.mastered => masteredDrills.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          isAr
                              ? 'أنهِ أي نهاية بدون أخطاء لتُحفظ هنا.'
                              : 'Solve any endgame cleanly to lock it in here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: hint),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                      itemCount: masteredDrills.length,
                      itemBuilder: (ctx, i) => _EndgamePickerTile(
                        drill: masteredDrills[i],
                        subtitle: masteredDrills[i].tipText(isAr),
                        mastery: stats.endgameMastery[masteredDrills[i].id],
                        completed: true,
                        isAr: isAr,
                        s: s,
                        onTap: () =>
                            _openSingleDrill(context, masteredDrills[i]),
                      ),
                    ),
            },
          ),
        ],
      ),
    );
  }
}

class _EndgamePickerTile extends StatelessWidget {
  const _EndgamePickerTile({
    required this.drill,
    required this.subtitle,
    required this.mastery,
    required this.completed,
    required this.isAr,
    required this.s,
    required this.onTap,
  });

  final EndgameDrill drill;
  final String subtitle;
  final EndgameMasteryRecord? mastery;
  final bool completed;
  final bool isAr;
  final AppStrings s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final needsRedrill = mastery?.needsRedrill ?? false;
    final statusColor = needsRedrill
        ? AppColors.amber
        : (completed ? AppColors.emerald : AppColors.sky);
    final statusLabel = needsRedrill
        ? (isAr ? 'مراجعة' : 'Review')
        : (completed
            ? (isAr ? 'متقن' : 'Mastered')
            : (isAr ? 'جديد' : 'New'));

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: statusColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          endgameGoalBadge(drill, isAr, s),
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.hintColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (mastery != null && mastery!.level > 0) ...[
                          const SizedBox(width: 6),
                          Text(
                            '${mastery!.level}/${EndgameMasteryRecord.maxLevel}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.emerald,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      drill.title(isAr),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.hintColor,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.play_circle_filled_rounded,
                color: AppColors.emerald,
                size: 28,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
