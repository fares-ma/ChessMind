import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../data/puzzles_data.dart';

/// Indexed SQLite local asset store (`assets/data/chessmind_local.db.gz`).
/// Decompressed once into ApplicationSupportDirectory on first install (saving
/// 3.3 MB in APK & Web bundle), then opened natively in <2ms on every subsequent run.
class LocalChessDb {
  LocalChessDb._();

  static final LocalChessDb instance = LocalChessDb._();
  static const int _schemaAssetStamp = 3;

  static const Map<String, ({String ar, String en, String hintAr, String hintEn})>
      _themeMeta = {
    'mateIn1': (
      ar: 'كش مات في نقلة واحدة',
      en: 'Checkmate in 1',
      hintAr: 'ابحث عن الضربة القاضية التي تنهي الدور فوراً.',
      hintEn: 'Find the immediate checkmating move.',
    ),
    'mateIn2': (
      ar: 'كش مات في نقلتين',
      en: 'Checkmate in 2',
      hintAr: 'ابدأ بكش أو تضحية إجبارية تمهد للمات في النقلة التالية.',
      hintEn: 'Force the king with a check or sacrifice to mate next move.',
    ),
    'mateIn3': (
      ar: 'كش مات في 3 نقلات',
      en: 'Checkmate in 3',
      hintAr: 'احسب التسلسل الإجباري بالكامل حتى كش مات.',
      hintEn: 'Calculate the forcing sequence all the way to checkmate.',
    ),
    'fork': (
      ar: 'شوكة تكتيكية',
      en: 'Tactical Fork',
      hintAr: 'ابحث عن نقلة تهاجم هدفين ثمينين في وقت واحد.',
      hintEn: 'Look for a move attacking two valuable targets at once.',
    ),
    'pin': (
      ar: 'تكتيك التثبيت',
      en: 'Tactical Pin',
      hintAr: 'استغل القطعة المثبتة على الملك أو قطعة أثمن خلفها.',
      hintEn: 'Exploit a piece pinned to the king or a higher-value piece.',
    ),
    'skewer': (
      ar: 'تكتيك السيخ',
      en: 'Skewer Tactic',
      hintAr: 'هاجم قطعة ثمينة لإجبارها على الابتعاد وخطف ما خلفها.',
      hintEn: 'Attack a high-value piece to win the piece behind it.',
    ),
    'discoveredAttack': (
      ar: 'الهجوم المكشوف',
      en: 'Discovered Attack',
      hintAr: 'حرّك القطعة الأمامية بتهديد لتكشف هجوم قطعة خلفها.',
      hintEn: 'Move the blocking piece with tempo to unleash a hidden attacker.',
    ),
    'sacrifice': (
      ar: 'تضحية تكتيكية',
      en: 'Tactical Sacrifice',
      hintAr: 'ضحِّ بمادة لفتح الخطوط أو كسب هجوم حاسم.',
      hintEn: 'Sacrifice material to break open lines or win decisively.',
    ),
    'deflection': (
      ar: 'تشتيت المدافع',
      en: 'Deflection',
      hintAr: 'أبعد القطعة المدافعة عن واجبها الأساسي.',
      hintEn: 'Lure the key defender away from what it protects.',
    ),
    'backRankMate': (
      ar: 'مات الصف الأخير',
      en: 'Back-Rank Mate',
      hintAr: 'استغل احتباس الملك خلف بيادقه في الصف الأخير.',
      hintEn: 'Exploit the king trapped behind its own pawns on the back rank.',
    ),
    'hangingPiece': (
      ar: 'قطعة غير محمية',
      en: 'Hanging Piece',
      hintAr: 'التقط القطعة غير المحمية أو المهاجَمة بأكثر من عدد مدافعيها.',
      hintEn: 'Capture the undefended or insufficiently defended piece.',
    ),
    'endgame': (
      ar: 'تكتيك النهايات',
      en: 'Endgame Tactic',
      hintAr: 'فعّل الملك واحسب سباق الترقية بدقة.',
      hintEn: 'Activate your king and calculate the promotion race accurately.',
    ),
  };

  Database? _db;
  Future<Database?>? _openFuture;

  Future<Database?> open() {
    final existing = _openFuture;
    if (existing != null) return existing;
    final future = _doOpen();
    _openFuture = future;
    future.then((db) {
      if (db == null && identical(_openFuture, future)) {
        _openFuture = null;
      }
    }, onError: (_) {
      if (identical(_openFuture, future)) {
        _openFuture = null;
      }
    });
    return future;
  }

