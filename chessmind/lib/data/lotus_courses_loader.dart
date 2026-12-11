import 'dart:convert';
import '../core/platform/platform_compat.dart';

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/storage/local_chess_db.dart';
import '../core/theme/app_theme.dart';

enum LotusSnippetType {
  lesson,
  keyPosition,
  playableExercise,
  puzzle,
  moveToPlay,
  moveToSquare,
  moveFourTimes;

  static LotusSnippetType fromWire(String? raw) {
    switch ((raw ?? '').trim()) {
      case 'key_position':
        return LotusSnippetType.keyPosition;
      case 'playable_exercise':
        return LotusSnippetType.playableExercise;
      case 'puzzle':
        return LotusSnippetType.puzzle;
      case 'move_to_play':
        return LotusSnippetType.moveToPlay;
      case 'move_to_square':
        return LotusSnippetType.moveToSquare;
      case 'move_four_times':
        return LotusSnippetType.moveFourTimes;
      default:
        return LotusSnippetType.lesson;
    }
  }
}

class LotusCourseQuiz {
  const LotusCourseQuiz({
    required this.optionsEn,
    required this.optionsAr,
    required this.correctOptionIndex,
  });

  final List<String> optionsEn;
  final List<String> optionsAr;
  final int correctOptionIndex;

  List<String> options(bool isArabic) =>
      isArabic && optionsAr.length == optionsEn.length
          ? optionsAr
          : optionsEn;
}

class LotusCourseSnippet {
  const LotusCourseSnippet({
    required this.type,
    required this.fen,
    required this.commentEn,
    required this.commentAr,
    required this.movesUci,
    required this.arrows,
    required this.circles,
    this.quiz,
  });

  final LotusSnippetType type;
  final String fen;
  final String commentEn;
  final String commentAr;
  final List<String> movesUci;
  final Map<String, String> arrows;
  final Map<String, String> circles;
  final LotusCourseQuiz? quiz;

  String comment(bool isArabic) =>
      isArabic && commentAr.trim().isNotEmpty ? commentAr : commentEn;

  bool get isInteractive {
    switch (type) {
      case LotusSnippetType.lesson:
        return quiz != null;
      case LotusSnippetType.keyPosition:
        return movesUci.isNotEmpty;
      case LotusSnippetType.playableExercise:
        return true;
      case LotusSnippetType.puzzle:
        return movesUci.isNotEmpty;
      case LotusSnippetType.moveToPlay:
        return movesUci.isNotEmpty || arrows.isNotEmpty;
      case LotusSnippetType.moveToSquare:
        return circles.isNotEmpty || movesUci.isNotEmpty;
      case LotusSnippetType.moveFourTimes:
        return true;
    }
  }
}

class LotusCourseLesson {
  const LotusCourseLesson({
    required this.id,
    required this.chapterId,
    required this.sectionTitle,
    required this.name,
    required this.titleEn,
    required this.titleAr,
    required this.xpReward,
    required this.snippets,
  });

  final String id;
  final String chapterId;
  final String sectionTitle;
  final String name;
  final String titleEn;
  final String titleAr;
  final int xpReward;
  final List<LotusCourseSnippet> snippets;

  String title(bool isArabic) =>
      isArabic && titleAr.trim().isNotEmpty ? titleAr : titleEn;
}

class LotusCourseSection {
  const LotusCourseSection({
    required this.sectionTitle,
    required this.displayTitleEn,
    required this.displayTitleAr,
    required this.introductionEn,
    required this.introductionAr,
    required this.lessons,
  });

  final String sectionTitle;
  final String displayTitleEn;
  final String displayTitleAr;
  final String introductionEn;
  final String introductionAr;
  final List<LotusCourseLesson> lessons;

  String title(bool isArabic) =>
      isArabic && displayTitleAr.trim().isNotEmpty
          ? displayTitleAr
          : displayTitleEn;

  String introduction(bool isArabic) =>
      isArabic && introductionAr.trim().isNotEmpty
          ? introductionAr
          : introductionEn;
}

class LotusCourseChapter {
  const LotusCourseChapter({
    required this.chapterId,
    required this.order,
    required this.titleEn,
    required this.titleAr,
    required this.sections,
  });

