import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/app_storage.dart';
import '../../core/widgets/lotus_components.dart';
import '../../core/widgets/mini_chess_board.dart';
import '../../data/openings_data.dart';
import 'openings_controller.dart';

class OpeningRecommendation {
  const OpeningRecommendation({
    required this.line,
    required this.reasonAr,
    required this.reasonEn,
  });

  final OpeningLine line;
  final String reasonAr;
  final String reasonEn;

  String reason(bool isAr) => isAr ? reasonAr : reasonEn;
}

class _OpeningRecTemplate {
  const _OpeningRecTemplate({
    required this.nameMatch,
    required this.ecoPrefix,
    required this.side,
    required this.reasonAr,
    required this.reasonEn,
  });

  final String nameMatch;
  final String ecoPrefix;
  final Side side;
  final String reasonAr;
  final String reasonEn;
}

const List<_OpeningRecTemplate> _kBeginnerRecs = [
  _OpeningRecTemplate(
    nameMatch: 'italian',
    ecoPrefix: 'C5',
    side: Side.white,
    reasonAr: 'مناسب لتأسيسك بالأبيض: انتشار سريع وسيطرة واضحة على الوسط.',
    reasonEn: 'Ideal starter for White: rapid development and clear center control.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'london',
    ecoPrefix: 'D0',
    side: Side.white,
    reasonAr: 'نظام عملي ومنظم للأبيض بنفس الفكرة أمام أغلب ردود الخصم.',
    reasonEn: 'Reliable system for White keeping the same harmonious setup.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'caro-kann',
    ecoPrefix: 'B1',
    side: Side.black,
    reasonAr: 'رد صلب ومباشر بالأسود ضد 1.e4 بهيكل بيادق متماسك.',
    reasonEn: 'Solid Black defense vs 1.e4 with clean, resilient pawn structure.',
  ),
  _OpeningRecTemplate(
    nameMatch: "queen's gambit declined",
    ecoPrefix: 'D3',
    side: Side.black,
    reasonAr: 'دفاع كلاسيكي هادئ بالأسود ضد 1.d4 يحمي الوسط بثبات.',
    reasonEn: 'Classical defense vs 1.d4 anchoring d5 with steady development.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'scotch',
    ecoPrefix: 'C4',
    side: Side.white,
    reasonAr: 'يفتح اللعب مبكراً ويعطي قطعك مساحة حرة دون تعقيد.',
    reasonEn: 'Opens the center early with active, easy-to-follow piece play.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'scandinavian',
    ecoPrefix: 'B0',
    side: Side.black,
    reasonAr: 'خيار عملي مباشر بالأسود يخرج الخصم من تجهيزاته المعتادة.',
    reasonEn: 'Direct practical reply for Black sidestepping heavy theory.',
  ),
];

const List<_OpeningRecTemplate> _kIntermediateRecs = [
  _OpeningRecTemplate(
    nameMatch: 'ruy lopez',
    ecoPrefix: 'C6',
    side: Side.white,
    reasonAr: 'اختبار استراتيجي متوازن لمستواك الحالي يضغط على وسط الأسود.',
    reasonEn: 'Balanced strategic press for White targeting Black’s e5 center.',
  ),
  _OpeningRecTemplate(
    nameMatch: "queen's gambit",
    ecoPrefix: 'D3',
    side: Side.white,
    reasonAr: 'افتتاح رئيسي بالأبيض لبناء ضغط طويل المدى على عمود c.',
    reasonEn: 'Core White 1.d4 repertoire building lasting pressure on c-file.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'french',
    ecoPrefix: 'C0',
    side: Side.black,
    reasonAr: 'دفاع هجومي مضاد بالأسود يهاجم سلسلة بيادق الأبيض عبر ...c5.',
    reasonEn: 'Counterattacking Black defense striking White’s pawn chain with ...c5.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'sicilian',
    ecoPrefix: 'B2',
    side: Side.black,
    reasonAr: 'يرفع حدة القتال بالأسود ويمنحك فرص فوز ديناميكية.',
    reasonEn: 'Raises tactical stakes as Black for dynamic winning chances.',
  ),
  _OpeningRecTemplate(
    nameMatch: "king's indian defense",
    ecoPrefix: 'E6',
    side: Side.black,
    reasonAr: 'هيكلة مرنة للأسود تفتح باب الهجوم على جناح الملك.',
    reasonEn: 'Flexible Black setup priming a sharp kingside counterattack.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'catalan',
    ecoPrefix: 'E0',
    side: Side.white,
    reasonAr: 'ضغط متواصل على الوتر الطويل يناسب التدرج المتوسط والمتقدم.',
    reasonEn: 'Long-diagonal pressure ideal for disciplined positional growth.',
  ),
];

