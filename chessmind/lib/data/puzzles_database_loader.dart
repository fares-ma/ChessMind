import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import '../core/platform/platform_compat.dart';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/storage/local_chess_db.dart';
import 'puzzle_theme_catalog.dart';
import 'puzzles_data.dart';

const String _puzzlesAssetPath = 'assets/data/puzzles_cc0.tsv.gz';
const String _puzzlesShardDir = 'assets/data/puzzles';
const int _maxLruPuzzleShards = 4;
const int _maxLruLotusShards = 6;

/// Lotus Chess 4.0.6 taxonomy shards (`lotus_<theme>.tsv.gz`, 24 themes ×
/// 13 rating bands) — provenance `lotus_chess_4.0.6` in every row.
const String kLotusShardPrefix = 'assets/data/puzzles/lotus_';
const String kLotusManifestAsset = 'assets/data/puzzles/lotus_manifest.json';

const List<String> kAll24PuzzleThemes = <String>[
  'mateIn1',
  'mateIn2',
  'mateIn3',
  'fork',
  'pin',
  'skewer',
  'discoveredAttack',
  'sacrifice',
  'deflection',
  'backRankMate',
  'trappedPiece',
  'endgame',
  'attraction',
  'clearance',
  'hangingPiece',
  'interference',
  'kingsideAttack',
  'opening',
  'promotion',
  'quietMove',
  'smotheredMate',
  'xRayAttack',
  'zugzwang',
  'doubleCheck',
];

const List<({String id, int min, int max, String label})> kRatingBrackets =
    <({String id, int min, int max, String label})>[
  (id: '400_600', min: 400, max: 600, label: '400–600'),
  (id: '600_800', min: 600, max: 800, label: '600–800'),
  (id: '800_1000', min: 800, max: 1000, label: '800–1000'),
  (id: '1000_1200', min: 1000, max: 1200, label: '1000–1200'),
  (id: '1200_1400', min: 1200, max: 1400, label: '1200–1400'),
  (id: '1400_1600', min: 1400, max: 1600, label: '1400–1600'),
  (id: '1600_1800', min: 1600, max: 1800, label: '1600–1800'),
  (id: '1800_2000', min: 1800, max: 2000, label: '1800–2000'),
  (id: '2000_2200', min: 2000, max: 2200, label: '2000–2200'),
  (id: '2200_2400', min: 2200, max: 2400, label: '2200–2400'),
  (id: '2400_2600', min: 2400, max: 2600, label: '2400–2600'),
  (id: '2600_2800', min: 2600, max: 2800, label: '2600–2800'),
  (id: '2800_3000', min: 2800, max: 3000, label: '2800–3000'),
];

final Set<String> _kSpecific24Themes = <String>{
  ...kAll24PuzzleThemes.where((t) => t != 'endgame' && t != 'opening'),
};

