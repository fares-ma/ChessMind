import 'dart:convert';

import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../core/coach/coach_text.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import '../../data/puzzle_theme_catalog.dart';
import '../account/guided_coach_plan.dart';
import '../train/mistake_flashcards_service.dart';
import 'game_review_service.dart';
import 'mistake_review_schedule.dart';
import 'mistake_why_service.dart';
import 'move_explainer_service.dart';
import 'review_confidence.dart';

/// Pure helpers of the post-game ("After the game") screen.
class PostGameService {
  const PostGameService._();

  /// How many mistakes the post-game screen trains.
  static const int kTopMistakes = 3;

  /// The player's side in [report]: the side whose name matches the linked
  /// Lichess / Chess.com handles or the local "You" name. Null when unknown
  /// (or when both names match).
  static Side? resolveUserSide(GameReviewReport report, AppSettings settings) {
    final handles = <String>{
      if (settings.lichessUsername.trim().isNotEmpty)
        settings.lichessUsername.trim().toLowerCase(),
      if (settings.chessComUsername.trim().isNotEmpty)
        settings.chessComUsername.trim().toLowerCase(),
    };
    final w = matchesPlayerHandles(report.whiteName, handles);
    final b = matchesPlayerHandles(report.blackName, handles);
    if (w && !b) return Side.white;
    if (b && !w) return Side.black;
    return null;
  }

  /// The [count] most costly errors of [side] the engine is sure of, worst
  /// first (win-chance drop, then centipawn loss), shown in game order.
  static List<AnalyzedMove> topMistakes(
    GameReviewReport report,
    Side side, {
    int count = kTopMistakes,
  }) {
    final candidates = report.moves.where((m) {
      if (m.moverSide != side || !m.isConfidentError) return false;
      final best = m.bestMoveUci;
      if (best == null) return false;
      try {
        final pos = Chess.fromSetup(Setup.parseFen(m.fenBefore));
        return !isSameMove(pos, best, m.uci);
      } catch (_) {
        return false;
      }
    }).toList();
    candidates.sort((a, b) {
      final c = b.winDropPct.compareTo(a.winDropPct);
      if (c != 0) return c;
      final d = b.centipawnLoss.compareTo(a.centipawnLoss);
      if (d != 0) return d;
      return a.ply.compareTo(b.ply);
    });
    final top = candidates.take(count).toList()
      ..sort((a, b) => a.ply.compareTo(b.ply));
    return top;
  }

  /// True when [uci] (played on [move]'s position before) solves the
  /// "Try again" exercise: the engine's move, the engine's second move when
  /// it was within the close-call margin, or any checkmate.
  static bool isAcceptedAnswer(AnalyzedMove move, String uci) {
    try {
      final pos = Chess.fromSetup(Setup.parseFen(move.fenBefore));
      final best = move.bestMoveUci;
      if (best != null && isSameMove(pos, best, uci)) return true;
      final second = move.secondBestUci;
      final gap = move.secondBestGapCp;
      if (second != null &&
          gap != null &&
          gap <= ReviewConfidence.kCloseCallMaxCpLoss &&
          isSameMove(pos, second, uci) &&
          !isSameMove(pos, move.uci, uci)) {
        return true;
      }
      final parsed = Move.parse(uci);
      if (parsed == null) return false;
      final norm = parsed is NormalMove ? pos.normalizeMove(parsed) : parsed;
      if (!pos.isLegal(norm)) return false;
      return pos.playUnchecked(norm).isCheckmate;
    } catch (_) {
      return false;
    }
  }