const List<_OpeningRecTemplate> _kAdvancedRecs = [
  _OpeningRecTemplate(
    nameMatch: 'najdorf',
    ecoPrefix: 'B9',
    side: Side.black,
    reasonAr: 'من أقوى الخطوط الحادة للمستوى المتقدم ضد 1.e4.',
    reasonEn: 'Sharpest master-level Sicilian battleground against 1.e4.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'nimzo-indian',
    ecoPrefix: 'E2',
    side: Side.black,
    reasonAr: 'مخزن أفكار ديناميكي للأسود أمام 1.d4 على مستوى الأساتذة.',
    reasonEn: 'Master-favorite dynamic defense against 1.d4 controlling e4.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'english',
    ecoPrefix: 'A1',
    side: Side.white,
    reasonAr: 'افتتاح جناحي غني بالتنقلات الاستراتيجية وتبديل الترتيب.',
    reasonEn: 'Rich flank system offering deep transpositions and endgame edges.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'grunfeld',
    ecoPrefix: 'D8',
    side: Side.black,
    reasonAr: 'تضحية بالوسط مقابل ضغط قطع ساحق للمستويات المتقدمة.',
    reasonEn: 'Dynamic counter-center play punishing overextended White pawns.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'ruy lopez',
    ecoPrefix: 'C8',
    side: Side.white,
    reasonAr: 'نهايات ومناورات رئيسية تعمّق فهمك الاستراتيجي.',
    reasonEn: 'Classical mainlines sharpening deep positional maneuvering.',
  ),
  _OpeningRecTemplate(
    nameMatch: 'slav',
    ecoPrefix: 'D1',
    side: Side.black,
    reasonAr: 'دفاع متوازن عالي الدقة بالأسود دون إضعاف الفيل.',
    reasonEn: 'High-precision Black defense vs 1.d4 keeping the c8-bishop free.',
  ),
];

/// Recommends balanced practical openings tuned to [userElo], prioritizing
/// unlearned lines outside the user's already-trained set.
List<OpeningRecommendation> recommendOpeningsForUser({
  required int userElo,
  required List<OpeningLine> allLines,
  required Set<String> repertoireIds,
  required Set<String> learnedIds,
  Side? sideFilter,
  int limit = 10,
}) {
  if (allLines.isEmpty || limit <= 0) return const [];

  final List<_OpeningRecTemplate> tierTemplates;
  if (userElo < 1200) {
    tierTemplates = _kBeginnerRecs;
  } else if (userElo < 1700) {
    tierTemplates = _kIntermediateRecs;
  } else {
    tierTemplates = _kAdvancedRecs;
  }

  final out = <OpeningRecommendation>[];
  final seenIds = <String>{};

  OpeningLine? findBestMatch(_OpeningRecTemplate t) {
    OpeningLine? learnedMatch;
    for (final l in allLines) {
      if (sideFilter != null && l.side != sideFilter) continue;
      if (l.side != t.side) continue;
      final lower = l.nameEn.toLowerCase();
      final ecoUpper = l.eco.toUpperCase();
      // Require ECO family alignment when matching templates like `caro-kann`
      // so `A11 English Opening: Caro-Kann Defensive System` (`1.c4`) never
      // receives `B1x` `1.e4` copy.
      final matches = ecoUpper.startsWith(t.ecoPrefix) ||
          (lower.contains(t.nameMatch) &&
              ecoUpper.startsWith(t.ecoPrefix.substring(0, 1)));
      if (!matches) continue;
      if (!learnedIds.contains(l.id)) {
        if (!repertoireIds.contains(l.id)) return l;
        learnedMatch ??= l;
      } else {
        learnedMatch ??= l;
      }
    }
    return learnedMatch;
  }

  for (final t in tierTemplates) {
    if (out.length >= limit) break;
    if (sideFilter != null && t.side != sideFilter) continue;
    final match = findBestMatch(t);
    if (match != null && seenIds.add(match.id)) {
      out.add(
        OpeningRecommendation(
          line: match,
          reasonAr: t.reasonAr,
          reasonEn: t.reasonEn,
        ),
      );
    }
  }

  // Fill remaining slots with diverse unlearned catalog lines matching tier difficulty.
  final targetDiff = userElo < 1200 ? 1 : (userElo < 1700 ? 2 : 3);
  for (final l in allLines) {
    if (out.length >= limit) break;
    if (sideFilter != null && l.side != sideFilter) continue;
    if (seenIds.contains(l.id) || learnedIds.contains(l.id)) continue;
    if ((l.difficulty - targetDiff).abs() > 1) continue;
    seenIds.add(l.id);
    out.add(
      OpeningRecommendation(
        line: l,
        reasonAr: 'مناسب لمستواك الحالي لتوسيع افتتاحياتك تدريجياً.',
        reasonEn: 'Matched to your current level to broaden your openings.',
      ),
    );
  }

  // Final backfill if filtered catalog is narrow.
  for (final l in allLines) {
    if (out.length >= limit) break;
    if (sideFilter != null && l.side != sideFilter) continue;
    if (!seenIds.add(l.id)) continue;
    out.add(
      OpeningRecommendation(
        line: l,
        reasonAr: 'خيار عملي متاح من مكتبة الافتتاحيات.',
        reasonEn: 'Practical line from the opening library.',
      ),
    );
  }

  return out;
}