  final String chapterId;
  final int order;
  final String titleEn;
  final String titleAr;
  final List<LotusCourseSection> sections;

  String title(bool isArabic) =>
      isArabic && titleAr.trim().isNotEmpty ? titleAr : titleEn;

  List<LotusCourseLesson> get allLessons =>
      [for (final s in sections) ...s.lessons];
}

class LotusCoursesDatabase {
  const LotusCoursesDatabase({
    required this.chapters,
    required this.arabicDictionary,
  });

  final List<LotusCourseChapter> chapters;
  final Map<String, String> arabicDictionary;

  int get totalChapters => chapters.length;
  int get totalSections =>
      chapters.fold(0, (sum, c) => sum + c.sections.length);
  int get totalLessons =>
      chapters.fold(0, (sum, c) => sum + c.allLessons.length);
  int get totalSnippets => chapters.fold(
        0,
        (sum, c) =>
            sum + c.allLessons.fold(0, (s2, l) => s2 + l.snippets.length),
      );
  int get totalQuizzes => chapters.fold(
        0,
        (sum, c) =>
            sum +
            c.allLessons.fold(
              0,
              (s2, l) =>
                  s2 + l.snippets.where((sn) => sn.quiz != null).length,
            ),
      );

  static const Map<String, ({String en, String ar})> _chapterTitles = {
    'beginner_1': (en: 'Chapter 1: Piece Mastery', ar: 'الفصل 1: إتقان حركة القطع'),
    'beginner_2': (en: 'Chapter 2: Checkmate & Endings', ar: 'الفصل 2: كش مات ونهاية المباراة'),
    'beginner_4': (en: 'Chapter 3: Material & Captures', ar: 'الفصل 3: المادة والتكسير'),
    'beginner_5': (en: 'Chapter 4: Special Moves & Checkmates', ar: 'الفصل 4: النقلات الخاصة وأنماط المات'),
    'beginner_6': (en: 'Chapter 5: Opening Principles', ar: 'الفصل 5: مبادئ الافتتاحية'),
    'beginner_7': (en: 'Chapter 6: Tactical Motifs I', ar: 'الفصل 6: الأنماط التكتيكية I'),
    'beginner_8': (en: 'Chapter 7: Tactical Motifs II', ar: 'الفصل 7: الأنماط التكتيكية II'),
    'endgame_1': (en: 'Chapter 8: Basic Checkmates', ar: 'الفصل 8: كش مات بالرخ والوزير'),
    'endgame_2': (en: 'Chapter 9: Stopping Passed Pawns', ar: 'الفصل 9: إيقاف ترقية البيادق'),
    'endgame_3': (en: 'Chapter 10: Edge Pawns & Opposition', ar: 'الفصل 10: بيادق الأطراف والتقابل'),
    'endgame_4': (en: 'Chapter 11: Deflection & Breakthrough', ar: 'الفصل 11: الإبعاد واختراق البيادق'),
    'endgame_5': (en: 'Chapter 12: Lone Pawn Promotion', ar: 'الفصل 12: ترقية البيدق الوحيد'),
    'endgame_6': (en: 'Chapter 13: Minor Piece Endgames', ar: 'الفصل 13: نهايات الفيل والحصان'),
    'endgame_7': (en: 'Chapter 14: Rook & Pawn Mastery', ar: 'الفصل 14: استراتيجيات الرخ والبيدق'),
  };