  /// Records a post-game "Try again" result for [move]:
  ///
  /// * creates the mistake card when missing — an existing card (and its
  ///   progress) is never reset;
  /// * once per card per screen visit ([recorded]): scores it with the
  ///   existing 3-box rules (XP at most once per card per day, see
  ///   `UserStatsNotifier.mistakeReviewEarnsXp`) and schedules the spaced
  ///   review (+1 / +3 / +7 days, see [MistakeReviewScheduler]).
  ///
  /// [read] is `ref.read` (widget) or `container.read` (tests).
  static MistakeSchedule? recordTryAgain(
    T Function<T>(ProviderListenable<T> provider) read, {
    required GameReviewReport report,
    required AnalyzedMove move,
    required bool clean,
    required Set<String> recorded,
    List<String>? punishPv,
    List<String>? bestPv,
    DateTime? now,
  }) {
    final bestUci = move.bestMoveUci;
    if (bestUci == null) return null;
    final at = now ?? DateTime.now();
    final settings = read(settingsProvider);
    final stats = read(userStatsProvider);
    final statsCtrl = read(userStatsProvider.notifier);
    final nowIso = at.toUtc().toIso8601String();
    final arReg =
        settings.coachEgyptian ? CoachRegister.egyptian : CoachRegister.fusha;
    final probe = PersonalMistakeCard(
      id: '',
      sourceTitle: '${report.whiteName} vs ${report.blackName}',
      fen: move.fenBefore,
      bestMoveUci: bestUci,
      playedUci: move.uci,
      playedSan: move.san,
      bestSan: MoveExplainerService.bestSanOf(move) ?? bestUci,
      explanationAr: MoveExplainerService.explainError(
        move,
        arReg,
        punishPv: punishPv,
        bestPv: bestPv,
      ),
      explanationEn: MoveExplainerService.explainError(
        move,
        CoachRegister.english,
        punishPv: punishPv,
        bestPv: bestPv,
      ),
      centipawnLoss: move.centipawnLoss,
      addedAtIso: nowIso,
      updatedAtIso: nowIso,
    );
    final key = probe.canonicalKey;
    final existing = stats.mistakeCards[key];
    if (existing == null || existing.deleted) {
      statsCtrl.upsertMistakeCard(probe);
    }
    final schedule = read(mistakeScheduleProvider.notifier);
    if (recorded.add(key)) {
      statsCtrl.reviewMistakeCard(key, solvedCleanly: clean, now: at);
      return schedule.record(key, solvedCleanly: clean, now: at);
    }
    return read(mistakeScheduleProvider)[key];
  }

  /// Stable id of a game (its move list), so re-reviewing the same game
  /// replaces its statistics instead of counting it twice.
  static String gameKey(GameReviewReport report) {
    // JS-safe dual 32-bit FNV-1a hash (avoids 64-bit integer literals that fail dart2js).
    final text = '${report.initialFen}|${report.moves.map((m) => m.uci).join(' ')}';
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    const prime = 0x01000193;
    for (final c in utf8.encode(text)) {
      h1 ^= c;
      h1 = (h1 * prime) & 0xffffffff;
      h2 ^= (c + 0x9e) & 0xff;
      h2 = (h2 * prime) & 0xffffffff;
    }
    return 'g${h1.toRadixString(36)}${h2.toRadixString(36)}';
  }

  /// Pattern tags of every confident error of [side] in [report], computed
  /// from the review's own engine lines ([extraLines] may add deeper lines
  /// per ply: `(punish, best)`).
  static Map<MistakeTag, int> tagsOfGame(
    GameReviewReport report,
    Side side, {
    Map<int, ({List<String>? punish, List<String>? best})> extraLines = const {},
  }) {
    final out = <MistakeTag, int>{};
    for (final m in report.moves) {
      if (m.moverSide != side || !m.isConfidentError) continue;
      final extra = extraLines[m.ply];
      final facts = MistakeWhyService.compute(
        m,
        punishPv: extra?.punish,
        bestPv: extra?.best,
      );
      final tag = facts?.primaryTag;
      if (tag != null) out[tag] = (out[tag] ?? 0) + 1;
    }
    return out;
  }
}

/// Statistics of one reviewed game of the player.
class GamePatternRecord {
  const GamePatternRecord({
    required this.gameKey,
    required this.dayIso,
    required this.errors,
    required this.tags,
  });

  final String gameKey;
  final String dayIso;

  /// Confident errors of the player in the game.
  final int errors;
  final Map<MistakeTag, int> tags;

  Map<String, dynamic> toJson() => {
        'k': gameKey,
        'd': dayIso,
        'e': errors,
        't': tags.map((k, v) => MapEntry(k.name, v)),
      };

  static GamePatternRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final k = raw['k'];
    final d = raw['d'];
    final e = raw['e'];
    final t = raw['t'];
    if (k is! String || d is! String || e is! int) return null;
    final tags = <MistakeTag, int>{};
    if (t is Map) {
      for (final entry in t.entries) {
        final tag = MistakeTag.fromName(entry.key.toString());
        final v = entry.value;
        if (tag != null && v is int && v > 0) tags[tag] = v;
      }
    }
    return GamePatternRecord(gameKey: k, dayIso: d, errors: e, tags: tags);
  }
}