String _shortOpeningPrefix(OpeningLine line, bool isAr) {
  final raw = line.name(isAr).trim();
  for (final sep in [':', '—', '–', '(']) {
    final idx = raw.indexOf(sep);
    if (idx > 0) {
      final cut = raw.substring(0, idx).trim();
      if (cut.isNotEmpty) return cut;
    }
  }
  return raw;
}

String _stripParens(String raw) =>
    raw.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();

/// Uses the concise opening family prefix when unique in [lines], and keeps
/// the variation subtitle when two or more lines share the same prefix.
List<String> buildDistinctOpeningTitles(List<OpeningLine> lines, bool isAr) {
  final prefixes = [for (final l in lines) _shortOpeningPrefix(l, isAr)];
  final counts = <String, int>{};
  for (final p in prefixes) {
    counts[p] = (counts[p] ?? 0) + 1;
  }
  return [
    for (var i = 0; i < lines.length; i++)
      (counts[prefixes[i]] ?? 0) > 1
          ? _stripParens(lines[i].name(isAr).trim())
          : prefixes[i],
  ];
}

String _openingPreviewFen(OpeningLine line) {
  Position pos = Chess.initial;
  for (final uci in line.movesUci.take(8)) {
    final m = Move.parse(uci);
    if (m == null || !pos.isLegal(m)) break;
    pos = pos.playUnchecked(m is NormalMove ? pos.normalizeMove(m) : m);
  }
  return pos.fen;
}

Future<void> showProOpeningPickerSheet(
  BuildContext context, {
  Side? initialSide,
  VoidCallback? onStartedTraining,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => ProOpeningPickerSheet(
      initialSide: initialSide,
      onStartedTraining: onStartedTraining,
    ),
  );
}

class ProOpeningPickerSheet extends ConsumerStatefulWidget {
  const ProOpeningPickerSheet({
    super.key,
    this.initialSide,
    this.onStartedTraining,
  });

  final Side? initialSide;
  final VoidCallback? onStartedTraining;

  @override
  ConsumerState<ProOpeningPickerSheet> createState() =>
      _ProOpeningPickerSheetState();
}

