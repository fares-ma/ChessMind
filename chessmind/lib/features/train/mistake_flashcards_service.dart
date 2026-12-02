import '../../core/network/chessmind_api_client.dart';

/// 3-box spaced repetition buckets: `Mistake` -> `Unsure` -> `Done (Mastered)`.
enum MistakeBucket {
  mistake,
  unsure,
  mastered;

  String get wireName => name;

  static MistakeBucket fromWire(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'unsure':
        return MistakeBucket.unsure;
      case 'mastered':
      case 'done':
        return MistakeBucket.mastered;
      default:
        return MistakeBucket.mistake;
    }
  }

  String label(bool isArabic) {
    switch (this) {
      case MistakeBucket.mistake:
        return isArabic ? 'أخطاء' : 'Mistake';
      case MistakeBucket.unsure:
        return isArabic ? 'غير متأكد' : 'Unsure';
      case MistakeBucket.mastered:
        return isArabic ? 'متقن (تم)' : 'Done';
    }
  }
}

class PersonalMistakeCard {
  const PersonalMistakeCard({
    required this.id,
    required this.sourceTitle,
    required this.fen,
    required this.bestMoveUci,
    required this.playedUci,
    required this.playedSan,
    required this.bestSan,
    required this.explanationAr,
    required this.explanationEn,
    required this.centipawnLoss,
    this.bucket = MistakeBucket.mistake,
    this.repetitions = 0,
    this.points = 0,
    required this.addedAtIso,
    required this.updatedAtIso,
    this.deleted = false,
  });

  final String id;
  final String sourceTitle;
  final String fen;
  final String bestMoveUci;
  final String playedUci;
  final String playedSan;
  final String bestSan;
  final String explanationAr;
  final String explanationEn;
  final int centipawnLoss;
  final MistakeBucket bucket;
  final int repetitions;
  final int points;
  final String addedAtIso;
  final String updatedAtIso;
  final bool deleted;

  String get canonicalKey =>
      ChessMindApiClient.normalizeMistakeKey(fen, bestMoveUci);

  String explanation(bool isArabic) =>
      isArabic && explanationAr.trim().isNotEmpty
          ? explanationAr
          : explanationEn;

  /// Records a review attempt using the 3-box progression (`0..10` pts).
  PersonalMistakeCard recordAttempt(bool solvedCleanly, {String? nowIso}) {
    final ts = nowIso ?? DateTime.now().toUtc().toIso8601String();
    if (!solvedCleanly) {
      return PersonalMistakeCard(
        id: canonicalKey,
        sourceTitle: sourceTitle,
        fen: fen,
        bestMoveUci: bestMoveUci,
        playedUci: playedUci,
        playedSan: playedSan,
        bestSan: bestSan,
        explanationAr: explanationAr,
        explanationEn: explanationEn,
        centipawnLoss: centipawnLoss,
        bucket: MistakeBucket.mistake,
        repetitions: 0,
        points: (points - 2).clamp(0, 10),
        addedAtIso: addedAtIso,
        updatedAtIso: ts,
      );
    }

    final int nextPts;
    if (points < 2) {
      nextPts = 2;
    } else if (points < 4) {
      nextPts = 4;
    } else if (points < 10) {
      nextPts = points + 1;
    } else {
      nextPts = 10;
    }
    final nextBucket =
        nextPts >= 6 ? MistakeBucket.mastered : MistakeBucket.unsure;

    return PersonalMistakeCard(
      id: canonicalKey,
      sourceTitle: sourceTitle,
      fen: fen,
      bestMoveUci: bestMoveUci,
      playedUci: playedUci,
      playedSan: playedSan,
      bestSan: bestSan,
      explanationAr: explanationAr,
      explanationEn: explanationEn,
      centipawnLoss: centipawnLoss,
      bucket: nextBucket,
      repetitions: repetitions + 1,
      points: nextPts,
      addedAtIso: addedAtIso,
      updatedAtIso: ts,
    );
  }

  Map<String, dynamic> toSyncJson() => {
        'id': canonicalKey,
        'source_title': sourceTitle,
        'fen': fen,
        'best_move_uci': bestMoveUci.toLowerCase(),
        'played_uci': playedUci.toLowerCase(),
        'played_san': playedSan,
        'best_san': bestSan,
        'explanation_ar': explanationAr,
        'explanation_en': explanationEn,
        'centipawn_loss': centipawnLoss,
        'bucket': bucket.wireName,
        'repetitions': repetitions,
        'added_at': addedAtIso,
        'updated_at': updatedAtIso,
        'deleted': deleted,
      };

  Map<String, dynamic> toLocalJson() => {
        ...toSyncJson(),
        'points': points,
      };

  factory PersonalMistakeCard.fromJson(Map<String, dynamic> json) {
    final fen = json['fen'] as String? ?? '';
    final bestUci = json['best_move_uci'] as String? ?? '';
    final key = ChessMindApiClient.normalizeMistakeKey(fen, bestUci);
    final bucket = MistakeBucket.fromWire(json['bucket'] as String?);
    final reps = (json['repetitions'] as num?)?.toInt() ?? 0;
    final pts = (json['points'] as num?)?.toInt() ??
        (bucket == MistakeBucket.mastered
            ? 6
            : (bucket == MistakeBucket.unsure ? 3 : 0));
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return PersonalMistakeCard(
      id: key,
      sourceTitle: json['source_title'] as String? ?? 'Game Analysis',
      fen: fen,
      bestMoveUci: bestUci,
      playedUci: json['played_uci'] as String? ?? '',
      playedSan: json['played_san'] as String? ?? '',
      bestSan: json['best_san'] as String? ?? '',
      explanationAr: json['explanation_ar'] as String? ?? '',
      explanationEn: json['explanation_en'] as String? ?? '',
      centipawnLoss: (json['centipawn_loss'] as num?)?.toInt() ?? 0,
      bucket: bucket,
      repetitions: reps,
      points: pts,
      addedAtIso: json['added_at'] as String? ?? nowIso,
      updatedAtIso: json['updated_at'] as String? ?? nowIso,
      deleted: json['deleted'] as bool? ?? false,
    );
  }
}