const Map<String, ({String titleAr, String titleEn, String hintAr, String hintEn})>
    _kThemeCopy =
    <String, ({String titleAr, String titleEn, String hintAr, String hintEn})>{
  'mateIn1': (
    titleAr: 'كش مات في نقلة واحدة',
    titleEn: 'Checkmate in 1',
    hintAr: 'ابحث عن الضربة القاضية التي تنهي الدور فوراً.',
    hintEn: 'Find the immediate checkmating move.',
  ),
  'mateIn2': (
    titleAr: 'كش مات في نقلتين',
    titleEn: 'Checkmate in 2',
    hintAr: 'ابدأ بكش أو تضحية إجبارية تمهد للمات في النقلة التالية.',
    hintEn: 'Force the king with a check or sacrifice to mate next move.',
  ),
  'mateIn3': (
    titleAr: 'كش مات في 3 نقلات',
    titleEn: 'Checkmate in 3',
    hintAr: 'احسب التسلسل الإجباري بالكامل حتى كش مات.',
    hintEn: 'Calculate the forcing sequence all the way to checkmate.',
  ),
  'fork': (
    titleAr: 'شوكة تكتيكية',
    titleEn: 'Tactical Fork',
    hintAr: 'ابحث عن نقلة تهاجم هدفين ثمينين في وقت واحد.',
    hintEn: 'Look for a move attacking two valuable targets at once.',
  ),
  'pin': (
    titleAr: 'تكتيك التثبيت',
    titleEn: 'Tactical Pin',
    hintAr: 'استغل القطعة المثبتة على الملك أو قطعة أثمن خلفها.',
    hintEn: 'Exploit a piece pinned to the king or a higher-value piece.',
  ),
  'skewer': (
    titleAr: 'تكتيك السيخ',
    titleEn: 'Skewer Tactic',
    hintAr: 'هاجم قطعة ثمينة لإجبارها على الابتعاد وخطف ما خلفها.',
    hintEn: 'Attack a high-value piece to win the piece behind it.',
  ),
  'discoveredAttack': (
    titleAr: 'الهجوم المكشوف',
    titleEn: 'Discovered Attack',
    hintAr: 'حرّك القطعة الأمامية بتهديد لتكشف هجوم قطعة خلفها.',
    hintEn: 'Move the blocking piece with tempo to unleash a hidden attacker.',
  ),
  'sacrifice': (
    titleAr: 'تضحية تكتيكية',
    titleEn: 'Tactical Sacrifice',
    hintAr: 'ضحِّ بمادة لفتح الخطوط أو كسب هجوم حاسم.',
    hintEn: 'Sacrifice material to break open lines or win decisively.',
  ),
  'deflection': (
    titleAr: 'تشتيت المدافع',
    titleEn: 'Deflection',
    hintAr: 'أبعد القطعة المدافعة عن واجبها الأساسي.',
    hintEn: 'Lure the key defender away from what it protects.',
  ),
  'backRankMate': (
    titleAr: 'مات الصف الخلفي',
    titleEn: 'Back-Rank Mate',
    hintAr: 'استغل ضعف الصف الأخير وحصار الملك خلف بيادقه.',
    hintEn: 'Exploit a weak back rank where the king lacks escape.',
  ),
  'backRank': (
    titleAr: 'مات الصف الخلفي',
    titleEn: 'Back-Rank Mate',
    hintAr: 'استغل ضعف الصف الأخير وحصار الملك خلف بيادقه.',
    hintEn: 'Exploit a weak back rank where the king lacks escape.',
  ),
  'trappedPiece': (
    titleAr: 'اصطياد قطعة محاصرة',
    titleEn: 'Trapped Piece',
    hintAr: 'أغلق كل مربعات الهروب أمام القطعة المتقدمة.',
    hintEn: 'Cut off every escape square to trap the enemy piece.',
  ),
  'endgame': (
    titleAr: 'تكتيك النهاية',
    titleEn: 'Endgame Tactic',
    hintAr: 'نشّط الملك أو ادفع البيدق السالك بدقة النهايات.',
    hintEn: 'Use endgame precision with king activity or passed pawns.',
  ),
  'attraction': (
    titleAr: 'اجتذاب الملك أو القطعة',
    titleEn: 'Attraction Decoy',
    hintAr: 'اجذب قطعة الخصم إلى مربع سيئ بالتضحية.',
    hintEn: 'Lure an enemy piece onto a vulnerable square.',
  ),
  'clearance': (
    titleAr: 'إخلاء المربع أو الخط',
    titleEn: 'Clearance Tactic',
    hintAr: 'أفرغ مربعاً أو وتراً لإتاحة الطريق لقطعة أخرى.',
    hintEn: 'Vacate a key square or line for another attacking piece.',
  ),
  'hangingPiece': (
    titleAr: 'قطعة غير محمية',
    titleEn: 'Hanging Piece',
    hintAr: 'لاحظ القطعة المعلقة أو المدافَع عنها بشكل غير كافٍ.',
    hintEn: 'Spot the undefended or overloaded enemy piece.',
  ),
  'interference': (
    titleAr: 'تكتيك القطع والاعتراض',
    titleEn: 'Interference',
    hintAr: 'اعترض خط الاتصال بين قطعتين مدافعتين.',
    hintEn: 'Place a piece between two coordinating defenders.',
  ),
  'kingsideAttack': (
    titleAr: 'هجوم على جناح الملك',
    titleEn: 'Kingside Attack',
    hintAr: 'ركز قطعك على حصن ملك الخصم في جناح الملك.',
    hintEn: 'Concentrate your forces against the enemy kingside.',
  ),
  'opening': (
    titleAr: 'تكتيك الافتتاح',
    titleEn: 'Opening Tactic',
    hintAr: 'عاقب تأخر الانتشار أو الأخطاء المبكرة في الافتتاح.',
    hintEn: 'Punish early opening inaccuracies and slow development.',
  ),
  'promotion': (
    titleAr: 'ترقية البيدق',
    titleEn: 'Pawn Promotion',
    hintAr: 'مهد الطريق لترقية البيدق المتقدم.',
    hintEn: 'Clear the path to promote your passed pawn.',
  ),
  'quietMove': (
    titleAr: 'نقلة هادئة حاسمة',
    titleEn: 'Quiet Winning Move',
    hintAr: 'أحياناً النقلة الهادئة بلا كش هي الأقوى — ابحث عن التهديد غير القابل للدفاع.',
    hintEn: 'Look for a calm, non-checking move creating an unstoppable threat.',
  ),
  'smotheredMate': (
    titleAr: 'المات المخنوق',
    titleEn: 'Smothered Mate',
    hintAr: 'الملك محاصر بقطعه الخاصة — ابحث عن ضربة الحصان!',
    hintEn: 'The king is boxed in by its own pieces — look for a knight strike!',
  ),
  'xRayAttack': (
    titleAr: 'هجوم الأشعة السينية',
    titleEn: 'X-Ray Attack',
    hintAr: 'اهجم عبر قطعة الخصم نحو الهدف خلفها.',
    hintEn: 'Attack through an enemy piece along a rank, file, or diagonal.',
  ),
  'zugzwang': (
    titleAr: 'إجبار الحركة (Zugzwang)',
    titleEn: 'Zugzwang',
    hintAr: 'اجعل أي نقلة متاحة للخصم تضر بوضعه.',
    hintEn: 'Leave your opponent with no move that does not worsen their position.',
  ),
  'doubleCheck': (
    titleAr: 'الكش المزدوج',
    titleEn: 'Double Check',
    hintAr: 'كش بقطعتين معاً يجبر الملك على الحركة.',
    hintEn: 'Deliver check with two pieces at once to force the king to move.',
  ),
  'discoveredCheck': (
    titleAr: 'الكش المكشوف',
    titleEn: 'Discovered Check',
    hintAr: 'افتح خط كش لقطعة خلفية أثناء مهاجمة هدف آخر.',
    hintEn: 'Reveal a check from behind while attacking another target.',
  ),
  'intermezzo': (
    titleAr: 'النقلة البينية (Zwischenzug)',
    titleEn: 'Intermezzo',
    hintAr: 'أدخل نقلة إجبارية مفاجئة قبل استعادة القطعة.',
    hintEn: 'Insert an unexpected forcing move before recapturing.',
  ),
  'crushing': (
    titleAr: 'ضربة تكتيكية ساحقة',
    titleEn: 'Crushing Tactic',
    hintAr: 'احسب النقلات الإجبارية لاقتناص تفوق حاسم.',
    hintEn: 'Calculate forcing moves to seize a decisive advantage.',
  ),
  'advantage': (
    titleAr: 'كسب أفضلية واضحة',
    titleEn: 'Winning Advantage',
    hintAr: 'اعثر على أدق نقلة تمنحك التفوق المادي أو الموضعي.',
    hintEn: 'Find the precise move that secures a clear advantage.',
  ),
};