class _ProOpeningPickerSheetState extends ConsumerState<ProOpeningPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late Side _selectedSide = widget.initialSide ?? Side.white;
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<OpeningLine> _buildLines(
    OpeningsState oState,
    int userElo,
  ) {
    final q = _query.trim().toLowerCase();
    final side = _selectedSide;
    if (q.isNotEmpty) {
      final out = <OpeningLine>[];
      for (final line in oState.allLines) {
        if (line.side != side) continue;
        final hit = line.eco.toLowerCase().contains(q) ||
            line.nameEn.toLowerCase().contains(q) ||
            line.nameAr.toLowerCase().contains(q) ||
            line.movesSan.join(' ').toLowerCase().contains(q) ||
            line.movesUci.join(' ').toLowerCase().contains(q);
        if (!hit) continue;
        out.add(line);
        if (out.length >= 60) break;
      }
      return out;
    }
    final recs = recommendOpeningsForUser(
      userElo: userElo,
      allLines: oState.allLines,
      repertoireIds: oState.repertoireIds.toSet(),
      learnedIds: oState.learned.keys.toSet(),
      sideFilter: side,
      limit: 48,
    );
    final uniqueByPrefix = <OpeningLine>[];
    final overflow = <OpeningLine>[];
    final seenPrefixes = <String>{};
    for (final r in recs) {
      final key = _shortOpeningPrefix(r.line, false).toLowerCase();
      if (seenPrefixes.add(key)) {
        uniqueByPrefix.add(r.line);
      } else {
        overflow.add(r.line);
      }
    }
    final ordered = [...uniqueByPrefix, ...overflow];
    return ordered.take(24).toList(growable: false);
  }

  void _startTrainingLine(OpeningsController ctrl, OpeningLine line) {
    ctrl.addLineToRepertoire(line);
    ctrl.startLearnLine(line);
    Navigator.of(context).pop();
    widget.onStartedTraining?.call();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(userStatsProvider);
    final oState = ref.watch(openingsControllerProvider);
    final ctrl = ref.read(openingsControllerProvider.notifier);
    final isAr = settings.isArabic;
    final theme = Theme.of(context);
    final hint = theme.hintColor;
    final boardTheme = settings.boardTheme;

    final height = MediaQuery.sizeOf(context).height * 0.85;
    final lines = _buildLines(oState, stats.puzzleElo);
    final sideLabel = _selectedSide == Side.white
        ? (isAr ? 'للأبيض' : 'for White')
        : (isAr ? 'للأسود' : 'for Black');

    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isAr ? 'أضف افتتاحية' : 'Add opening',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (widget.initialSide != null)
                  Text(
                    sideLabel,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: hint,
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              key: const ValueKey('pro_opening_search'),
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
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
                hintText: isAr ? 'ابحث عن افتتاحية...' : 'Search openings...',
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          if (widget.initialSide == null) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: LotusSegmentedTabs(
                labels: [isAr ? 'الأبيض' : 'White', isAr ? 'الأسود' : 'Black'],
                selectedIndex: _selectedSide == Side.black ? 1 : 0,
                onChanged: (idx) => setState(
                  () => _selectedSide = idx == 1 ? Side.black : Side.white,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Expanded(
            child: lines.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        isAr
                            ? 'لا توجد افتتاحيات مطابقة للبحث.'
                            : 'No matching openings found.',
                        style: TextStyle(color: hint),
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final titles = buildDistinctOpeningTitles(lines, isAr);
                      final cols = constraints.maxWidth >= 600 ? 4 : 2;
                      final gridPad = 32.0 + (cols - 1) * 10.0;
                      final cardW = ((constraints.maxWidth - gridPad) / cols)
                          .clamp(110.0, 210.0);
                      final miniSize = (cardW - 20).clamp(80.0, 165.0);
                      final textScale =
                          MediaQuery.textScalerOf(context).scale(12.5);
                      final titleSlotHeight =
                          (textScale * 2.55).clamp(32.0, 56.0);
                      final extent = miniSize + titleSlotHeight + 28.0;
                      return GridView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                        itemCount: lines.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          mainAxisExtent: extent,
                        ),
                        itemBuilder: (_, idx) {
                          final line = lines[idx];
                          return LotusElevatedCard(
                            key: ValueKey('picker_opening_${line.id}'),
                            onTap: () => _startTrainingLine(ctrl, line),
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                            radius: 16,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  height: titleSlotHeight,
                                  child: Center(
                                    child: Text(
                                      titles[idx],
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        height: 1.2,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Expanded(
                                  child: Center(
                                    child: MiniChessBoard(
                                      fen: _openingPreviewFen(line),
                                      size: miniSize,
                                      orientation: line.side,
                                      boardTheme: boardTheme,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