  /// Lazy SQLite-backed loader for mobile/desktop with automatic Web & test fallback.
  static Future<LotusCoursesDatabase> loadLazy() async {
    if (!kIsWeb && !isFlutterTestEnv && (isAndroidPlatform || isIosPlatform)) {
      try {
        final rows = await LocalChessDb.instance.loadChapterSummaries();
        if (rows.isNotEmpty) {
          final chapters = <LotusCourseChapter>[];
          for (final r in rows) {
            final chId = r['chapter_id'] as String? ?? 'chapter_${chapters.length + 1}';
            final ord = (r['ord'] as num?)?.toInt() ?? (chapters.length + 1);
            final titleEn = r['title_en'] as String? ?? chId;
            final titleAr = r['title_ar'] as String? ?? titleEn;
            final rawSections = r['sections'] as List<dynamic>? ?? const [];
            final sections = <LotusCourseSection>[];
            for (final sec in rawSections) {
              if (sec is! Map<String, dynamic>) continue;
              final secTitle = (sec['section_title'] as String? ?? '').trim();
              final dispEn = (sec['display_title'] as String? ?? secTitle).trim();
              final dispAr = (sec['display_title_ar'] as String? ?? dispEn).trim();
              final introEn = (sec['introduction'] as String? ?? '').trim();
              final introAr = (sec['introduction_ar'] as String? ?? introEn).trim();
              final rawLessons = sec['lessons'] as List<dynamic>? ?? const [];
              final lessons = <LotusCourseLesson>[];
              for (final l in rawLessons) {
                if (l is! Map<String, dynamic>) continue;
                final lid = (l['id'] as String? ?? '').trim();
                if (lid.isEmpty) continue;
                lessons.add(
                  LotusCourseLesson(
                    id: lid,
                    chapterId: chId,
                    sectionTitle: secTitle,
                    name: (l['name'] as String? ?? lid).trim(),
                    titleEn: (l['title_en'] as String? ?? lid).trim(),
                    titleAr: (l['title_ar'] as String? ?? l['title_en'] as String? ?? lid).trim(),
                    xpReward: (l['xp'] as num?)?.toInt() ?? 20,
                    snippets: const [],
                  ),
                );
              }
              sections.add(
                LotusCourseSection(
                  sectionTitle: secTitle,
                  displayTitleEn: dispEn,
                  displayTitleAr: dispAr,
                  introductionEn: introEn,
                  introductionAr: introAr,
                  lessons: lessons,
                ),
              );
            }
            chapters.add(
              LotusCourseChapter(
                chapterId: chId,
                order: ord,
                titleEn: titleEn,
                titleAr: titleAr,
                sections: sections,
              ),
            );
          }
          if (chapters.isNotEmpty) {
            return LotusCoursesDatabase(
              chapters: chapters,
              arabicDictionary: const {},
            );
          }
        }
      } catch (_) {}
    }
    return loadFromAssets();
  }

  /// Resolves snippets lazily from SQLite when [lesson.snippets] is empty.
  static Future<List<LotusCourseSnippet>> resolveLessonSnippets(
    LotusCourseLesson lesson,
  ) async {
    if (lesson.snippets.isNotEmpty) return lesson.snippets;
    try {
      final raw = await LocalChessDb.instance.loadLessonSnippets(lesson.id);
      if (raw.isNotEmpty) {
        return raw
            .map((m) => _parseSnippet(m, const {}))
            .toList(growable: false);
      }
    } catch (_) {}
    final full = await loadWithExtras();
    for (final ch in full.chapters) {
      for (final l in ch.allLessons) {
        if (l.id == lesson.id && l.snippets.isNotEmpty) {
          return l.snippets;
        }
      }
    }
    return const [];
  }

  static Future<LotusCoursesDatabase> loadFromAssets() async {
    Uint8List? arGzBytes;
    Uint8List? coursesGzBytes;
    try {
      final arData = await rootBundle
          .load('assets/data/arabic_course_translations.json.gz');
      arGzBytes = arData.buffer.asUint8List(
        arData.offsetInBytes,
        arData.lengthInBytes,
      );
    } catch (_) {}

    try {
      final cData = await rootBundle.load('assets/data/courses_14ch.json.gz');
      coursesGzBytes = cData.buffer.asUint8List(
        cData.offsetInBytes,
        cData.lengthInBytes,
      );
    } catch (_) {}

    if (kIsWeb) {
      return _decodeFromGzBytes(arGzBytes, coursesGzBytes);
    }
    return runCompute(() => _decodeFromGzBytes(arGzBytes, coursesGzBytes));
  }