/// Indexed database of curated and CC0 tactical puzzles with lazy on-demand
/// theme-shard loading and bounded 4-slot LRU cache for zero startup bloat.
class PuzzlesDatabase {
  PuzzlesDatabase._(
    this.allPuzzles,
    this._byTheme, {
    this._manifestTotalUnique,
    this._themeCounts = const <String, int>{},
  });

  /// Builds a [PuzzlesDatabase] indexed by all theme tags.
  factory PuzzlesDatabase.fromPuzzles(
    List<ChessPuzzle> puzzles, {
    int? manifestTotalUnique,
    Map<String, int> themeCounts = const <String, int>{},
  }) {
    final byTheme = <String, List<ChessPuzzle>>{};
    for (final puzzle in puzzles) {
      final keys = <String>{...puzzle.effectiveTags};
      if (keys.contains('backRank') || keys.contains('backRankMate')) {
        keys.add('backRank');
        keys.add('backRankMate');
      }
      for (final key in keys) {
        byTheme.putIfAbsent(key, () => <ChessPuzzle>[]).add(puzzle);
      }
    }
    return PuzzlesDatabase._(
      List<ChessPuzzle>.unmodifiable(puzzles),
      byTheme.map(
        (key, list) => MapEntry(key, List<ChessPuzzle>.unmodifiable(list)),
      ),
      manifestTotalUnique: manifestTotalUnique,
      themeCounts: themeCounts,
    );
  }