/// Result of the cross-game pattern detection.
class MistakePattern {
  const MistakePattern({
    required this.tag,
    required this.gamesWithTag,
    required this.totalGames,
  });

  final MistakeTag tag;
  final int gamesWithTag;
  final int totalGames;

  int get percent => totalGames == 0 ? 0 : (gamesWithTag * 100 / totalGames).round();
}

class MistakePatternDetector {
  const MistakePatternDetector._();

  /// Fewer reviewed games than this: no pattern is claimed.
  static const int kMinGames = 3;

  /// The pattern must show up in at least this many different games.
  static const int kMinGamesWithTag = 2;

  /// The most recent games considered.
  static const int kWindowGames = 30;

  /// The most frequent tag (by number of games containing it) when there is
  /// enough data, else null. Ties go to the more serious tag.
  static MistakePattern? detect(List<GamePatternRecord> records) {
    final recent = records.length > kWindowGames
        ? records.sublist(records.length - kWindowGames)
        : records;
    if (recent.length < kMinGames) return null;
    final games = <MistakeTag, int>{};
    for (final r in recent) {
      for (final t in r.tags.keys) {
        games[t] = (games[t] ?? 0) + 1;
      }
    }
    MistakeTag? best;
    var bestCount = 0;
    for (final e in games.entries) {
      if (e.value > bestCount ||
          (e.value == bestCount && best != null && e.key.priority < best.priority)) {
        best = e.key;
        bestCount = e.value;
      }
    }
    if (best == null || bestCount < kMinGamesWithTag) return null;
    return MistakePattern(
      tag: best,
      gamesWithTag: bestCount,
      totalGames: recent.length,
    );
  }
}

/// Persisted per-game pattern statistics (SharedPreferences [storageKey]).
class MistakePatternStore extends Notifier<List<GamePatternRecord>> {
  static const String storageKey = 'review_mistake_patterns_v1';
  static const int kMaxRecords = 60;

  @override
  List<GamePatternRecord> build() {
    final raw = ref.read(sharedPreferencesProvider).getString(storageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final e in decoded) ?GamePatternRecord.fromJson(e),
      ];
    } catch (_) {
      return const [];
    }
  }

  void _save(List<GamePatternRecord> list) {
    state = list;
    ref.read(sharedPreferencesProvider).setString(
          storageKey,
          jsonEncode(list.map((r) => r.toJson()).toList()),
        );
  }

  /// Adds or replaces the record of [record.gameKey] (re-reviewing a game
  /// never counts it twice).
  void upsert(GamePatternRecord record) {
    // A new review fully replaces the old one: tags from an earlier review
    // (maybe another engine) must not outlive the evidence they came from.
    final list = [
      for (final r in state)
        if (r.gameKey != record.gameKey) r,
      record,
    ];
    final trimmed = list.length > kMaxRecords
        ? list.sublist(list.length - kMaxRecords)
        : list;
    _save(trimmed);
  }

  /// Merges extra tags found with deeper engine lines into a stored game
  /// (keeps the larger count per tag).
  void mergeTags(String gameKey, Map<MistakeTag, int> tags) {
    final idx = state.indexWhere((r) => r.gameKey == gameKey);
    if (idx < 0 || tags.isEmpty) return;
    final old = state[idx];
    final merged = Map<MistakeTag, int>.from(old.tags);
    var changed = false;
    for (final e in tags.entries) {
      if ((merged[e.key] ?? 0) < e.value) {
        merged[e.key] = e.value;
        changed = true;
      }
    }
    if (!changed) return;
    final list = List<GamePatternRecord>.from(state);
    list[idx] = GamePatternRecord(
      gameKey: old.gameKey,
      dayIso: old.dayIso,
      errors: old.errors,
      tags: merged,
    );
    _save(list);
  }
}

final mistakePatternStoreProvider =
    NotifierProvider<MistakePatternStore, List<GamePatternRecord>>(
  MistakePatternStore.new,
);

/// Texts of the post-game screen (Fusha / Egyptian / English).
class PostGameText {
  const PostGameText._();

