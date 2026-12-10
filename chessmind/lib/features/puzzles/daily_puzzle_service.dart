import 'dart:convert';

import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/network/chessmind_api_client.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/local_chess_db.dart';
import '../../data/puzzles_data.dart';

const Map<String, ({String titleAr, String titleEn, String hintAr, String hintEn})>
    _kDailyThemeCopy =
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

/// Resolved daily puzzle along with source metadata.
class DailyPuzzleBundle {
  const DailyPuzzleBundle({
    required this.puzzle,
    required this.isLive,
    required this.gameId,
    required this.whitePlayer,
    required this.blackPlayer,
  });

  final ChessPuzzle puzzle;
  final bool isLive;
  final String gameId;
  final String whitePlayer;
  final String blackPlayer;
}

typedef _ReplayedPly = ({
  String fenBefore,
  String uci,
  Position posAfter,
});

/// Fetches and verifies the Lichess Daily Puzzle (`/api/puzzle/daily`) with
/// per-day memory caching and `dartchess` legality verification.
class LichessDailyPuzzleService {
  static const Duration _timeout = Duration(seconds: 8);
  static const String _userAgent = 'ChessMind/4.0';

  String? _cachedDayKey;
  DailyPuzzleBundle? _cachedBundle;

  /// Parses and verifies a Lichess `/api/puzzle/daily` JSON payload.
  ///
  /// Replays `game.pgn` using `dartchess` and self-checks `initialPly` (both
  /// 0-indexed and 1-indexed conventions) so `[setupMove, ...solution]` are
  /// guaranteed 100% legal from `puzzle.fen`.
  static DailyPuzzleBundle? parseDailyPuzzleJson(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;

      final game = decoded['game'];
      final puzzle = decoded['puzzle'];
      if (game is! Map<String, dynamic> || puzzle is! Map<String, dynamic>) {
        return null;
      }

      final gameId = (game['id'] as String? ?? '').trim();
      final pgn = (game['pgn'] as String? ?? '').trim();
      final puzzleId = (puzzle['id'] as String? ?? '').trim();
      final initialPly = (puzzle['initialPly'] as num?)?.toInt();
      final rating = (puzzle['rating'] as num?)?.toInt() ?? 1500;

      final rawSolution = puzzle['solution'];
      if (pgn.isEmpty ||
          puzzleId.isEmpty ||
          initialPly == null ||
          rawSolution is! List<dynamic> ||
          rawSolution.isEmpty) {
        return null;
      }

      final solution = rawSolution
          .whereType<String>()
          .map((m) => m.trim())
          .where((m) => m.isNotEmpty)
          .toList(growable: false);
      if (solution.isEmpty) return null;

      final themes = (puzzle['themes'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<String>()
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList(growable: false);

      final plies = _replayGamePgn(pgn);
      if (plies.isEmpty) return null;

      final candidates = <int>[
        initialPly,
        initialPly - 1,
        plies.length - 1,
      ];
      final seenCandidates = <int>{};
      ({String fen, List<String> movesUci})? verified;

      for (final idx in candidates) {
        if (!seenCandidates.add(idx)) continue;
        if (idx < 0 || idx >= plies.length) continue;
        verified = _verifyCandidate(plies[idx], solution);
        if (verified != null) break;
      }
      if (verified == null) return null;

      final players = game['players'] as List<dynamic>? ?? const <dynamic>[];
      final whitePlayer = _extractPlayerName(players, 'white', 'White');
      final blackPlayer = _extractPlayerName(players, 'black', 'Black');

      final primaryTheme = _pickPrimaryTheme(themes);
      final copy = _copyForTheme(primaryTheme, rating);

      return DailyPuzzleBundle(
        puzzle: ChessPuzzle(
          id: puzzleId,
          fen: verified.fen,
          movesUci: verified.movesUci,
          theme: primaryTheme,
          rating: rating,
          titleAr: copy.titleAr,
          titleEn: copy.titleEn,
          hintAr: copy.hintAr,
          hintEn: copy.hintEn,
          tags: themes,
        ),
        isLive: true,
        gameId: gameId.isNotEmpty ? gameId : puzzleId,
        whitePlayer: whitePlayer,
        blackPlayer: blackPlayer,
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetches today's live Lichess daily puzzle, returning `null` if offline or
  /// if any network/parse error occurs.
  Future<DailyPuzzleBundle?> fetchLiveDaily() async {
    final now = DateTime.now();
    final dayKey = '${now.year}-${now.month}-${now.day}';
    if (_cachedDayKey == dayKey && _cachedBundle != null) {
      return _cachedBundle;
    }

    final uri = Uri.parse('https://lichess.org/api/puzzle/daily');
    try {
      final res = await http
          .get(
            uri,
            headers: const {
              'User-Agent': _userAgent,
              'Accept': 'application/json',
            },
          )
          .timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return null;
      }

      final bundle = parseDailyPuzzleJson(res.body);
      if (bundle != null) {
        _cachedDayKey = dayKey;
        _cachedBundle = bundle;
      }
      return bundle;
    } catch (_) {
      return null;
    }
  }

  static List<_ReplayedPly> _replayGamePgn(String pgn) {
    final pgnGame = PgnGame.parsePgn(pgn);
    Position pos = PgnGame.startingPosition(pgnGame.headers);
    final plies = <_ReplayedPly>[];

    for (final node in pgnGame.moves.mainline()) {
      final move = pos.parseSan(node.san);
      if (move == null) break;
      final norm = move is NormalMove ? pos.normalizeMove(move) : move;
      final fenBefore = pos.fen;
      final nextPos = pos.playUnchecked(norm);
      plies.add((fenBefore: fenBefore, uci: norm.uci, posAfter: nextPos));
      pos = nextPos;
    }
    if (plies.isNotEmpty) return plies;

    // Fallback: raw space-separated SAN movetext.
    Position fallbackPos = Chess.initial;
    for (final rawToken in pgn.split(RegExp(r'\s+'))) {
      final token = rawToken.trim();
      if (token.isEmpty) continue;
      if (RegExp(r'^\d+\.+$').hasMatch(token)) continue;
      if (token == '1-0' ||
          token == '0-1' ||
          token == '1/2-1/2' ||
          token == '*') {
        continue;
      }
      final cleanSan = token.replaceFirst(RegExp(r'^\d+\.+'), '');
      if (cleanSan.isEmpty) continue;
      final move = fallbackPos.parseSan(cleanSan);
      if (move == null) break;
      final norm = move is NormalMove ? fallbackPos.normalizeMove(move) : move;
      final fenBefore = fallbackPos.fen;
      final nextPos = fallbackPos.playUnchecked(norm);
      plies.add((fenBefore: fenBefore, uci: norm.uci, posAfter: nextPos));
      fallbackPos = nextPos;
    }

    return plies;
  }

  static ({String fen, List<String> movesUci})? _verifyCandidate(
    _ReplayedPly setup,
    List<String> solution,
  ) {
    Position pos = setup.posAfter;
    final verifiedMoves = <String>[setup.uci];

    for (final rawUci in solution) {
      final parsed = Move.parse(rawUci);
      if (parsed == null) return null;
      final norm = parsed is NormalMove ? pos.normalizeMove(parsed) : parsed;
      if (!pos.isLegal(norm)) return null;
      verifiedMoves.add(norm.uci);
      pos = pos.playUnchecked(norm);
    }

    return (
      fen: setup.fenBefore,
      movesUci: List<String>.unmodifiable(verifiedMoves),
    );
  }

  static bool isValidPuzzleSequence(String fen, List<String> movesUci) {
    if (movesUci.length < 2) return false;
    try {
      Position pos = Chess.fromSetup(Setup.parseFen(fen));
      for (final raw in movesUci) {
        final parsed = Move.parse(raw.trim());
        if (parsed == null) return false;
        final norm = parsed is NormalMove ? pos.normalizeMove(parsed) : parsed;
        if (!pos.isLegal(norm)) return false;
        pos = pos.playUnchecked(norm);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static String _extractPlayerName(
    List<dynamic> players,
    String color,
    String fallback,
  ) {
    for (final item in players) {
      if (item is! Map<String, dynamic>) continue;
      if ((item['color'] as String? ?? '').toLowerCase() != color) continue;
      final name = (item['name'] as String? ?? '').trim();
      if (name.isNotEmpty) return name;
      final userId = (item['userId'] as String? ?? '').trim();
      if (userId.isNotEmpty) return userId;
    }
    return fallback;
  }

  static String _pickPrimaryTheme(List<String> tags) {
    for (final tag in tags) {
      if (tag != 'endgame' &&
          tag != 'opening' &&
          _kDailyThemeCopy.containsKey(tag) &&
          tag != 'crushing' &&
          tag != 'advantage') {
        return tag;
      }
    }
    if (tags.contains('endgame')) return 'endgame';
    if (tags.contains('opening')) return 'opening';
    for (final tag in tags) {
      if (_kDailyThemeCopy.containsKey(tag)) return tag;
    }
    return tags.isNotEmpty ? tags.first : 'crushing';
  }

  static ({String titleAr, String titleEn, String hintAr, String hintEn})
      _copyForTheme(String theme, int rating) {
    final base = _kDailyThemeCopy[theme] ??
        (
          titleAr: 'لغز اليوم التكتيكي',
          titleEn: 'Daily Tactical Puzzle',
          hintAr: 'ابحث عن أقوى نقلة إجبارية في الموقف.',
          hintEn: 'Find the strongest forcing move in the position.',
        );
    return (
      titleAr: '${base.titleAr} · $rating',
      titleEn: '${base.titleEn} · $rating',
      hintAr: base.hintAr,
      hintEn: base.hintEn,
    );
  }
}

/// Provider for [LichessDailyPuzzleService].
final dailyPuzzleServiceProvider = Provider<LichessDailyPuzzleService>(
  (ref) => LichessDailyPuzzleService(),
);

/// Loads today's puzzle:
/// 1) Optional custom server `/v1/puzzles/daily` only if `useCloudServer` is enabled.
/// 2) Direct Lichess public `/api/puzzle/daily` when online.
/// 3) Deterministic offline Daily Puzzle from our 181,309-puzzle local SQLite database.
final dailyPuzzleProvider = FutureProvider<DailyPuzzleBundle>((ref) async {
  final useCloud = ref.read(settingsProvider).useCloudServer;
  if (useCloud) {
    final apiClient = ref.read(chessMindApiClientProvider);
    if (apiClient.isConfigured) {
      final serverRes = await apiClient.getDailyPuzzle();
      if (serverRes.success &&
          serverRes.data != null &&
          LichessDailyPuzzleService.isValidPuzzleSequence(
            serverRes.data!.fen,
            serverRes.data!.movesUci,
          )) {
        final item = serverRes.data!;
        final primary = item.themes.isNotEmpty ? item.themes.first : 'crushing';
        final copy = LichessDailyPuzzleService._copyForTheme(
          primary,
          item.rating,
        );
        return DailyPuzzleBundle(
          puzzle: ChessPuzzle(
            id: item.id,
            fen: item.fen,
            movesUci: item.movesUci,
            theme: primary,
            rating: item.rating,
            titleAr: copy.titleAr,
            titleEn: copy.titleEn,
            hintAr: copy.hintAr,
            hintEn: copy.hintEn,
            tags: item.themes,
          ),
          isLive: true,
          gameId: item.id,
          whitePlayer: 'White',
          blackPlayer: 'Black',
        );
      }
    }
  }

  final service = ref.read(dailyPuzzleServiceProvider);
  final live = await service.fetchLiveDaily();
  if (live != null) return live;

  final localDaily = await LocalChessDb.instance.dailyOfflinePuzzleForDate(
    DateTime.now().toUtc(),
  );
  final fallbackPuzzle =
      localDaily ?? kChessPuzzles[DateTime.now().day % kChessPuzzles.length];
  return DailyPuzzleBundle(
    puzzle: fallbackPuzzle,
    isLive: false,
    gameId: fallbackPuzzle.id,
    whitePlayer: 'White',
    blackPlayer: 'Black',
  );
});