  final List<ChessPuzzle> allPuzzles;
  final Map<String, List<ChessPuzzle>> _byTheme;
  final int? _manifestTotalUnique;
  final Map<String, int> _themeCounts;

  final LinkedHashMap<String, List<ChessPuzzle>> _shardCache =
      LinkedHashMap<String, List<ChessPuzzle>>();
  final Map<String, Future<List<ChessPuzzle>>> _inFlightShards =
      <String, Future<List<ChessPuzzle>>>{};

  final LinkedHashMap<String, List<ChessPuzzle>> _lotusCache =
      LinkedHashMap<String, List<ChessPuzzle>>();
  final Map<String, Future<List<ChessPuzzle>>> _lotusInFlight =
      <String, Future<List<ChessPuzzle>>>{};

  /// Whether [theme] has a Lotus taxonomy shard.
  static bool isLotusTheme(String? theme) =>
      theme != null && kLotusPuzzleThemes.contains(theme);

  /// Lazily loads (and LRU-caches) the Lotus shard for [theme].
  Future<List<ChessPuzzle>> loadLotusTheme(String theme) async {
    if (!isLotusTheme(theme)) return const <ChessPuzzle>[];
    final cached = _lotusCache[theme];
    if (cached != null) {
      _touchLotus(theme, cached);
      return cached;
    }
    final pending = _lotusInFlight[theme];
    if (pending != null) return pending;
    final future = () async {
      try {
        final data = await rootBundle.load('$kLotusShardPrefix$theme.tsv.gz');
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        return await runCompute(() => decodeLotusShardBytes(bytes, theme));
      } catch (_) {
        return const <ChessPuzzle>[];
      }
    }();
    _lotusInFlight[theme] = future;
    try {
      final list = await future;
      if (list.isNotEmpty) _touchLotus(theme, list);
      return list;
    } finally {
      _lotusInFlight.remove(theme);
    }
  }

  void _touchLotus(String key, List<ChessPuzzle> list) {
    _lotusCache.remove(key);
    _lotusCache[key] = list;
    while (_lotusCache.length > _maxLruLotusShards) {
      _lotusCache.remove(_lotusCache.keys.first);
    }
  }

  /// Full unique puzzle pool available across core + lazy disk theme shards.
  int get totalAvailableCount {
    final m = _manifestTotalUnique ?? 0;
    return m > allPuzzles.length ? m : allPuzzles.length;
  }

  /// Number of theme shards currently loaded in the LRU memory cache.
  int get loadedShardCount => _shardCache.length;

  /// Total puzzles known for [theme] across shards or in-memory index.
  int countForTheme(String theme) {
    final norm = _normalizeShardTheme(theme);
    final manifestCount = _themeCounts[norm] ?? 0;
    final memCount = (_byTheme[theme] ?? const <ChessPuzzle>[]).length;
    return manifestCount > memCount ? manifestCount : memCount;
  }

  /// Fallback database containing the 144 curated [kChessPuzzles].
  static final PuzzlesDatabase fallback =
      PuzzlesDatabase.fromPuzzles(kChessPuzzles);

  /// Decodes a gzipped CC0 puzzles TSV into a [PuzzlesDatabase].
  static PuzzlesDatabase fromRawBytes(Uint8List gzBytes) =>
      _decodeAndBuild(gzBytes);