  Future<Database?> _doOpen() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS)) {
      return null;
    }
    try {
      final dir = await getApplicationSupportDirectory();
      final currentName = 'chessmind_local_v$_schemaAssetStamp.db';
      final dbPath = p.join(dir.path, currentName);
      final f = File(dbPath);
      if (!await f.exists() || (await f.length()) < 100000) {
        try {
          if (await dir.exists()) {
            await for (final entity in dir.list()) {
              if (entity is File) {
                final name = p.basename(entity.path);
                if (name.startsWith('chessmind_local') &&
                    name.endsWith('.db') &&
                    name != currentName) {
                  await entity.delete();
                }
              }
            }
          }
        } catch (_) {}
        final data = await rootBundle.load('assets/data/chessmind_local.db.gz');
        final gzBytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        final rawBytes = await Isolate.run(() => gzip.decode(gzBytes));
        await f.parent.create(recursive: true);
        final tmp = File('$dbPath.tmp');
        try {
          await tmp.writeAsBytes(rawBytes, flush: true);
          if (await f.exists()) {
            await f.delete();
          }
          await tmp.rename(dbPath);
        } catch (_) {
          try {
            if (await tmp.exists()) await tmp.delete();
          } catch (_) {}
          rethrow;
        }
      }
      _db = await openDatabase(dbPath, readOnly: true);
      return _db;
    } catch (_) {
      return null;
    }
  }

  /// Instant indexed puzzle query by optional [theme] and Elo range.
  Future<List<ChessPuzzle>> queryPuzzles({
    String? theme,
    int minElo = 400,
    int maxElo = 3000,
    int limit = 25,
    int offset = 0,
    Set<String> excludeIds = const {},
    bool randomize = true,
  }) async {
    final db = await open();
    if (db == null) return const [];
    try {
      final hasTheme = theme != null && theme.isNotEmpty && theme != 'all';
      final orderClause = randomize
          ? 'RANDOM()'
          : (hasTheme ? 'pt.rating ASC' : 'rating ASC');
      final fetchLimit =
          excludeIds.isEmpty ? limit : (limit * 3).clamp(limit, 250);
      final List<Map<String, Object?>> rows;
      if (hasTheme) {
        rows = await db.rawQuery(
          '''
          SELECT p.id, p.fen, p.rating, p.moves_uci, p.themes
          FROM puzzle_themes pt
          JOIN puzzles p ON p.id = pt.puzzle_id
          WHERE pt.theme = ? AND pt.rating BETWEEN ? AND ?
          ORDER BY $orderClause
          LIMIT ? OFFSET ?
          ''',
          [theme, minElo, maxElo, fetchLimit, offset],
        );
      } else {
        rows = await db.rawQuery(
          '''
          SELECT id, fen, rating, moves_uci, themes
          FROM puzzles
          WHERE rating BETWEEN ? AND ?
          ORDER BY $orderClause
          LIMIT ? OFFSET ?
          ''',
          [minElo, maxElo, fetchLimit, offset],
        );
      }
      final allMapped = rows
          .map((r) {
            final moves = (r['moves_uci'] as String? ?? '')
                .split(' ')
                .where((m) => m.isNotEmpty)
                .toList(growable: false);
            final themes = (r['themes'] as String? ?? '')
                .split(RegExp(r'[\s,]+'))
                .where((t) => t.isNotEmpty)
                .toList(growable: false);
            final primary = (hasTheme && themes.contains(theme))
                ? theme
                : (themes.isNotEmpty ? themes.first : 'tactics');
            final ratingVal = (r['rating'] as num?)?.toInt() ?? 1200;
            final meta = _themeMeta[primary];
            return ChessPuzzle(
              id: r['id'] as String? ?? '',
              fen: r['fen'] as String? ?? '',
              movesUci: moves,
              rating: ratingVal,
              theme: primary,
              titleAr: meta != null ? '${meta.ar} · $ratingVal' : 'لغز تكتيكي · $ratingVal',
              titleEn: meta != null ? '${meta.en} · $ratingVal' : 'Tactical Puzzle · $ratingVal',
              hintAr: meta?.hintAr ?? 'ابحث عن النقلة الإجبارية الأقوى في الموقف.',
              hintEn: meta?.hintEn ?? 'Find the strongest forcing move in the position.',
              tags: themes,
            );
          })
          .where((puz) => puz.movesUci.length >= 2)
          .toList(growable: false);
      if (excludeIds.isEmpty) return allMapped;
      final fresh = allMapped
          .where((p) => !excludeIds.contains(p.id))
          .take(limit)
          .toList(growable: false);
      return fresh.isNotEmpty
          ? fresh
          : allMapped.take(limit).toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Instant O(log n) lookup of ECO opening metadata & stats by 4-field FEN.
  Future<Map<String, dynamic>?> lookupOpeningByFen(String fen) async {
    final db = await open();
    if (db == null) return null;
    try {
      final parts = fen.trim().split(RegExp(r'\s+'));
      final fen4 = parts.length >= 4
          ? '${parts[0]} ${parts[1]} ${parts[2]} ${parts[3]}'
          : fen.trim();
      final rows = await db.rawQuery(
        'SELECT eco, name_en, name_ar, moves_uci, white_wins, draws, black_wins, total_games, top_moves_json '
        'FROM eco_openings WHERE fen_key = ? LIMIT 1',
        [fen4],
      );
      if (rows.isEmpty) return null;
      return Map<String, dynamic>.from(rows.first);
    } catch (_) {
      return null;
    }
  }

  /// Fast SQLite search across 3,865 ECO openings by ECO code, EN or AR name.
  Future<List<Map<String, dynamic>>> searchOpenings(
    String query, {
    int limit = 40,
  }) async {
    final db = await open();
    if (db == null) return const [];
    try {
      final q = query.trim();
      final List<Map<String, Object?>> rows;
      if (q.isEmpty) {
        rows = await db.rawQuery(
          'SELECT eco, name_en, name_ar, moves_uci, fen_key, white_wins, draws, black_wins, total_games '
          'FROM eco_openings ORDER BY total_games DESC LIMIT ?',
          [limit],
        );
      } else {
        final like = '%$q%';
        rows = await db.rawQuery(
          'SELECT eco, name_en, name_ar, moves_uci, fen_key, white_wins, draws, black_wins, total_games '
          'FROM eco_openings '
          'WHERE eco LIKE ? OR name_en LIKE ? OR name_ar LIKE ? '
          'ORDER BY total_games DESC LIMIT ?',
          [like, like, like, limit],
        );
      }
      return rows.map((r) => Map<String, dynamic>.from(r)).toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Instant chapter list without decoding any lesson snippets into RAM.
  Future<List<Map<String, dynamic>>> loadChapterSummaries() async {
    final db = await open();
    if (db == null) return const [];
    try {
      final rows = await db.rawQuery(
        'SELECT chapter_id, ord, title_en, title_ar, category, sections_json '
        'FROM course_chapters ORDER BY ord ASC',
      );
      return rows
          .map((r) => {
                'chapter_id': r['chapter_id'] as String,
                'ord': (r['ord'] as num).toInt(),
                'title_en': r['title_en'] as String,
                'title_ar': r['title_ar'] as String,
                'category': r['category'] as String,
                'sections': jsonDecode(r['sections_json'] as String),
              })
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// On-demand single-lesson snippet loader (~3 KB instead of 5,297 snippets in RAM).
  Future<List<Map<String, dynamic>>> loadLessonSnippets(String lessonId) async {
    final db = await open();
    if (db == null) return const [];
    try {
      final rows = await db.rawQuery(
        'SELECT snippets_json FROM course_lessons WHERE lesson_id = ? LIMIT 1',
        [lessonId],
      );
      if (rows.isEmpty) return const [];
      final decoded = jsonDecode(rows.first['snippets_json'] as String);
      if (decoded is List) {
        return decoded.whereType<Map<String, dynamic>>().toList(growable: false);
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  /// Instant O(log n) lookup of Opening Explorer candidate moves by 4-field FEN.
  Future<Map<String, dynamic>?> lookupOpeningBookByFen(String fen) async {
    final db = await open();
    if (db == null) return null;
    try {
      final parts = fen.trim().split(RegExp(r'\s+'));
      final fen4 = parts.length >= 4
          ? '${parts[0]} ${parts[1]} ${parts[2]} ${parts[3]}'
          : fen.trim();
      final rows = await db.rawQuery(
        'SELECT prefix_uci, white_wins, draws, black_wins, total_games, top_moves_json '
        'FROM opening_book WHERE fen_key = ? LIMIT 1',
        [fen4],
      );
      if (rows.isEmpty) return null;
      return Map<String, dynamic>.from(rows.first);
    } catch (_) {
      return null;
    }
  }

  /// Deterministic offline Daily Puzzle selected from the local 150k+ SQLite library.
  Future<ChessPuzzle?> dailyOfflinePuzzleForDate(DateTime dateUtc) async {
    final count = await totalPuzzlesCount();
    if (count <= 0) return null;
    final daySeed =
        dateUtc.year * 10000 + dateUtc.month * 100 + dateUtc.day;
    final offset = (daySeed * 7919) % count;
    final items = await queryPuzzles(
      minElo: 1100,
      maxElo: 2100,
      limit: 1,
      offset: offset % (count > 500 ? 500 : count),
      randomize: false,
    );
    if (items.isNotEmpty) return items.first;
    final anyItems = await queryPuzzles(
      limit: 1,
      offset: offset % count,
      randomize: false,
    );
    return anyItems.isNotEmpty ? anyItems.first : null;
  }

  Future<int> totalPuzzlesCount() async {
    final db = await open();
    if (db == null) return 0;
    try {
      final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM puzzles');
      return (rows.first['c'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
    _openFuture = null;
  }
}