  static LotusCoursesDatabase _decodeFromGzBytes(
    Uint8List? arGzBytes,
    Uint8List? coursesGzBytes,
  ) {
    final arabicDict = <String, String>{};
    if (arGzBytes != null) {
      try {
        final arBytes = gzipDecodeBytes(arGzBytes);
        final arJson = jsonDecode(utf8.decode(arBytes)) as Map<String, dynamic>;
        final tr = arJson['translations'];
        if (tr is Map<String, dynamic>) {
          for (final entry in tr.entries) {
            if (entry.value is String && (entry.value as String).isNotEmpty) {
              arabicDict[entry.key] = entry.value as String;
            }
          }
        }
      } catch (_) {}
    }

    final chapters = <LotusCourseChapter>[];
    if (coursesGzBytes != null) {
      try {
        final cBytes = gzipDecodeBytes(coursesGzBytes);
        final cJson = jsonDecode(utf8.decode(cBytes)) as Map<String, dynamic>;
        final rawChapters = cJson['chapters'] as List<dynamic>? ?? const [];

        for (var i = 0; i < rawChapters.length; i++) {
          final chEl = rawChapters[i];
          if (chEl is! Map<String, dynamic>) continue;
          chapters.add(parseChapter(chEl, order: i + 1, arabicDict: arabicDict));
        }
      } catch (_) {}
    }

    return LotusCoursesDatabase(
      chapters: chapters,
      arabicDictionary: arabicDict,
    );
  }

  /// Parses one chapter (`{chapter, sections:[{section_title, elements}]}`).
  /// Chapter titles come from [_chapterTitles], else from the chapter's own
  /// `title_en` / `title_ar` (used by the extra Lotus lessons pack).
  static LotusCourseChapter parseChapter(
    Map<String, dynamic> chEl, {
    required int order,
    Map<String, String> arabicDict = const {},
  }) {
    final chId = chEl['chapter'] as String? ?? 'chapter_$order';
    final titles = _chapterTitles[chId];
    final chEn = titles?.en ?? (chEl['title_en'] as String? ?? chId);
    final chAr = titles?.ar ?? (chEl['title_ar'] as String? ?? chEn);

    final sections = <LotusCourseSection>[];
    final rawSections = chEl['sections'] as List<dynamic>? ?? const [];
    for (final secEl in rawSections) {
      if (secEl is! Map<String, dynamic>) continue;
      final secTitle = _readStringOrArray(secEl, 'section_title', '');
      final dispEn = _readStringOrArray(secEl, 'display_title', secTitle);
      var dispAr = _readStringOrArray(secEl, 'display_title_ar', '');
      if (dispAr.trim().isEmpty) dispAr = _lookupAr(arabicDict, dispEn);
      final introEn = _readStringOrArray(secEl, 'introduction', '');
      var introAr = _readStringOrArray(secEl, 'introduction_ar', '');
      if (introAr.trim().isEmpty) introAr = _lookupAr(arabicDict, introEn);

      final lessons = <LotusCourseLesson>[];
      final rawElements = secEl['elements'] as List<dynamic>? ?? const [];
      for (final el in rawElements) {
        if (el is! Map<String, dynamic>) continue;
        final data = el['data'];
        if (data is! Map<String, dynamic>) continue;
        final name = _readStringOrArray(
          data,
          'name',
          'lesson_${lessons.length + 1}',
        );
        final lTitleEn = _readStringOrArray(data, 'display_name', name);
        var lTitleAr = _readStringOrArray(data, 'display_name_ar', '');
        if (lTitleAr.trim().isEmpty) {
          lTitleAr = _lookupAr(arabicDict, lTitleEn);
        }
        final lessonId = '$chId:$secTitle:$name';

        final snippets = <LotusCourseSnippet>[];
        final rawSnippets = data['snippets'] as List<dynamic>? ?? const [];
        for (final sn in rawSnippets) {
          if (sn is Map<String, dynamic>) {
            snippets.add(_parseSnippet(sn, arabicDict));
          }
        }
        final xp = (15 + (snippets.length ~/ 3)).clamp(15, 60);
        lessons.add(
          LotusCourseLesson(
            id: lessonId,
            chapterId: chId,
            sectionTitle: secTitle,
            name: name,
            titleEn: lTitleEn,
            titleAr: lTitleAr,
            xpReward: xp,
            snippets: snippets,
          ),
        );
      }

      sections.add(
        LotusCourseSection(
          sectionTitle: secTitle,
          displayTitleEn: dispEn,
          displayTitleAr: dispAr,
          introductionEn: introEn,
          introductionAr: introAr,
          lessons: lessons,
        ),
      );
    }

    return LotusCourseChapter(
      chapterId: chId,
      order: order,
      titleEn: chEn,
      titleAr: chAr,
      sections: sections,
    );
  }