  /// Loads the fast core CC0 puzzles + optional shard manifest on a background
  /// isolate (heavy per-theme shards load lazily only when selected).
  static Future<PuzzlesDatabase> loadFromAsset() async {
    try {
      final data = await rootBundle.load(_puzzlesAssetPath);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      int? manifestUnique;
      Map<String, int> themeCounts = const <String, int>{};
      try {
        final manifestStr = await rootBundle.loadString(
          '$_puzzlesShardDir/manifest.json',
        );
        final decoded = jsonDecode(manifestStr);
        if (decoded is Map<String, dynamic>) {
          final rawUnique = (decoded['totalUnique'] as num?)?.toInt() ?? 0;
          manifestUnique = rawUnique + kChessPuzzles.length;
          final rawThemes = decoded['themes'];
          if (rawThemes is Map) {
            themeCounts = <String, int>{
              for (final e in rawThemes.entries)
                e.key.toString(): (e.value as num).toInt(),
            };
          }
        }
      } catch (_) {}

      return await runCompute(
        () => _decodeAndBuild(
          bytes,
          manifestTotalUnique: manifestUnique,
          themeCounts: themeCounts,
        ),
      );
    } catch (_) {
      return fallback;
    }
  }

  static String _normalizeShardTheme(String theme) =>
      theme == 'backRank' ? 'backRankMate' : theme;

  static List<ChessPuzzle> _filterElo(
    List<ChessPuzzle> pool, {
    int? minElo,
    int? maxElo,
  }) {
    if (minElo == null && maxElo == null) return pool;
    return pool
        .where(
          (p) =>
              (minElo == null || p.rating >= minElo) &&
              (maxElo == null || p.rating <= maxElo),
        )
        .toList(growable: false);
  }

  /// Queries puzzles optionally filtered by [theme] and inclusive [minElo]/[maxElo].
  /// Checks cached theme shard first, then fast in-memory index.
  List<ChessPuzzle> query({String? theme, int? minElo, int? maxElo}) {
    final lotus = theme == null ? null : _lotusCache[theme];
    if (lotus != null) {
      return mergePuzzleLists(
        _filterElo(lotus, minElo: minElo, maxElo: maxElo),
        _queryBase(theme: theme, minElo: minElo, maxElo: maxElo),
      );
    }
    return _queryBase(theme: theme, minElo: minElo, maxElo: maxElo);
  }

  List<ChessPuzzle> _queryBase({String? theme, int? minElo, int? maxElo}) {
    if (theme != null && theme.isNotEmpty) {
      final shardKey = _normalizeShardTheme(theme);
      final cachedShard = _shardCache[shardKey];
      if (cachedShard != null) {
        _touchShard(shardKey, cachedShard);
        return _filterElo(cachedShard, minElo: minElo, maxElo: maxElo);
      }
    }
    final pool = (theme == null || theme.isEmpty)
        ? allPuzzles
        : (_byTheme[theme] ?? const <ChessPuzzle>[]);
    return _filterElo(pool, minElo: minElo, maxElo: maxElo);
  }

  /// Queries indexed local SQLite (`chessmind_local.db`) first for instant
  /// low-RAM tablet performance, falling back to lazy `.tsv.gz` theme shards.
  Future<List<ChessPuzzle>> queryAsync({
    String? theme,
    int? minElo,
    int? maxElo,
    Set<String> excludeIds = const {},
    bool randomize = true,
  }) async {
    if (!isLotusTheme(theme)) {
      return _queryAsyncBase(
        theme: theme,
        minElo: minElo,
        maxElo: maxElo,
        excludeIds: excludeIds,
        randomize: randomize,
      );
    }
    // Lotus taxonomy theme: the Lotus shard (13 rating bands) merged with
    // whatever the CC0 pool / SQLite library has under the same tag.
    final lotus = await loadLotusTheme(theme!);
    final lotusPart = _finalizeFallback(
      _filterElo(lotus, minElo: minElo, maxElo: maxElo),
      excludeIds: excludeIds,
      randomize: randomize,
    );
    final base = await _queryAsyncBase(
      theme: theme,
      minElo: minElo,
      maxElo: maxElo,
      excludeIds: excludeIds,
      randomize: randomize,
    );
    final merged = mergePuzzleLists(lotusPart, base);
    if (randomize && merged.length > 1) merged.shuffle(math.Random());
    return merged;
  }

