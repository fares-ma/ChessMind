import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../data/puzzles_data.dart';

/// Indexed SQLite local asset store (`assets/data/chessmind_local.db`).
/// Eliminates cold-start `.gz` decompression storms on low-spec tablets:
/// queries 9,821 puzzles, 3,865 ECO openings, 14 chapters / 162 lessons,
/// 60 endgames, and 17 master games on demand in <2ms.
class LocalChessDb {
  LocalChessDb._();

  static final LocalChessDb instance = LocalChessDb._();
  static const int _schemaAssetStamp = 1;

  Database? _db;
  Future<Database?>? _openFuture;

  Future<Database?> open() => _openFuture ??= _doOpen();

  Future<Database?> _doOpen() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS)) {
      return null;
    }
    try {
      final dir = await getApplicationSupportDirectory();
      final dbPath = p.join(dir.path, 'chessmind_local_v$_schemaAssetStamp.db');
      final f = File(dbPath);
      if (!await f.exists() || (await f.length()) < 100000) {
        final data = await rootBundle.load('assets/data/chessmind_local.db');
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        await f.parent.create(recursive: true);
        final tmp = File('$dbPath.tmp');
        await tmp.writeAsBytes(bytes, flush: true);
        await tmp.rename(dbPath);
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
  }) async {
    final db = await open();
    if (db == null) return const [];
    try {
      final List<Map<String, Object?>> rows;
      if (theme != null && theme.isNotEmpty && theme != 'all') {
        rows = await db.rawQuery(
          '''
          SELECT p.id, p.fen, p.rating, p.moves_uci, p.themes
          FROM puzzle_themes pt
          JOIN puzzles p ON p.id = pt.puzzle_id
          WHERE pt.theme = ? AND pt.rating BETWEEN ? AND ?
          ORDER BY pt.rating ASC
          LIMIT ? OFFSET ?
          ''',
          [theme, minElo, maxElo, limit, offset],
        );
      } else {
        rows = await db.rawQuery(
          '''
          SELECT id, fen, rating, moves_uci, themes
          FROM puzzles
          WHERE rating BETWEEN ? AND ?
          ORDER BY rating ASC
          LIMIT ? OFFSET ?
          ''',
          [minElo, maxElo, limit, offset],
        );
      }
      return rows
          .map((r) {
            final moves = (r['moves_uci'] as String? ?? '')
                .split(' ')
                .where((m) => m.isNotEmpty)
                .toList(growable: false);
            final themes = (r['themes'] as String? ?? '')
                .split(RegExp(r'[\s,]+'))
                .where((t) => t.isNotEmpty)
                .toList(growable: false);
            final primary = themes.isNotEmpty ? themes.first : 'tactics';
            return ChessPuzzle(
              id: r['id'] as String? ?? '',
              fen: r['fen'] as String? ?? '',
              movesUci: moves,
              rating: (r['rating'] as num?)?.toInt() ?? 1200,
              theme: primary,
              titleAr: 'لغز تكتيكي',
              titleEn: 'Tactical Puzzle',
              hintAr: 'ابحث عن النقلة الإجبارية الأقوى في الموقف.',
              hintEn: 'Find the strongest forcing move in the position.',
              tags: themes,
            );
          })
          .where((puz) => puz.movesUci.length >= 2)
          .toList(growable: false);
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