  static String tagName(MistakeTag t, CoachRegister r) => switch (t) {
        MistakeTag.hangingPiece => coachTextFor(r,
            fusha: 'ترك قطع بلا حماية', egy: 'قطع من غير حماية', en: 'leaving pieces undefended'),
        MistakeTag.fork => coachTextFor(r,
            fusha: 'الشوكات (تفويتها أو السماح بها)',
            egy: 'الشوكات (بتفوّتها أو بتسيبها)',
            en: 'forks (missed or allowed)'),
        MistakeTag.backRank => coachTextFor(r,
            fusha: 'مات الصف الأخير', egy: 'مات الصف الأخير', en: 'back-rank mates'),
        MistakeTag.kingSafety => coachTextFor(r,
            fusha: 'أمان الملك', egy: 'أمان الملك', en: 'king safety'),
        MistakeTag.missedMate => coachTextFor(r,
            fusha: 'تفويت كش مات', egy: 'بتفوّت كش مات', en: 'missed checkmates'),
        MistakeTag.endgame => coachTextFor(r,
            fusha: 'تقنية النهايات', egy: 'تكنيك النهايات', en: 'endgame technique'),
      };

  static String patternSentence(MistakePattern p, CoachRegister r) {
    final name = tagName(p.tag, r);
    final pct = '${p.percent}%';
    return coachTextFor(r,
        fusha: 'أكثر أخطائك تكرارًا: $name ($pct من مبارياتك).',
        egy: 'أكتر غلطة عندك: $name ($pct من ماتشاتك).',
        en: 'Your most frequent mistake: $name (in $pct of your games).');
  }

  static String evidenceSentence(MistakePattern p, CoachRegister r) {
    final a = '${p.gamesWithTag}';
    final b = '${p.totalGames}';
    return coachTextFor(r,
        fusha: 'ظهر في $a من آخر $b مباريات حلّلتها.',
        egy: 'ظهرت في $a من آخر $b ماتشات حلّلتها.',
        en: 'It showed up in $a of your last $b reviewed games.');
  }

  static String notEnoughGames(int have, CoachRegister r) {
    const min = MistakePatternDetector.kMinGames;
    return coachTextFor(r,
        fusha: 'نحتاج $min مباريات محلَّلة لك على الأقل لاكتشاف نمط أخطائك (لديك $have حتى الآن).',
        egy: 'محتاجين $min ماتشات ليك متحللة على الأقل عشان نعرف نمط غلطاتك (عندك $have لحد دلوقتي).',
        en: 'We need at least $min of your reviewed games to detect a pattern (you have $have so far).');
  }

  static String noRepeatedPattern(int games, CoachRegister r) => coachTextFor(r,
      fusha: 'لم يظهر نمط متكرر بعد في آخر $games مباريات. استمر!',
      egy: 'لسه مفيش غلطة متكررة في آخر $games ماتشات. كمّل!',
      en: 'No repeated mistake yet in your last $games games. Keep going!');

  static String themeTitle(String themeId, CoachRegister r) {
    for (final t in kPuzzleThemeCatalog) {
      if (t.id == themeId) return r == CoachRegister.english ? t.titleEn : t.titleAr;
    }
    return themeId;
  }

  static String planPuzzles(MistakeTag t, CoachRegister r) {
    final theme = themeTitle(t.puzzleTheme, r);
    return coachTextFor(r,
        fusha: 'حلّ 5 ألغاز من نوع «$theme» اليوم.',
        egy: 'حل 5 ألغاز من نوع «$theme» النهارده.',
        en: 'Solve 5 "$theme" puzzles today.');
  }
}

/// Shared UI strings of the review "why" tools and the post-game screen.
class ReviewUiText {
  const ReviewUiText._();

  static String _n(String s, CoachRegister r) =>
      r == CoachRegister.english ? s : '\u2066$s\u2069';

  static String showWhy(CoachRegister r) =>
      coachTextFor(r, fusha: 'أرني السبب', egy: 'وريني ليه', en: 'Show me why');
  static String showBetter(CoachRegister r) => coachTextFor(r,
      fusha: 'أرني النقلة الأفضل', egy: 'وريني الحركة الأحسن', en: 'Show the better move');
  static String back(CoachRegister r) =>
      coachTextFor(r, fusha: 'رجوع', egy: 'ارجع', en: 'Back');
  static String next(CoachRegister r) =>
      coachTextFor(r, fusha: 'التالي', egy: 'اللي بعده', en: 'Next');
  static String replay(CoachRegister r) =>
      coachTextFor(r, fusha: 'إعادة', egy: 'تاني', en: 'Replay');
  static String done(CoachRegister r) =>
      coachTextFor(r, fusha: 'إنهاء', egy: 'خلاص', en: 'Done');
  static String punishLineTitle(CoachRegister r) => coachTextFor(r,
      fusha: 'سطر المحرك بعد نقلتك', egy: 'سطر المحرك بعد حركتك', en: 'Engine line after your move');
  static String bestLineTitle(CoachRegister r) => coachTextFor(r,
      fusha: 'سطر النقلة الأفضل', egy: 'سطر الحركة الأحسن', en: 'Line of the better move');
  static String noLine(CoachRegister r) => coachTextFor(r,
      fusha: 'لا يتوفر سطر للمحرك هنا.',
      egy: 'مفيش سطر للمحرك هنا.',
      en: 'No engine line is available here.');
  static String verifying(CoachRegister r) => coachTextFor(r,
      fusha: 'جارٍ التحقق بالمحرك…', egy: 'بنتأكد بالمحرك…', en: 'Checking with the engine…');