  /// Asset holding the Lotus 4.0.6 `course_debug` lessons (chess notation,
  /// engine evaluation, endgame_8) with full Arabic, appended after the 14
  /// base chapters. Provenance: `"source": "lotus_chess_4.0.6"`.
  static const String extraLessonsAsset =
      'assets/data/courses_extra_lotus.json.gz';

  /// Decodes the gzipped extra-lessons pack into chapters numbered from
  /// [firstOrder].
  static List<LotusCourseChapter> decodeExtraChapters(
    Uint8List gzBytes, {
    int firstOrder = 15,
  }) {
    final out = <LotusCourseChapter>[];
    try {
      final json = jsonDecode(utf8.decode(gzipDecodeBytes(gzBytes)))
          as Map<String, dynamic>;
      final raw = json['chapters'] as List<dynamic>? ?? const [];
      for (final ch in raw) {
        if (ch is! Map<String, dynamic>) continue;
        out.add(parseChapter(ch, order: firstOrder + out.length));
      }
    } catch (_) {}
    return out;
  }

  /// The 14 base chapters plus the extra Lotus lessons (chapters 15–16).
  static Future<LotusCoursesDatabase> loadWithExtras() async {
    final base = await loadFromAssets();
    try {
      final data = await rootBundle.load(extraLessonsAsset);
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final known = {for (final c in base.chapters) c.chapterId};
      final extras = decodeExtraChapters(
        bytes,
        firstOrder: base.chapters.length + 1,
      ).where((c) => !known.contains(c.chapterId)).toList(growable: false);
      if (extras.isEmpty) return base;
      return LotusCoursesDatabase(
        chapters: [...base.chapters, ...extras],
        arabicDictionary: base.arabicDictionary,
      );
    } catch (_) {
      return base;
    }
  }