  Future<List<ChessPuzzle>> _queryAsyncBase({
    String? theme,
    int? minElo,
    int? maxElo,
    Set<String> excludeIds = const {},
    bool randomize = true,
  }) async {
    final sqlRows = await LocalChessDb.instance.queryPuzzles(
      theme: theme == null || theme.isEmpty ? null : _normalizeShardTheme(theme),
      minElo: minElo ?? 400,
      maxElo: maxElo ?? 3000,
      limit: 60,
      excludeIds: excludeIds,
      randomize: randomize,
    );
    if (sqlRows.isNotEmpty) {
      return sqlRows.map((p) {
        final primary = _pickPrimaryTheme(p.tags);
        final copy = _copyForPuzzle(primary, p.tags, p.rating);
        return ChessPuzzle(
          id: p.id,
          fen: p.fen,
          movesUci: p.movesUci,
          theme: primary,
          rating: p.rating,
          titleAr: copy.titleAr,
          titleEn: copy.titleEn,
          hintAr: copy.hintAr,
          hintEn: copy.hintEn,
          tags: p.tags,
        );
      }).toList(growable: false);
    }

    if (theme == null || theme.isEmpty) {
      return _finalizeFallback(
        query(minElo: minElo, maxElo: maxElo),
        excludeIds: excludeIds,
        randomize: randomize,
      );
    }

    final shardKey = _normalizeShardTheme(theme);
    final existing = _shardCache[shardKey];
    if (existing != null) {
      _touchShard(shardKey, existing);
      return _finalizeFallback(
        _filterElo(existing, minElo: minElo, maxElo: maxElo),
        excludeIds: excludeIds,
        randomize: randomize,
      );
    }

    final pending = _inFlightShards[shardKey];
    if (pending != null) {
      final shard = await pending;
      return _finalizeFallback(
        _filterElo(shard, minElo: minElo, maxElo: maxElo),
        excludeIds: excludeIds,
        randomize: randomize,
      );
    }

    final future = _loadThemeShard(shardKey, rawTheme: theme);
    _inFlightShards[shardKey] = future;
    try {
      final loaded = await future;
      if (loaded.isNotEmpty) {
        _touchShard(shardKey, loaded);
        return _finalizeFallback(
          _filterElo(loaded, minElo: minElo, maxElo: maxElo),
          excludeIds: excludeIds,
          randomize: randomize,
        );
      }
      return _finalizeFallback(
        query(theme: theme, minElo: minElo, maxElo: maxElo),
        excludeIds: excludeIds,
        randomize: randomize,
      );
    } finally {
      _inFlightShards.remove(shardKey);
    }
  }

  List<ChessPuzzle> _finalizeFallback(
    List<ChessPuzzle> list, {
    required Set<String> excludeIds,
    required bool randomize,
  }) {
    final filtered = excludeIds.isEmpty
        ? List<ChessPuzzle>.from(list)
        : list.where((p) => !excludeIds.contains(p.id)).toList();
    if (randomize && filtered.length > 1) {
      filtered.shuffle(math.Random());
    }
    return filtered;
  }

  void _touchShard(String key, List<ChessPuzzle> list) {
    _shardCache.remove(key);
    _shardCache[key] = list;
    while (_shardCache.length > _maxLruPuzzleShards) {
      _shardCache.remove(_shardCache.keys.first);
    }
  }

  Future<List<ChessPuzzle>> _loadThemeShard(
    String shardKey, {
    required String rawTheme,
  }) async {
    try {
      final data = await rootBundle.load('$_puzzlesShardDir/$shardKey.tsv.gz');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final cc0Shard = await runCompute(() => decodeShardBytes(bytes));
      final curated = _byTheme[rawTheme] ?? const <ChessPuzzle>[];
      final seen = <String>{for (final p in cc0Shard) p.id};
      final merged = <ChessPuzzle>[
        ...curated.where((p) => !seen.contains(p.id) && kChessPuzzles.any((k) => k.id == p.id)),
        ...cc0Shard,
      ];
      return List<ChessPuzzle>.unmodifiable(merged);
    } catch (_) {
      return const <ChessPuzzle>[];
    }
  }
}