  /// "1. Nf3 Nc6 2. Bb5" style caption of the shown plies.
  static String lineCaption(List<String> sans, int shown, CoachRegister r) {
    if (sans.isEmpty) return '';
    final played = sans.take(shown).join(' ');
    final txt = played.isEmpty ? '…' : played;
    final step = '$shown/${sans.length}';
    return r == CoachRegister.english ? '$step  $txt' : '${_n(step, r)}  ${_n(txt, r)}';
  }

  static String title(CoachRegister r) =>
      coachTextFor(r, fusha: 'بعد المباراة', egy: 'بعد الماتش', en: 'After the game');
  static String entrySubtitle(CoachRegister r) => coachTextFor(r,
      fusha: 'أهم أخطائك مع تمرين فوري، ونمط أخطائك، وخطة تدريب.',
      egy: 'أهم غلطاتك وتمرين على طول، ونمط غلطاتك، وخطة تدريب.',
      en: 'Your top mistakes with instant practice, your pattern and a plan.');
  static String open(CoachRegister r) =>
      coachTextFor(r, fusha: 'افتح', egy: 'افتح', en: 'Open');
  static String topTitle(int n, CoachRegister r) => n >= 3
      ? coachTextFor(r, fusha: 'أهم 3 أخطاء', egy: 'أهم 3 غلطات', en: 'Your top 3 mistakes')
      : coachTextFor(r, fusha: 'أهم أخطائك', egy: 'أهم غلطاتك', en: 'Your top mistakes');
  static String noMistakes(CoachRegister r) => coachTextFor(r,
      fusha: 'لا أخطاء مؤكدة لك في هذه المباراة. أحسنت!',
      egy: 'مفيش غلطات مؤكدة ليك في الماتش ده. برافو!',
      en: 'No confirmed mistakes of yours in this game. Well played!');
  static String withheldNote(int n, CoachRegister r) => coachTextFor(r,
      fusha: 'عدد النقلات التي لم نحكم عليها: $n، لأن المحرك غير متأكد أو لأن الفرق صغير.',
      egy: 'فيه $n حركات مش هنحكم عليها، عشان المحرك مش متأكد أو الفرق صغير.',
      en: '$n moves were not judged: the engine wasn\'t sure or the gap was small.');
  static String moveLabel(AnalyzedMove m, CoachRegister r) {
    final n = (m.ply + 1) ~/ 2;
    final san = _n(m.san, r);
    return coachTextFor(r,
        fusha: 'النقلة $n: $san', egy: 'الحركة $n: $san', en: 'Move $n: ${m.san}');
  }

  static String tryAgain(CoachRegister r) =>
      coachTextFor(r, fusha: 'حاول مرة أخرى', egy: 'جرّب تاني', en: 'Try again');
  static String findBetter(String played, CoachRegister r) {
    final p = _n(played, r);
    return coachTextFor(r,
        fusha: 'ابحث عن نقلة أفضل من $p.',
        egy: 'دوّر على حركة أحسن من $p.',
        en: 'Find a better move than $played.');
  }

  static String sameAsGame(CoachRegister r) => coachTextFor(r,
      fusha: 'هذه هي نقلة المباراة نفسها، جرّب غيرها.',
      egy: 'دي نفس حركة الماتش، جرّب غيرها.',
      en: 'That is the move from the game. Try another one.');
  static String wrong(CoachRegister r) => coachTextFor(r,
      fusha: 'ليست هذه، حاول مرة أخرى.', egy: 'مش دي، جرّب تاني.', en: 'Not this one. Try again.');
  static String hintButton(CoachRegister r) =>
      coachTextFor(r, fusha: 'تلميح', egy: 'تلميح', en: 'Hint');
  static String hint(Role role, CoachRegister r) {
    final piece = MistakeWhyText.pieceName(role, r);
    return coachTextFor(r,
        fusha: 'تلميح: حرّك $piece.', egy: 'تلميح: حرّك $piece.', en: 'Hint: move your $piece.');
  }