  static LotusCourseSnippet _parseSnippet(
    Map<String, dynamic> sn,
    Map<String, String> arabicDict,
  ) {
    final type = LotusSnippetType.fromWire(sn['type'] as String?);
    final fen = sn['fen'] as String? ?? Chess.initial.fen;
    final commentEn = sn['comment'] as String? ?? '';
    final rawAr = sn['comment_ar'] as String? ?? '';
    final commentAr =
        rawAr.trim().isNotEmpty ? rawAr : _lookupAr(arabicDict, commentEn);

    final moves = (sn['moves'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .where((m) => m.length >= 4)
        .toList(growable: false);

    final arrows = <String, String>{};
    final rawArrows = sn['arrows'];
    if (rawArrows is Map<String, dynamic>) {
      for (final e in rawArrows.entries) {
        if (e.value is String) arrows[e.key] = e.value as String;
      }
    }

    final circles = <String, String>{};
    final rawCircles = sn['circles'];
    if (rawCircles is Map<String, dynamic>) {
      for (final e in rawCircles.entries) {
        if (e.value is String) circles[e.key] = e.value as String;
      }
    }

    LotusCourseQuiz? quiz;
    final rawQuiz = sn['quiz'];
    if (rawQuiz is Map<String, dynamic>) {
      final optsEn = (rawQuiz['options'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(growable: false);
      final optsAr = (rawQuiz['options_ar'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(growable: false);
      final idx = (rawQuiz['correct_option_index'] as num?)?.toInt() ?? 0;
      if (optsEn.length >= 2) {
        quiz = LotusCourseQuiz(
          optionsEn: optsEn,
          optionsAr: optsAr,
          correctOptionIndex: idx.clamp(0, optsEn.length - 1),
        );
      }
    }

    return LotusCourseSnippet(
      type: type,
      fen: fen,
      commentEn: commentEn,
      commentAr: commentAr,
      movesUci: moves,
      arrows: arrows,
      circles: circles,
      quiz: quiz,
    );
  }

  static String _readStringOrArray(
    Map<String, dynamic> map,
    String key,
    String fallback,
  ) {
    final val = map[key];
    if (val is String) return val;
    if (val is List) {
      final parts = val
          .whereType<String>()
          .where((s) => s.trim().isNotEmpty)
          .toList();
      if (parts.isNotEmpty) return parts.join(' ');
    }
    return fallback;
  }

  static String _lookupAr(Map<String, String> dict, String en) {
    if (en.trim().isEmpty) return '';
    final exact = dict[en];
    if (exact != null && exact.trim().isNotEmpty) return exact;
    final trimmed = dict[en.trim()];
    if (trimmed != null && trimmed.trim().isNotEmpty) return trimmed;
    return en;
  }

  static Color shapeColor(String code) {
    switch (code.trim().toLowerCase()) {
      case 'r':
      case 'red':
        return AppColors.coral;
      case 'b':
      case 'blue':
        return AppColors.sky;
      case 'y':
      case 'o':
      case 'yellow':
      case 'amber':
        return AppColors.amber;
      default:
        return AppColors.emerald;
    }
  }
}

/// Helper supporting both standard chess FENs and Lotus kingless tutorial FENs
/// (such as `8/8/8/8/4R3/8/8/8 w - - 0 0` in `move_four_times`).
class TutorialBoardState {
  TutorialBoardState({
    required this.fen,
    required this.sideToMove,
    required this.validMoves,
    this.standardPosition,
    this.isTutorialKingless = false,
  });

  final String fen;
  final Side sideToMove;
  final ValidMoves validMoves;
  final Position? standardPosition;
  final bool isTutorialKingless;

  factory TutorialBoardState.fromFen(String fen) {
    final setup = Setup.parseFen(fen);
    try {
      final pos = Chess.fromSetup(setup);
      return TutorialBoardState(
        fen: pos.fen,
        sideToMove: pos.turn,
        validMoves: makeLegalMoves(pos),
        standardPosition: pos,
      );
    } on PositionSetupException {
      return TutorialBoardState(
        fen: fen,
        sideToMove: setup.turn,
        validMoves: _computeTutorialMoves(setup.board, setup.turn),
        isTutorialKingless: true,
      );
    }
  }

  bool isLegalMove(Move m) {
    if (m is! NormalMove) return false;
    if (standardPosition != null) return standardPosition!.isLegal(m);
    final dests = validMoves[m.from];
    return dests != null && dests.contains(m.to);
  }

  TutorialBoardState playMove(
    Move m, {
    bool keepSideIfOpponentHasNoPieces = false,
  }) {
    if (standardPosition != null) {
      final norm = m is NormalMove ? standardPosition!.normalizeMove(m) : m;
      final next = standardPosition!.playUnchecked(norm);
      return TutorialBoardState(
        fen: next.fen,
        sideToMove: next.turn,
        validMoves: makeLegalMoves(next),
        standardPosition: next,
      );
    }

    final nm = m as NormalMove;
    final setup = Setup.parseFen(fen);
    final moving = setup.board.pieceAt(nm.from);
    if (moving == null) return this;
    final placed = nm.promotion != null
        ? Piece(color: moving.color, role: nm.promotion!)
        : moving;
    final nextBoard = setup.board.removePieceAt(nm.from).setPieceAt(nm.to, placed);
    final hasOpponentPieces = nextBoard.pieces.any(
      (entry) => entry.$2.color != setup.turn,
    );
    final nextTurn = (keepSideIfOpponentHasNoPieces && !hasOpponentPieces)
        ? setup.turn
        : setup.turn.opposite;
    final nextSetup = Setup(
      board: nextBoard,
      turn: nextTurn,
      castlingRights: SquareSet.empty,
      halfmoves: 0,
      fullmoves: setup.fullmoves + 1,
    );
    return TutorialBoardState(
      fen: nextSetup.fen,
      sideToMove: nextTurn,
      validMoves: _computeTutorialMoves(nextBoard, nextTurn),
      isTutorialKingless: true,
    );
  }

  static ValidMoves _computeTutorialMoves(Board board, Side turn) {
    final map = <Square, Set<Square>>{};
    for (final entry in board.pieces) {
      final sq = entry.$1;
      final piece = entry.$2;
      if (piece.color != turn) continue;
      final targets = <Square>{};
      final f = sq.file.value;
      final r = sq.rank.value;

      void slide(List<(int, int)> dirs) {
        for (final (df, dr) in dirs) {
          var cf = f + df;
          var cr = r + dr;
          while (cf >= 0 && cf < 8 && cr >= 0 && cr < 8) {
            final target = Square.fromCoords(File(cf), Rank(cr));
            final occ = board.pieceAt(target);
            if (occ == null) {
              targets.add(target);
            } else {
              if (occ.color != turn) targets.add(target);
              break;
            }
            cf += df;
            cr += dr;
          }
        }
      }

      switch (piece.role) {
        case Role.rook:
          slide(const [(1, 0), (-1, 0), (0, 1), (0, -1)]);
        case Role.bishop:
          slide(const [(1, 1), (1, -1), (-1, 1), (-1, -1)]);
        case Role.queen:
          slide(const [
            (1, 0),
            (-1, 0),
            (0, 1),
            (0, -1),
            (1, 1),
            (1, -1),
            (-1, 1),
            (-1, -1),
          ]);
        case Role.knight:
          for (final (df, dr) in const [
            (1, 2),
            (2, 1),
            (-1, 2),
            (-2, 1),
            (1, -2),
            (2, -1),
            (-1, -2),
            (-2, -1),
          ]) {
            final cf = f + df;
            final cr = r + dr;
            if (cf >= 0 && cf < 8 && cr >= 0 && cr < 8) {
              final target = Square.fromCoords(File(cf), Rank(cr));
              final occ = board.pieceAt(target);
              if (occ == null || occ.color != turn) targets.add(target);
            }
          }
        case Role.king:
          for (var df = -1; df <= 1; df++) {
            for (var dr = -1; dr <= 1; dr++) {
              if (df == 0 && dr == 0) continue;
              final cf = f + df;
              final cr = r + dr;
              if (cf >= 0 && cf < 8 && cr >= 0 && cr < 8) {
                final target = Square.fromCoords(File(cf), Rank(cr));
                final occ = board.pieceAt(target);
                if (occ == null || occ.color != turn) targets.add(target);
              }
            }
          }
        case Role.pawn:
          final dir = turn == Side.white ? 1 : -1;
          final startRank = turn == Side.white ? 1 : 6;
          final nr = r + dir;
          if (nr >= 0 && nr < 8) {
            final fwd1 = Square.fromCoords(File(f), Rank(nr));
            if (board.pieceAt(fwd1) == null) {
              targets.add(fwd1);
              if (r == startRank) {
                final fwd2 = Square.fromCoords(File(f), Rank(r + 2 * dir));
                if (board.pieceAt(fwd2) == null) targets.add(fwd2);
              }
            }
            for (final df in const [-1, 1]) {
              final cf = f + df;
              if (cf >= 0 && cf < 8) {
                final cap = Square.fromCoords(File(cf), Rank(nr));
                final occ = board.pieceAt(cap);
                if (occ != null && occ.color != turn) targets.add(cap);
              }
            }
          }
      }

      if (targets.isNotEmpty) {
        map[sq] = targets;
      }
    }
    return map;
  }
}

final lotusCoursesDatabaseProvider =
    FutureProvider<LotusCoursesDatabase>((ref) async {
  // Use the asset loader (as before c1e320a). `loadLazy()` reads keys that the
  // bundled SQLite DB does not have (`section_title`, `display_title*`,
  // `introduction*`, `xp` vs the real `title_en/title_ar/xp_reward`) and its
  // lesson ids (`beginner_1_s0_the_rook`) differ from the asset ids
  // (`chapter:section:name`) stored in completedLessonIds — on Android/iOS it
  // made course progress look wiped, blanked section titles and dropped ~47%
  // of the Arabic lesson text. Re-enable it once its mapping is fixed.
  return LotusCoursesDatabase.loadWithExtras();
});
