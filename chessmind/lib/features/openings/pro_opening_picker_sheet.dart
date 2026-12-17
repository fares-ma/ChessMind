import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../data/opening_stats_loader.dart';
import '../../data/openings_data.dart';
import '../account/connect_accounts_sheet.dart';
import 'dynamic_opening_course_service.dart';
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
      final matches = lower.contains(t.nameMatch) ||
          l.eco.toUpperCase().startsWith(t.ecoPrefix);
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
        reasonAr: 'مناسب لمستواك الحالي (${l.eco}) لتوسيع ترسانتك تدريجياً.',
        reasonEn: 'Matched to your current level (${l.eco}) to broaden your repertoire.',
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
        reasonAr: 'خيار عملي متاح من قاعدة الافتتاحيات (${l.eco}).',
        reasonEn: 'Practical line from the opening catalog (${l.eco}).',
      ),
    );
  }

  return out;
}

class _FamilyFilter {
  const _FamilyFilter(this.key, this.labelAr, this.labelEn, this.queryTerms);

  final String key;
  final String labelAr;
  final String labelEn;
  final List<String> queryTerms;
}

const List<_FamilyFilter> _kFamilies = [
  _FamilyFilter('all', 'الكل', 'All', []),
  _FamilyFilter('sicilian', 'الصقلي', 'Sicilian', ['sicilian']),
  _FamilyFilter('italian', 'الإيطالي', 'Italian', ['italian', 'giuoco']),
  _FamilyFilter('spanish', 'روي لوبيز', 'Ruy Lopez', ['ruy lopez', 'spanish']),
  _FamilyFilter('london', 'لندن', 'London', ['london']),
  _FamilyFilter('qg', 'غامبيت الوزير', "Queen's Gambit", ["queen's gambit"]),
  _FamilyFilter('french', 'الفرنسي', 'French', ['french']),
  _FamilyFilter('caro', 'كارو-كان', 'Caro-Kann', ['caro-kann', 'caro']),
  _FamilyFilter('kid', 'الهندي الملكي', "King's Indian", ["king's indian"]),
  _FamilyFilter('english', 'الإنجليزي', 'English', ['english']),
  _FamilyFilter('scotch', 'الاسكتلندي', 'Scotch', ['scotch']),
];

Future<void> showProOpeningPickerSheet(
  BuildContext context, {
  VoidCallback? onStartedTraining,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => ProOpeningPickerSheet(onStartedTraining: onStartedTraining),
  );
}

enum _PickerTab { recommended, repertoire, catalog, fromGames }

class ProOpeningPickerSheet extends ConsumerStatefulWidget {
  const ProOpeningPickerSheet({super.key, this.onStartedTraining});

  final VoidCallback? onStartedTraining;

  @override
  ConsumerState<ProOpeningPickerSheet> createState() =>
      _ProOpeningPickerSheetState();
}

