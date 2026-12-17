import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../coach/coach_orchestrator.dart';
import '../coach/move_facts.dart';
import '../engine/chess_engine_service.dart';
import '../native/chessmind_rust_bridge.dart';
import 'external_ai_coach_service.dart';

class LocalCoachReply {
  const LocalCoachReply({
    required this.answer,
    required this.engineBadge,
  });

  final String answer;
  final String engineBadge;
}

/// 100% Offline Local Chess Coach powered by native Stockfish NNUE Multi-PV,
/// Rust 64-bit bitboard motif detection (`libchessmind_rs`), and `dartchess`
/// board structure analysis. Requires zero internet, zero server, and zero API keys.
class LocalChessCoachService {
  const LocalChessCoachService(this._engine);

  final ChessEngineService _engine;

  static String _roleAr(Role r, {bool isEgyptian = false}) => switch (r) {
        Role.pawn => isEgyptian ? 'العسكري' : 'البيدق',
        Role.knight => 'الحصان',
        Role.bishop => 'الفيل',
        Role.rook => isEgyptian ? 'الطابية' : 'الرخ',
        Role.queen => 'الوزير',
        Role.king => 'الملك',
      };

  static String _roleEn(Role r) => switch (r) {
        Role.pawn => 'pawn',
        Role.knight => 'knight',
        Role.bishop => 'bishop',
        Role.rook => 'rook',
        Role.queen => 'queen',
        Role.king => 'king',
      };

  static String arMovesCount(int n) {
    if (n == 1) return 'نقلة واحدة';
    if (n == 2) return 'نقلتين';
    if (n >= 3 && n <= 10) return '$n نقلات';
    return '$n نقلة';
  }

  static String enMovesCount(int n) => n == 1 ? '1 move' : '$n moves';

  static List<String> pvToSanList(
    String startFen,
    List<String> uciMoves, {
    int maxPlies = 6,
  }) =>
      CoachBoardFactsBuilder.pvToSanList(
        startFen,
        uciMoves,
        maxPlies: maxPlies,
      );

  static String humanEvalLabel(
    EnginePvLine? topLine,
    String? fallbackEval, {
    required bool isArabic,
  }) {
    final mate = topLine?.mateIn;
    if (mate != null && mate != 0) {
      final n = mate.abs();
      final sideAr = mate > 0 ? 'الأبيض' : 'الأسود';
      final sideEn = mate > 0 ? 'White' : 'Black';
      return isArabic
          ? 'مات خلال ${arMovesCount(n)} لصالح $sideAr'
          : '$sideEn mates in ${enMovesCount(n)}';
    }
    final cp = topLine?.centipawns;
    if (cp != null) {
      if (cp.abs() < 25) {
        return isArabic ? 'موقف متكافئ' : 'Equal position';
      }
      final pawns = (cp.abs() / 100.0).toStringAsFixed(1);
      final sideAr = cp > 0 ? 'للأبيض' : 'للأسود';
      final sideEn = cp > 0 ? 'White' : 'Black';
      return isArabic ? 'أفضلية $sideAr (+$pawns)' : '$sideEn leads (+$pawns)';
    }
    final raw = (fallbackEval ?? '').trim();
    if (raw.isEmpty || raw == '0.0' || raw == '+0.0' || raw == '-0.0') {
      return isArabic ? 'موقف متكافئ' : 'Equal position';
    }
    if (raw.startsWith('#')) {
      return isArabic ? 'فرصة كش مات' : 'Forced checkmate threat';
    }
    final v = double.tryParse(raw);
    if (v != null) {
      if (v.abs() < 0.25) return isArabic ? 'موقف متكافئ' : 'Equal position';
      final sideAr = v > 0 ? 'للأبيض' : 'للأسود';
      final sideEn = v > 0 ? 'White' : 'Black';
      return isArabic
          ? 'أفضلية $sideAr (+${v.abs().toStringAsFixed(1)})'
          : '$sideEn leads (+${v.abs().toStringAsFixed(1)})';
    }
    return raw;
  }