/// Decodes a gzipped puzzle TSV shard into a pure list of [ChessPuzzle]s.
List<ChessPuzzle> decodeShardBytes(Uint8List gzBytes) {
  final rawBytes = gzipDecodeBytes(gzBytes);
  final tsv = utf8.decode(rawBytes);
  final out = <ChessPuzzle>[];
  final seenIds = <String>{};

  for (final rawLine in const LineSplitter().convert(tsv)) {
    if (rawLine.isEmpty) continue;
    final parts = rawLine.split('\t');
    if (parts.length < 5) continue;

    final id = parts[0].trim();
    final fen = parts[1].trim();
    final movesStr = parts[2].trim();
    final rating = int.tryParse(parts[3].trim());
    final themesStr = parts[4].trim();
    if (id.isEmpty || fen.isEmpty || movesStr.isEmpty || rating == null) {
      continue;
    }
    if (!seenIds.add(id)) continue;

    final movesUci = movesStr.split(' ');
    if (movesUci.length < 2) continue;

    final tags = themesStr.isEmpty
        ? const <String>[]
        : themesStr.split(' ').where((t) => t.isNotEmpty).toList(growable: false);
    final primaryTheme = _pickPrimaryTheme(tags);
    final copy = _copyForPuzzle(primaryTheme, tags, rating);

    out.add(
      ChessPuzzle(
        id: id,
        fen: fen,
        movesUci: movesUci,
        theme: primaryTheme,
        rating: rating,
        titleAr: copy.titleAr,
        titleEn: copy.titleEn,
        hintAr: copy.hintAr,
        hintEn: copy.hintEn,
        tags: tags,
      ),
    );
  }
  return out;
}

/// Decodes a Lotus taxonomy shard; every puzzle's primary theme is [theme].
List<ChessPuzzle> decodeLotusShardBytes(Uint8List gzBytes, String theme) {
  final base = decodeShardBytes(gzBytes);
  return [
    for (final p in base)
      ChessPuzzle(
        id: p.id,
        fen: p.fen,
        movesUci: p.movesUci,
        theme: theme,
        rating: p.rating,
        titleAr: '${puzzleThemeTitle(theme, true)} · ${p.rating}',
        titleEn: '${puzzleThemeTitle(theme, false)} · ${p.rating}',
        hintAr: kPuzzleThemeById[theme]?.teachAr ?? p.hintAr,
        hintEn: kPuzzleThemeById[theme]?.teachEn ?? p.hintEn,
        tags: p.tags.contains(theme) ? p.tags : <String>[theme, ...p.tags],
      ),
  ];
}

/// Concatenates puzzle lists keeping the first occurrence of every id
/// (dedupe by id; Lotus rows already reuse the id of an identical puzzle).
List<ChessPuzzle> mergePuzzleLists(
  List<ChessPuzzle> first,
  List<ChessPuzzle> second,
) {
  final seen = <String>{};
  return <ChessPuzzle>[
    for (final p in [...first, ...second])
      if (seen.add(p.id)) p,
  ];
}

PuzzlesDatabase _decodeAndBuild(
  Uint8List gzBytes, {
  int? manifestTotalUnique,
  Map<String, int> themeCounts = const <String, int>{},
}) {
  final parsed = decodeShardBytes(gzBytes);
  final seenIds = <String>{for (final p in kChessPuzzles) p.id};
  final merged = <ChessPuzzle>[
    ...kChessPuzzles,
    ...parsed.where((p) => seenIds.add(p.id)),
  ];
  return PuzzlesDatabase.fromPuzzles(
    merged,
    manifestTotalUnique: manifestTotalUnique,
    themeCounts: themeCounts,
  );
}