class _ProOpeningPickerSheetState extends ConsumerState<ProOpeningPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  _PickerTab _tab = _PickerTab.recommended;
  Side? _sideFilter;
  String _familyKey = 'all';
  String _query = '';
  bool _generatingCourse = false;

  List<OpeningLine> _personalLines = const [];
  bool _loadingPersonal = false;
  String _personalLoadedKey = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _ensurePersonalGames(
    UserStats stats,
    AppSettings settings,
  ) async {
    final handles = <String>{
      if (settings.lichessUsername.trim().isNotEmpty)
        settings.lichessUsername.trim(),
      if (settings.chessComUsername.trim().isNotEmpty)
        settings.chessComUsername.trim(),
    };
    final key =
        '${stats.savedGames.length}|${_sideFilter?.name ?? 'all'}|${handles.join(',')}';
    if (_personalLoadedKey == key) return;
    _personalLoadedKey = key;
    if (stats.savedGames.isEmpty) {
      if (mounted) {
        setState(() {
          _personalLines = const [];
          _loadingPersonal = false;
        });
      }
      return;
    }
    if (mounted) setState(() => _loadingPersonal = true);
    try {
      final built = await DynamicOpeningCourseGenerator.buildFromUserGames(
        games: stats.savedGames,
        playerHandles: handles,
        filterSide: _sideFilter,
      );
      if (!mounted || _personalLoadedKey != key) return;
      setState(() => _personalLines = built);
    } finally {
      if (mounted && _personalLoadedKey == key) {
        setState(() => _loadingPersonal = false);
      }
    }
  }

  List<OpeningLine> _filterCatalog(OpeningsState oState) {
    final q = _query.trim().toLowerCase();
    final fam = _kFamilies.firstWhere(
      (f) => f.key == _familyKey,
      orElse: () => _kFamilies.first,
    );
    final source = oState.allLines;
    final out = <OpeningLine>[];
    for (final line in source) {
      if (_sideFilter != null && line.side != _sideFilter) continue;
      if (fam.queryTerms.isNotEmpty) {
        final nameL = line.nameEn.toLowerCase();
        if (!fam.queryTerms.any(nameL.contains)) continue;
      }
      if (q.isNotEmpty) {
        final hit = line.eco.toLowerCase().contains(q) ||
            line.nameEn.toLowerCase().contains(q) ||
            line.nameAr.toLowerCase().contains(q) ||
            line.movesSan.join(' ').toLowerCase().contains(q) ||
            line.movesUci.join(' ').toLowerCase().contains(q);
        if (!hit) continue;
      }
      out.add(line);
      if (out.length >= 250) break;
    }
    return out;
  }

  void _startTrainingLine(OpeningsController ctrl, OpeningLine line) {
    ctrl.addLineToRepertoire(line);
    ctrl.startLearnLine(line);
    Navigator.of(context).pop();
    widget.onStartedTraining?.call();
  }

  Future<void> _generate15LineCourse(
    BuildContext context,
    OpeningsController ctrl,
    OpeningLine line,
    bool isAr,
  ) async {
    if (_generatingCourse) return;
    setState(() => _generatingCourse = true);
    try {
      final count = await ctrl.generateDynamicCourse(
        titleEn: line.nameEn,
        titleAr: line.nameAr,
        eco: line.eco,
        side: line.side,
        seedMovesUci: line.movesUci.take(6).toList(growable: false),
        band: OpeningRatingBand.all,
        targetLines: 15,
      );
      if (!mounted) return;
      final msg = count > 0
          ? (isAr
              ? 'تمت إضافة $count خطوط عملية إلى افتتاحياتك (${line.name(true)}).'
              : 'Added $count practical lines for ${line.name(false)}.')
          : (isAr
              ? 'أغلب خطوط هذا التفرع موجودة بالفعل في افتتاحياتك.'
              : 'Branches from this line are already in your repertoire.');
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
    } finally {
      if (mounted) setState(() => _generatingCourse = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(userStatsProvider);
    final oState = ref.watch(openingsControllerProvider);
    final ctrl = ref.read(openingsControllerProvider.notifier);
    final isAr = settings.isArabic;
    final s = AppStrings.of(isAr);
    final theme = Theme.of(context);
    final hint = theme.hintColor;
    final totalCatalog = oState.ecoDb.allLines.length;

    if (_tab == _PickerTab.fromGames) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensurePersonalGames(stats, settings);
      });
    }

    final height = MediaQuery.sizeOf(context).height * 0.88;
    final recs = recommendOpeningsForUser(
      userElo: stats.puzzleElo,
      allLines: oState.allLines,
      repertoireIds: oState.repertoireIds.toSet(),
      learnedIds: oState.learned.keys.toSet(),
      sideFilter: _sideFilter,
      limit: 12,
    );

    final qLower = _query.trim().toLowerCase();
    final filteredRecs = qLower.isEmpty
        ? recs
        : recs.where((r) {
            final l = r.line;
            return l.eco.toLowerCase().contains(qLower) ||
                l.nameEn.toLowerCase().contains(qLower) ||
                l.nameAr.toLowerCase().contains(qLower);
          }).toList();

    final myRep = oState.repertoireLines.where((l) {
      if (_sideFilter != null && l.side != _sideFilter) return false;
      if (qLower.isEmpty) return true;
      return l.eco.toLowerCase().contains(qLower) ||
          l.nameEn.toLowerCase().contains(qLower) ||
          l.nameAr.toLowerCase().contains(qLower);
    }).toList();

    final catalogMatches =
        _tab == _PickerTab.catalog ? _filterCatalog(oState) : const <OpeningLine>[];

    final filteredPersonal = qLower.isEmpty
        ? _personalLines
        : _personalLines.where((l) {
            return l.eco.toLowerCase().contains(qLower) ||
                l.nameEn.toLowerCase().contains(qLower) ||
                l.nameAr.toLowerCase().contains(qLower);
          }).toList();

    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Row(
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  color: AppColors.emerald,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isAr ? 'اختر افتتاحيتك' : 'Choose Your Opening',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.emerald.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    isAr ? '$totalCatalog افتتاحية' : '$totalCatalog lines',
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
              key: const ValueKey('pro_opening_search'),
              controller: _searchCtrl,
              onChanged: (v) {
                setState(() {
                  _query = v;
                  if (v.trim().isNotEmpty && _tab == _PickerTab.recommended) {
                    _tab = _PickerTab.catalog;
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
                    ? 'ابحث بالاسم أو كود ECO (مثل B20، الصقلي، لندن)...'
                    : 'Search by name, ECO code (B20), or moves...',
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
                    _PickerTab.recommended,
                    isAr ? 'مقترحة لك' : 'Recommended',
                  ),
                  (
                    _PickerTab.repertoire,
                    isAr
                        ? 'افتتاحياتي (${oState.repertoireLines.length})'
                        : 'My Openings (${oState.repertoireLines.length})',
                  ),
                  (
                    _PickerTab.catalog,
                    isAr ? 'الكل ($totalCatalog)' : 'Catalog ($totalCatalog)',
                  ),
                  (
                    _PickerTab.fromGames,
                    isAr ? 'من مبارياتك' : 'From Games',
                  ),
                ]) ...[
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      key: ValueKey('pro_opening_tab_${pair.$1.name}'),
                      label: Text(pair.$2),
                      selected: _tab == pair.$1,
                      onSelected: (_) => setState(() => _tab = pair.$1),
                    ),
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
                  label: Text(isAr ? 'الكل' : 'All Sides'),
                  selected: _sideFilter == null,
                  onSelected: (_) => setState(() => _sideFilter = null),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text(s.white),
                  selected: _sideFilter == Side.white,
                  onSelected: (_) => setState(() => _sideFilter = Side.white),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text(s.black),
                  selected: _sideFilter == Side.black,
                  onSelected: (_) => setState(() => _sideFilter = Side.black),
                ),
                if (_tab == _PickerTab.catalog) ...[
                  const SizedBox(width: 10),
                  for (final fam in _kFamilies)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        label: Text(isAr ? fam.labelAr : fam.labelEn),
                        selected: _familyKey == fam.key,
                        onSelected: (_) =>
                            setState(() => _familyKey = fam.key),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const Divider(height: 14),
          Expanded(
            child: switch (_tab) {
              _PickerTab.recommended => _buildRecommendedList(
                  context,
                  filteredRecs,
                  oState,
                  ctrl,
                  isAr,
                  hint,
                ),
              _PickerTab.repertoire => _buildLinesList(
                  context,
                  myRep,
                  oState,
                  ctrl,
                  isAr,
                  hint,
                  showMastery: true,
                  emptyText: isAr
                      ? 'أضف أي افتتاحية من الكتالوج أو المقترحة لتظهر هنا.'
                      : 'Add any opening from Catalog or Recommended to build your set.',
                ),
              _PickerTab.catalog => _buildLinesList(
                  context,
                  catalogMatches,
                  oState,
                  ctrl,
                  isAr,
                  hint,
                  showCourseGen: true,
                  emptyText: isAr
                      ? 'لا توجد نتائج مطابقة للبحث — جرّب كلمة أخرى.'
                      : 'No matching openings found — try another search.',
                ),
              _PickerTab.fromGames => _buildGamesList(
                  context,
                  filteredPersonal,
                  oState,
                  ctrl,
                  isAr,
                  hint,
                  stats,
                ),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildRecommendedList(
    BuildContext context,
    List<OpeningRecommendation> recs,
    OpeningsState oState,
    OpeningsController ctrl,
    bool isAr,
    Color hint,
  ) {
    if (recs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            isAr ? 'لا توجد مقترحات مطابقة للفلتر.' : 'No matching suggestions.',
            style: TextStyle(color: hint),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: recs.length,
      itemBuilder: (ctx, idx) {
        final r = recs[idx];
        return _OpeningPickerTile(
          line: r.line,
          subtitle: r.reason(isAr),
          oState: oState,
          ctrl: ctrl,
          isAr: isAr,
          onTrain: () => _startTrainingLine(ctrl, r.line),
        );
      },
    );
  }

  Widget _buildLinesList(
    BuildContext context,
    List<OpeningLine> lines,
    OpeningsState oState,
    OpeningsController ctrl,
    bool isAr,
    Color hint, {
    bool showMastery = false,
    bool showCourseGen = false,
    required String emptyText,
  }) {
    if (lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            emptyText,
            textAlign: TextAlign.center,
            style: TextStyle(color: hint),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: lines.length,
      itemBuilder: (ctx, idx) {
        final line = lines[idx];
        final preview = line.movesSan.take(8).join(' ');
        final mastery = showMastery ? oState.lineMastery(line) : null;
        return _OpeningPickerTile(
          line: line,
          subtitle: preview,
          mastery: mastery,
          oState: oState,
          ctrl: ctrl,
          isAr: isAr,
          onTrain: () => _startTrainingLine(ctrl, line),
          onCourseGen: showCourseGen && line.movesUci.length >= 3
              ? () => _generate15LineCourse(context, ctrl, line, isAr)
              : null,
        );
      },
    );
  }

  Widget _buildGamesList(
    BuildContext context,
    List<OpeningLine> lines,
    OpeningsState oState,
    OpeningsController ctrl,
    bool isAr,
    Color hint,
    UserStats stats,
  ) {
    if (_loadingPersonal) {
      return const Center(child: CircularProgressIndicator());
    }
    if (stats.savedGames.isEmpty || lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.sync_rounded, size: 40, color: hint),
              const SizedBox(height: 10),
              Text(
                isAr
                    ? 'اربط حساب Lichess أو Chess.com أو استورد PGN لتظهر افتتاحياتك من مبارياتك الفعلية.'
                    : 'Connect Lichess / Chess.com or import a PGN to build openings from your real games.',
                textAlign: TextAlign.center,
                style: TextStyle(color: hint, height: 1.4),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () {
                  final hostContext = Navigator.of(context).context;
                  Navigator.of(context).pop();
                  ConnectAccountsSheet.show(hostContext);
                },
                icon: const Icon(Icons.link_rounded, size: 18),
                label: Text(isAr ? 'ربط حساب شطرنج' : 'Connect Chess Account'),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: lines.length,
      itemBuilder: (ctx, idx) {
        final line = lines[idx];
        return _OpeningPickerTile(
          line: line,
          subtitle: line.idea(isAr),
          oState: oState,
          ctrl: ctrl,
          isAr: isAr,
          onTrain: () => _startTrainingLine(ctrl, line),
        );
      },
    );
  }
}

class _OpeningPickerTile extends StatelessWidget {
  const _OpeningPickerTile({
    required this.line,
    required this.subtitle,
    required this.oState,
    required this.ctrl,
    required this.isAr,
    required this.onTrain,
    this.mastery,
    this.onCourseGen,
  });

  final OpeningLine line;
  final String subtitle;
  final int? mastery;
  final OpeningsState oState;
  final OpeningsController ctrl;
  final bool isAr;
  final VoidCallback onTrain;
  final VoidCallback? onCourseGen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inRep = oState.isInRepertoire(line.id);
    final isLearned = oState.isLearned(line.id);
    final sideLabel = line.side == Side.white
        ? (isAr ? 'أبيض' : 'White')
        : (isAr ? 'أسود' : 'Black');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.emerald.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  line.eco,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.emerald,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: theme.dividerColor.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  sideLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: theme.hintColor,
                  ),
                ),
              ),
              if (mastery != null) ...[
                const SizedBox(width: 6),
                Text(
                  '$mastery/10',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.amber,
                  ),
                ),
              ] else if (isLearned) ...[
                const SizedBox(width: 6),
                const Icon(
                  Icons.check_circle_rounded,
                  size: 16,
                  color: AppColors.emerald,
                ),
              ],
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: inRep
                    ? (isAr ? 'إزالة من افتتاحياتي' : 'Remove from My Openings')
                    : (isAr ? 'حفظ في افتتاحياتي' : 'Save to My Openings'),
                onPressed: () {
                  if (inRep) {
                    ctrl.toggleRepertoire(line.id);
                  } else {
                    ctrl.addLineToRepertoire(line);
                  }
                },
                icon: Icon(
                  inRep
                      ? Icons.bookmark_added_rounded
                      : Icons.bookmark_add_outlined,
                  color: inRep ? AppColors.emerald : theme.hintColor,
                  size: 20,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            line.name(isAr),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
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
          const SizedBox(height: 8),
          Row(
            children: [
              if (onCourseGen != null) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onCourseGen,
                    icon: const Icon(Icons.account_tree_outlined, size: 16),
                    label: Text(
                      isAr ? 'مسار 15 خط' : '15-line course',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: FilledButton.icon(
                  onPressed: onTrain,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: Text(
                    isAr ? 'تدرّب' : 'Train',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