  static String reveal(CoachRegister r) =>
      coachTextFor(r, fusha: 'أظهر الحل', egy: 'وريني الحل', en: 'Show solution');
  static String solved(String san, CoachRegister r) {
    final s = _n(san, r);
    return coachTextFor(r,
        fusha: 'أحسنت! $s نقلة أفضل.', egy: 'برافو! $s حركة أحسن.', en: 'Well done! $san is a better move.');
  }

  static String revealed(String san, CoachRegister r) {
    final s = _n(san, r);
    return coachTextFor(r,
        fusha: 'الحل: $s. سنعيد عليك هذا الموقف لاحقًا.',
        egy: 'الحل: $s. هنرجعلك الموقف ده تاني.',
        en: 'Solution: $san. This position will come back for review.');
  }

  static String scheduled(String? dueDay, CoachRegister r) {
    if (dueDay == null) {
      return coachTextFor(r,
          fusha: 'أنهيت كل مراجعات هذه البطاقة.',
          egy: 'خلّصت كل مراجعات الكارت ده.',
          en: 'You finished every review of this card.');
    }
    final d = _n(dueDay, r);
    return coachTextFor(r,
        fusha: 'محفوظة في بطاقات أخطائك. المراجعة القادمة: $d (ثم بعد 3 أيام، ثم بعد 7 أيام).',
        egy: 'محفوظة في كروت غلطاتك. المراجعة الجاية: $d (وبعدها بعد 3 أيام، وبعدها بعد 7 أيام).',
        en: 'Saved to your mistake cards. Next review: $dueDay (then after 3 days, then after 7 days).');
  }

  static String patternTitle(CoachRegister r) =>
      coachTextFor(r, fusha: 'نمط أخطائك', egy: 'نمط غلطاتك', en: 'Your mistake pattern');
  static String planTitle(CoachRegister r) =>
      coachTextFor(r, fusha: 'خطة مقترحة', egy: 'خطة مقترحة', en: 'Suggested plan');
  static String thisGameOnly(CoachRegister r) =>
      coachTextFor(r, fusha: 'من هذه المباراة فقط:', egy: 'من الماتش ده بس:', en: 'From this game only:');
  static String dueCards(int n, CoachRegister r) => coachTextFor(r,
      fusha: 'راجع بطاقات الأخطاء المستحقة اليوم ($n).',
      egy: 'راجع كروت الغلطات المستحقة النهارده ($n).',
      en: 'Review the mistake cards due today ($n).');
  static String retryAbove(CoachRegister r) => coachTextFor(r,
      fusha: 'أعد حلّ الأخطاء أعلاه بزر «حاول مرة أخرى».',
      egy: 'حل الغلطات اللي فوق تاني بزرار «جرّب تاني».',
      en: 'Retry the mistakes above with "Try again".');
  static String whichSide(CoachRegister r) =>
      coachTextFor(r, fusha: 'بأي لون لعبت؟', egy: 'لعبت بأنهي لون؟', en: 'Which side were you?');
  static String white(CoachRegister r) =>
      coachTextFor(r, fusha: 'الأبيض', egy: 'الأبيض', en: 'White');
  static String black(CoachRegister r) =>
      coachTextFor(r, fusha: 'الأسود', egy: 'الأسود', en: 'Black');
  static String noReport(CoachRegister r) => coachTextFor(r,
      fusha: 'حلّل مباراة أولًا لتظهر هنا أهم أخطائك.',
      egy: 'حلّل ماتش الأول عشان تظهر هنا أهم غلطاتك.',
      en: 'Review a game first to see your top mistakes here.');
  static String openGames(CoachRegister r) =>
      coachTextFor(r, fusha: 'افتح المباريات', egy: 'افتح الماتشات', en: 'Open Games');
  static String openPuzzles(CoachRegister r) =>
      coachTextFor(r, fusha: 'افتح الألغاز', egy: 'افتح الألغاز', en: 'Open puzzles');
  static String openCards(CoachRegister r) =>
      coachTextFor(r, fusha: 'افتح البطاقات', egy: 'افتح الكروت', en: 'Open cards');
}