  String _arText(
    bool isEgyptian, {
    required String egy,
    required String fusha,
  }) =>
      isEgyptian ? egy : fusha;

  Future<LocalCoachReply> askOffline({
    required AiCoachPositionContext context,
    required String question,
    required bool isArabic,
    bool isEgyptian = false,
  }) async {
    Position pos;
    try {
      pos = Chess.fromSetup(Setup.parseFen(context.fen));
    } catch (_) {
      return LocalCoachReply(
        answer: isArabic
            ? 'تعذّر قراءة وضعية الرقعة الحالية لتحليلها.'
            : 'Could not parse the current board position.',
        engineBadge: isArabic ? 'مدرب أوفلاين' : 'Offline Coach',
      );
    }

    if (pos.isCheckmate) {
      return LocalCoachReply(
        answer: isArabic
            ? 'الدور انتهى بالفعل بكش مات في هذا الموقف. يمكنك الرجوع نقلة للخلف لاستكشاف أفضل دفاع كان متاحاً.'
            : 'The game is already checkmate in this position. Step back one move to explore the best defensive resource.',
        engineBadge: isArabic ? 'مدرب أوفلاين • Stockfish' : 'Offline • Stockfish',
      );
    }
    if (pos.isStalemate || pos.isInsufficientMaterial) {
      return LocalCoachReply(
        answer: isArabic
            ? 'الموقف تعادل قانوني (طريق مسدود أو عدم كفاية القطع للإماتة).'
            : 'This position is a theoretical draw (stalemate or insufficient mating material).',
        engineBadge: isArabic ? 'مدرب أوفلاين • Stockfish' : 'Offline • Stockfish',
      );
    }

    final lines = await _engine.evaluateMultiPvWithPriority(
      context.fen,
      multiPv: 3,
      depth: _engine.isNativeStockfish ? 11 : 3,
      moveTimeMs: _engine.isNativeStockfish ? 380 : null,
      priority: EnginePriority.high,
    );

    final side = pos.turn;
    final sideAr = side == Side.white ? 'الأبيض' : 'الأسود';
    final sideEn = side == Side.white ? 'White' : 'Black';

    final topLine = lines.isNotEmpty ? lines.first : null;
    final altLine = lines.length > 1 ? lines[1] : null;
    final bestUci = topLine != null && topLine.pv.isNotEmpty
        ? topLine.pv.first
        : null;

    final bestFacts = bestUci != null
        ? moveFactsOf(pos, Move.parse(bestUci))
        : null;
    final Move? bestMoveObj = bestFacts?.move;
    final String? bestSan = bestFacts?.san ?? context.bestMoveSan;
    final Position? afterBest = bestFacts?.after;

    final mainPvSan =
        '\u2066${topLine != null ? CoachBoardFactsBuilder.pvToSanList(pos.fen, topLine.pv, maxPlies: 5).join(' ') : (bestSan ?? '')}\u2069';
    final altPvSan = altLine != null
        ? '\u2066${CoachBoardFactsBuilder.pvToSanList(pos.fen, altLine.pv, maxPlies: 3).join(' ')}\u2069'
        : '';
    final scoreLabel = humanEvalLabel(
      topLine,
      context.evaluationText,
      isArabic: isArabic,
    );

    final undefendedTargets = CoachBoardFactsBuilder.hangingPieces(pos, side)
        .map(
          (h) => isArabic
              ? '${_roleAr(h.role, isEgyptian: isEgyptian)} في ${h.square.name}'
              : '${_roleEn(h.role)} on ${h.square.name}',
        )
        .toList(growable: false);

    // Native Rust tactical motif check on the engine's top move
    String? motifHint;
    if (bestUci != null && afterBest != null && bestMoveObj != null) {
      final canonBest = canonicalEngineUci(pos, bestMoveObj);
      final rust = ChessMindRustBridge.instance.analyzeMove(
        fenBefore: context.fen,
        moveUci: canonBest,
        bestMoveUci: canonBest,
        evalBeforeCp: topLine?.centipawns,
        mateBefore: topLine?.mateIn,
        evalAfterCp: topLine?.centipawns,
        mateAfter: topLine?.mateIn,
      );
      if (rust != null &&
          const {'pin', 'skewer', 'fork', 'sacrifice', 'checkmate'}
              .contains(rust.primaryMotif)) {
        final h = rust.headline(isArabic);
        if (h.isNotEmpty) motifHint = h;
      }
    }

    final enemy = side.opposite;
    final totalPieces = pos.board.pieces.length;
    final playedSan = (context.playedSan ?? '').trim();
    final refLine = context.refutationMoves.take(4).join(' ').trim();
    final qLower = question.toLowerCase();
    final asksThreat = qLower.contains('تهديد') ||
        qLower.contains('دافع') ||
        qLower.contains('threat') ||
        qLower.contains('defend');
    final asksWhy = qLower.contains('لماذا') ||
        qLower.contains('ليه') ||
        qLower.contains('سبب') ||
        qLower.contains('غلط') ||
        qLower.contains('wrong') ||
        qLower.contains('why');
    final asksCastle = qLower.contains('تبييت') ||
        qLower.contains('بيّت') ||
        qLower.contains('أمان الملك') ||
        qLower.contains('castle');
    final asksTrade = qLower.contains('تبديل') ||
        qLower.contains('كسر') ||
        qLower.contains('trade') ||
        qLower.contains('exchange');

    final sentences = <String>[];

    if (playedSan.isNotEmpty &&
        refLine.isNotEmpty &&
        (asksWhy || (!asksCastle && !asksTrade && !asksThreat))) {
      final isoPlayed = '\u2066$playedSan\u2069';
      final isoRef = '\u2066$refLine\u2069';
      sentences.add(
        isArabic
            ? _arText(
                isEgyptian,
                egy: 'نقلة $isoPlayed بتدي الخصم رد مزعج عن طريق $isoRef، وده بيضعف وضعك.',
                fusha: 'نقلة $isoPlayed تمنح الخصم رداً قوياً عبر $isoRef وتُضعف تماسك موقفك.',
              )
            : 'Playing $isoPlayed runs into $isoRef, which undermines your position.',
      );
    }

    if (pos.isCheck) {
      sentences.add(
        isArabic
            ? _arText(
                isEgyptian,
                egy: 'الملك الـ$sideAr دلوقتي تحت كش، فأول حاجة لازم نأمّن الملك بنقلة ${bestSan ?? 'القانونية الأضمن'} ($scoreLabel).',
                fusha: 'الملك $sideAr تحت الكش حالياً، لذا الأولوية الإجبارية هي تأمين الملك عبر ${bestSan ?? 'النقلة القانونية الأضمن'} ($scoreLabel).',
              )
            : '$sideEn is currently in check, so the mandatory priority is resolving the check via ${bestSan ?? 'the safest legal reply'} ($scoreLabel).',
      );
    } else if (asksCastle && bestSan != null) {
      final hasCastle = pos.legalMoves.entries.any(
        (e) =>
            pos.board.roleAt(e.key) == Role.king &&
            e.value.squares.any(
              (toSq) =>
                  (e.key.file - toSq.file).abs() > 1 ||
                  (pos.board.roleAt(toSq) == Role.rook &&
                      pos.board.sideAt(toSq) == side),
            ),
      );
      sentences.add(
        isArabic
            ? (hasCastle
                ? _arText(
                    isEgyptian,
                    egy: 'التبييت متاح هنا، وأدق نقلة بيقترحها المحرك هي $bestSan ($scoreLabel) بالتكملة: $mainPvSan.',
                    fusha: 'التبييت متاح في هذا الموقف، وأدق خيار يقترحه المحرك هو $bestSan ($scoreLabel) بالتكملة: $mainPvSan.',
                  )
                : _arText(
                    isEgyptian,
                    egy: 'التبييت مش متاح حالياً، والأضمن لحماية الملك ونشاط القطع هو $bestSan ($scoreLabel).',
                    fusha: 'التبييت غير متاح حالياً، وأفضل خيار للحفاظ على أمان الملك ونشاط القطع هو $bestSan ($scoreLabel).',
                  ))
            : (hasCastle
                ? 'Castling is legal here; Stockfish recommends $bestSan ($scoreLabel), continuing ($mainPvSan).'
                : 'Castling is not currently available; the cleanest move for king safety and coordination is $bestSan ($scoreLabel).'),
      );
    } else if (asksTrade && bestSan != null && bestMoveObj != null) {
      final isCapBest = bestMoveObj is NormalMove &&
          pos.board.roleAt(bestMoveObj.to) != null &&
          pos.board.sideAt(bestMoveObj.to) == enemy;
      sentences.add(
        isArabic
            ? (isCapBest
                ? _arText(
                    isEgyptian,
                    egy: 'التكسير بنقلة $bestSan مناسب هنا ($scoreLabel) وهيكمل كالتالي: $mainPvSan.',
                    fusha: 'التكسير أو الأخذ عبر $bestSan مناسب هنا ($scoreLabel) بالتكملة: $mainPvSan.',
                  )
                : _arText(
                    isEgyptian,
                    egy: 'بلاش تستعجل في التكسير دلوقتي؛ إنك تحافظ على الضغط بنقلة $bestSan أقوى ($scoreLabel).',
                    fusha: 'لا تستعجل التبديل الآن؛ إبقاء الضغط عبر $bestSan أفضل للموقف ($scoreLabel).',
                  ))
            : (isCapBest
                ? 'Initiating the capture/exchange with $bestSan works cleanly here ($scoreLabel), continuing ($mainPvSan).'
                : 'Avoid rushing into trades right now; keeping tension with $bestSan is stronger ($scoreLabel).'),
      );
    } else if (asksThreat) {
      if (undefendedTargets.isNotEmpty) {
        sentences.add(
          isArabic
              ? _arText(
                  isEgyptian,
                  egy: 'أكتر حاجة محتاجة تركيزك دلوقتي إن ${undefendedTargets.take(2).join(' و')} مهددين ومش محميين كفاية.',
                  fusha: 'أخطر نقطة تحتاج انتباهك الآن هي تعرّض ${undefendedTargets.take(2).join(' و')} للهجوم دون حماية كافية.',
                )
              : 'The most urgent tactical danger right now is pressure against your undefended ${undefendedTargets.take(2).join(' and ')}.',
        );
      } else {
        sentences.add(
          isArabic
              ? _arText(
                  isEgyptian,
                  egy: 'مافيش قطعة واقعة مباشرة دلوقتي، فالأهم نراقب نشاط قطع الخصم نحو الوسط والملك.',
                  fusha: 'لا توجد قطعة معلقة مباشرة حالياً، والخصم يسعى لزيادة ضغط قطعه على الوسط وجناح الملك.',
                )
              : 'You have no immediately hanging pieces, so watch for your opponent activating pieces toward the center and king.',
        );
      }
      if (bestSan != null && bestSan.isNotEmpty) {
        sentences.add(
          isArabic
              ? _arText(
                  isEgyptian,
                  egy: 'أفضل رد دفاعي ونشط بيقترحه المحرك هو $bestSan والتكملة هي ($mainPvSan) — $scoreLabel.',
                  fusha: 'أفضل رد دفاعي ونشط يقترحه المحرك هو $bestSan متبوعاً بالتكملة ($mainPvSan) — $scoreLabel.',
                )
              : 'The cleanest active defense recommended by Stockfish is $bestSan, continuing ($mainPvSan) ($scoreLabel).',
        );
      }
    } else if (asksWhy && bestSan != null && bestMoveObj != null) {
      String reasonAr = _arText(
        isEgyptian,
        egy: 'بتنظم القطع بشكل ممتاز وبتسيطر على المربعات المهمة',
        fusha: 'تمنحك أفضل تنسيق للقطع وتسيطر على المربعات المهمة',
      );
      String reasonEn = 'maximizes piece coordination and controls key squares';
      final topMate = topLine?.mateIn;
      if (bestFacts?.isMate == true) {
        reasonAr = _arText(
          isEgyptian,
          egy: 'بتخلص الجيم فوراً بكش مات إجباري',
          fusha: 'تنهي الدور فوراً بكش مات إجباري',
        );
        reasonEn = 'delivers immediate checkmate';
      } else if (topMate != null &&
          ((side == Side.white && topMate > 0) ||
              (side == Side.black && topMate < 0))) {
        final m = topMate.abs();
        reasonAr = _arText(
          isEgyptian,
          egy: 'بتبدأ سلسلة إجبارية بتنتهي بكش مات في ${arMovesCount(m)}',
          fusha: 'تبدأ سلسلة إجبارية تنتهي بكش مات في ${arMovesCount(m)}',
        );
        reasonEn = 'starts a forced mating net in ${enMovesCount(m)}';
      } else if (bestFacts != null) {
        if (bestFacts.isCastling) {
          reasonAr = _arText(
            isEgyptian,
            egy: 'بتأمّن الملك بالتبييت وتدخل الطابية في اللعب',
            fusha: 'تؤمّن الملك عبر التبييت وتفعّل الرخ نحو الوسط',
          );
          reasonEn = 'secures the king by castling and brings the rook toward the center';
        } else if (bestFacts.captured != null) {
          final capNameAr = _roleAr(bestFacts.captured!, isEgyptian: isEgyptian);
          final capSq = bestFacts.capturedSquare?.name ?? bestFacts.move.to.name;
          reasonAr = _arText(
            isEgyptian,
            egy: 'بتكسب قطعة أو بتشيل مدافع مهم ($capNameAr في $capSq)',
            fusha: 'تكسب تفوقاً بالقطع أو تزيل مدافعاً مهماً ($capNameAr في $capSq)',
          );
          reasonEn = 'wins key material or removes an important defender (${_roleEn(bestFacts.captured!)} on $capSq)';
        } else if (bestFacts.givesCheck) {
          reasonAr = _arText(
            isEgyptian,
            egy: 'بتدي كش مباشر يكسبك وقت وضغط على ملك الخصم',
            fusha: 'توجه كشاً مباشراً يكسب وقتاً هجومياً ويضغط على الملك',
          );
          reasonEn = 'gives check with tempo, forcing concessions from the enemy king';
        } else if (bestFacts.attacked != null && bestFacts.attackedSquare != null) {
          final atkAr = _roleAr(bestFacts.attacked!, isEgyptian: isEgyptian);
          final atkSq = bestFacts.attackedSquare!.name;
          reasonAr = _arText(
            isEgyptian,
            egy: 'بتهدد $atkAr في $atkSq وبتكسب مبادرة في الهجوم',
            fusha: 'تضغط على $atkAr في $atkSq وتنتزع المبادرة',
          );
          reasonEn = 'targets the ${_roleEn(bestFacts.attacked!)} on $atkSq while seizing the initiative';
        } else if (const {Square.d4, Square.e4, Square.d5, Square.e5}
            .contains(bestFacts.move.to)) {
          reasonAr = _arText(
            isEgyptian,
            egy: 'بتسيطر على وسط الرقعة وتفتح خطوط للقطع بتاعتك',
            fusha: 'تثبّت السيطرة المباشرة على وسط الرقعة وتفتح خطوط الانتشار',
          );
          reasonEn = 'claims central space directly and opens lines for your pieces';
        }
      }
      sentences.add(
        isArabic
            ? _arText(
                isEgyptian,
                egy: 'نقلة $bestSan هي الأقوى هنا ($scoreLabel) عشان $reasonAr${motifHint != null ? ' ($motifHint)' : ''}.',
                fusha: 'نقلة $bestSan هي الأقوى هنا ($scoreLabel) لأنها $reasonAr${motifHint != null ? ' ($motifHint)' : ''}.',
              )
            : '$bestSan is the strongest choice here ($scoreLabel) because it $reasonEn${motifHint != null ? ' ($motifHint)' : ''}.',
      );
      if (mainPvSan.isNotEmpty) {
        sentences.add(
          isArabic
              ? _arText(
                  isEgyptian,
                  egy: 'التكملة المتوقعة بعدها: $mainPvSan.',
                  fusha: 'التكملة الرئيسية المتوقعة: $mainPvSan.',
                )
              : 'Expected principal continuation: $mainPvSan.',
        );
      }
    } else {
      // Strategic plan + top candidate moves
      if (bestSan != null && bestSan.isNotEmpty) {
        final isolatedBest = '\u2066$bestSan\u2069';
        sentences.add(
          isArabic
              ? _arText(
                  isEgyptian,
                  egy: 'أحسن نقلة لـ$sideAr هنا هي $isolatedBest ($scoreLabel)، والتكملة: $mainPvSan.',
                  fusha: 'أفضل نقلة لـ$sideAr في هذا الموقف هي $isolatedBest ($scoreLabel)، مع التكملة: $mainPvSan.',
                )
              : 'The top move for $sideEn here is $bestSan ($scoreLabel), following the main line: $mainPvSan.',
        );
      }
      if (undefendedTargets.isNotEmpty) {
        sentences.add(
          isArabic
              ? _arText(
                  isEgyptian,
                  egy: 'خلي بالك الأول تحمي ${undefendedTargets.first} قبل ما تندفع في الهجوم.',
                  fusha: 'انتبه أولاً لحماية ${undefendedTargets.first} قبل التوسع الهجومي.',
                )
              : 'Take care of your undefended ${undefendedTargets.first} first before overextending.',
        );
      } else if (totalPieces >= 26) {
        sentences.add(
          isArabic
              ? _arText(
                  isEgyptian,
                  egy: 'ركّز دلوقتي على إكمال انتشار الحصان والفيل وتأمين الملك واللعب على الوسط.',
                  fusha: 'التركيز هنا على إكمال انتشار القطع الخفيفة وتأمين الملك والسيطرة على الوسط.',
                )
              : 'Focus on completing minor-piece development, castling to safety, and contesting the center.',
        );
      } else if (totalPieces <= 12) {
        sentences.add(
          isArabic
              ? _arText(
                  isEgyptian,
                  egy: 'في النهاية دي: قرّب الملك ناحية الوسط وساند العساكر السالكة.',
                  fusha: 'في النهاية الآن: فعّل الملك نحو الوسط وساند البيادق السالكة.',
                )
              : 'In the endgame: activate your king toward the center and support passed pawns.',
        );
      } else {
        sentences.add(
          isArabic
              ? _arText(
                  isEgyptian,
                  egy: 'حسّن مكان أقل قطعة عندك بتلعب واستغل الأعمدة المفتوحة${motifHint != null ? ' ($motifHint)' : ''}.',
                  fusha: 'حسّن تمركز أقل قطعك نشاطاً واستثمر الأعمدة المفتوحة${motifHint != null ? ' ($motifHint)' : ''}.',
                )
              : 'Improve your least active piece and contest open files${motifHint != null ? ' ($motifHint)' : ''}.',
        );
      }
    }

    if (altPvSan.isNotEmpty && altLine != null) {
      sentences.add(
        isArabic
            ? _arText(
                isEgyptian,
                egy: 'اختيار تاني قوي ممكن تفكر فيه: $altPvSan (${altLine.scoreLabel()}).',
                fusha: 'بديل قوي يمكن دراسته أيضاً: $altPvSan (${altLine.scoreLabel()}).',
              )
            : 'Playable second candidate worth considering: $altPvSan (${altLine.scoreLabel()}).',
      );
    }

    final badge = _engine.isNativeStockfish
        ? (isArabic ? 'مدرب محلي • Stockfish NNUE' : 'Local Coach • Stockfish NNUE')
        : (isArabic ? 'مدرب محلي • أوفلاين' : 'Local Offline Coach');

    return LocalCoachReply(
      answer: sentences.join(' '),
      engineBadge: badge,
    );
  }
}

final localChessCoachProvider = Provider<LocalChessCoachService>(
  (ref) => LocalChessCoachService(ref.watch(chessEngineProvider)),
);