String _pickPrimaryTheme(List<String> tags) {
  for (final t in tags) {
    if (_kSpecific24Themes.contains(t)) return t;
  }
  if (tags.contains('endgame')) return 'endgame';
  if (tags.contains('opening')) return 'opening';
  for (final t in tags) {
    if (_kThemeCopy.containsKey(t)) return t;
  }
  return tags.isNotEmpty ? tags.first : 'crushing';
}

({String titleAr, String titleEn, String hintAr, String hintEn}) _copyForPuzzle(
  String primaryTheme,
  List<String> tags,
  int rating,
) {
  final catalog = _kThemeCopy.containsKey(primaryTheme)
      ? null
      : kPuzzleThemeById[canonicalPuzzleTheme(primaryTheme) ?? ''];
  final base = _kThemeCopy[primaryTheme] ??
      (catalog != null
          ? (
              titleAr: catalog.titleAr,
              titleEn: catalog.titleEn,
              hintAr: catalog.teachAr,
              hintEn: catalog.teachEn,
            )
          : null) ??
      (
        titleAr: 'لغز تكتيكي',
        titleEn: 'Tactical Puzzle',
        hintAr: 'ابحث عن أقوى نقلة إجبارية في الموقف.',
        hintEn: 'Find the strongest forcing move in the position.',
      );

  var hintAr = base.hintAr;
  var hintEn = base.hintEn;
  if (primaryTheme == 'endgame') {
    if (tags.contains('rookEndgame')) {
      hintAr = 'نهاية أرخاخ — نشّط رخّك واقطع طريق ملك الخصم.';
      hintEn = 'Rook endgame — activate your rook and cut off the enemy king.';
    } else if (tags.contains('pawnEndgame')) {
      hintAr = 'نهاية بيادق — احسب التقابل ومربعات الاختراق بدقة.';
      hintEn = 'Pawn endgame — calculate opposition and breakthrough squares.';
    }
  }

  return (
    titleAr: '${base.titleAr} · $rating',
    titleEn: '${base.titleEn} · $rating',
    hintAr: hintAr,
    hintEn: hintEn,
  );
}

/// Asynchronous provider loading the full 3,430+ curated and CC0 puzzles database.
final puzzlesDatabaseProvider = FutureProvider<PuzzlesDatabase>(
  (ref) => PuzzlesDatabase.loadFromAsset(),
);

/// Lotus shard manifest (per theme and per rating band counts).
class LotusPuzzleManifest {
  const LotusPuzzleManifest({
    required this.source,
    required this.themes,
    required this.bands,
    required this.uniquePuzzles,
  });

  final String source;
  final Map<String, int> themes;
  final Map<String, Map<String, int>> bands;
  final int uniquePuzzles;

  static const empty = LotusPuzzleManifest(
    source: '',
    themes: {},
    bands: {},
    uniquePuzzles: 0,
  );

  factory LotusPuzzleManifest.fromJson(Map<String, dynamic> json) {
    final themes = <String, int>{};
    final rawThemes = json['themes'];
    if (rawThemes is Map) {
      for (final e in rawThemes.entries) {
        themes[e.key.toString()] = (e.value as num).toInt();
      }
    }
    final bands = <String, Map<String, int>>{};
    final rawBands = json['bands'];
    if (rawBands is Map) {
      for (final e in rawBands.entries) {
        final inner = <String, int>{};
        if (e.value is Map) {
          for (final b in (e.value as Map).entries) {
            inner[b.key.toString()] = (b.value as num).toInt();
          }
        }
        bands[e.key.toString()] = inner;
      }
    }
    return LotusPuzzleManifest(
      source: json['source'] as String? ?? '',
      themes: themes,
      bands: bands,
      uniquePuzzles: (json['unique_puzzles'] as num?)?.toInt() ?? 0,
    );
  }

  /// Puzzles of [theme] in a rating bracket id such as `1400_1600`.
  int countInBand(String theme, String bandId) => bands[theme]?[bandId] ?? 0;
}

final lotusPuzzleManifestProvider = FutureProvider<LotusPuzzleManifest>((
  ref,
) async {
  try {
    final raw = await rootBundle.loadString(kLotusManifestAsset);
    return LotusPuzzleManifest.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return LotusPuzzleManifest.empty;
  }
});
