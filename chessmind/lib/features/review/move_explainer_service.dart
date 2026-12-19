import 'package:dartchess/dartchess.dart';

import '../../core/coach/coach_text.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/native/chessmind_rust_bridge.dart';
import 'game_review_service.dart';
import 'mistake_why_service.dart';
import 'review_confidence.dart';

class MoveExplainerService {
  const MoveExplainerService._();

  /// Explanation of [move].
  ///
  /// Judged moves (inaccuracy / mistake / blunder / brilliant) obey the
  /// confidence rule: when [confidence] (default: the move's own) is not
  /// confident, only the neutral "Both moves are close / The engine isn't
  /// sure" text is given. Confident errors are explained from engine facts
  /// ([MistakeWhyService]); [punishPv] / [bestPv] may supply deeper engine
  /// lines than the ones stored in the review.
  static String explain(
    AnalyzedMove move, {
    required bool isArabic,
    String? openingName,
    CoachRegister? register,
    VerdictConfidence? confidence,
    List<String>? punishPv,
    List<String>? bestPv,
  }) {
    final reg = register ??
        (isArabic ? CoachRegister.fusha : CoachRegister.english);
    final conf = confidence ?? move.confidence;
    if (ReviewConfidence.isJudgement(move.classification) &&
        conf != VerdictConfidence.confident) {
      return ReviewConfidence.explanation(
        conf,
        reg,
        playedSan: move.san,
        bestSan: bestSanOf(move),
        cpLoss: move.centipawnLoss,
        depth: move.evalBefore.depth < move.evalAfter.depth
            ? move.evalBefore.depth
            : move.evalAfter.depth,
      );
    }
    if (move.isError) {
      return explainError(move, reg, punishPv: punishPv, bestPv: bestPv);
    }
    return _explainClassic(move, isArabic: isArabic, openingName: openingName);
  }

  /// Evidence-based "why" of a confident error: the verdict, the punishing
  /// reply and what it wins, then the better move with its idea and the
  /// evaluations. Sentences whose fact can't be established are left out.
  static String explainError(
    AnalyzedMove move,
    CoachRegister reg, {
    List<String>? punishPv,
    List<String>? bestPv,
  }) {
    final facts =
        MistakeWhyService.compute(move, punishPv: punishPv, bestPv: bestPv);
    final parts = <String>[MistakeWhyText.lead(move, reg)];
    if (facts != null) parts.addAll(MistakeWhyText.sentences(move, facts, reg));
    return parts.where((p) => p.trim().isNotEmpty).join(' ');
  }

  /// SAN of the engine's best move when it differs from the played move.
  static String? bestSanOf(AnalyzedMove move) {
    final bestUci = move.bestMoveUci;
    if (bestUci == null) return null;
    try {
      final Position pos = Chess.fromSetup(Setup.parseFen(move.fenBefore));
      if (isSameMove(pos, bestUci, move.uci)) return null;
      final parsed = Move.parse(bestUci);
      if (parsed == null) return null;
      final norm = parsed is NormalMove ? pos.normalizeMove(parsed) : parsed;
      if (!pos.isLegal(norm)) return null;
      return pos.makeSan(norm).$2;
    } catch (_) {
      return null;
    }
  }

  static String _explainClassic(
    AnalyzedMove move, {
    required bool isArabic,
    String? openingName,
  }) {
    final analysis = _analyzeMovePosition(move);
    final bestSan = analysis.bestSan;

    final base = switch (move.classification) {
      MoveClassification.book => _explainBook(
          move,
          isArabic: isArabic,
          openingName: openingName,
          isCastle: analysis.isCastle,
          isKingsideCastle: analysis.isKingsideCastle,
        ),
      MoveClassification.brilliant =>
        _explainBrilliant(move, analysis, isArabic: isArabic),
      MoveClassification.great =>
        _explainGreat(move, analysis, isArabic: isArabic),
      MoveClassification.best => _explainBest(move, analysis, isArabic: isArabic),
      MoveClassification.good =>
        _explainGood(move, analysis, bestSan: bestSan, isArabic: isArabic),
      MoveClassification.inaccuracy ||
      MoveClassification.mistake ||
      MoveClassification.blunder =>
        '',
    };

    // Enrich with native Rust 64-bit bitboard motif detection (pin/skewer/fork/sacrifice).
    final rust = ChessMindRustBridge.instance.analyzeMove(
      fenBefore: move.fenBefore,
      moveUci: move.uci,
      bestMoveUci: move.bestMoveUci ?? '',
      evalBeforeCp: move.evalBefore.centipawns,
      mateBefore: move.evalBefore.mateIn,
      evalAfterCp: move.evalAfter.centipawns,
      mateAfter: move.evalAfter.mateIn,
      isBook: move.classification == MoveClassification.book,
    );
    final out = (rust != null &&
            const {'pin', 'skewer', 'sacrifice'}.contains(rust.primaryMotif) &&
            rust.headline(isArabic).isNotEmpty &&
            !base.contains(rust.headline(isArabic)))
        ? '$base (${rust.headline(isArabic)})'
        : base;
    return isArabic ? _isolateArabicSan(out) : out;
  }

  static final RegExp _sanBiDiRegex = RegExp(
    r'(?<![A-Za-z0-9\u2066])(?:O-O-O|O-O|[KQRBN]?[a-h]?[1-8]?x?[a-h][1-8](?:=[QRBN])?[+#]?)(?![A-Za-z0-9\u2069])',
  );

  static String _isolateArabicSan(String text) => text.replaceAllMapped(
    _sanBiDiRegex,
    (m) => '\u2066${m.group(0)}\u2069',
  );

  static _PositionFacts _analyzeMovePosition(AnalyzedMove move) {
    try {
      final Position posBefore = Chess.fromSetup(Setup.parseFen(move.fenBefore));
      final Position posAfter = Chess.fromSetup(Setup.parseFen(move.fenAfter));

      final isCheckmate = posAfter.isCheckmate;
      final isCheck = !isCheckmate && posAfter.isCheck;

      bool isCastle = false;
      bool isKingsideCastle = false;
      bool isEnPassant = false;
      Role? capturedRole;
      Role? promotedRole;
      Role? movedRole;
      Square? destSquare;

      bool isCenterControl = false;
      bool isDevelopment = false;

      if (move.move is NormalMove) {
        final nm = move.move as NormalMove;
        destSquare = nm.to;
        final pieceBefore = posBefore.board.pieceAt(nm.from);
        final targetBefore = posBefore.board.pieceAt(nm.to);

        movedRole = pieceBefore?.role;
        promotedRole = nm.promotion;

        const centerSquares = {Square.d4, Square.e4, Square.d5, Square.e5};
        if (centerSquares.contains(nm.to)) {
          isCenterControl = true;
        }
        final backRank = move.moverSide == Side.white ? Rank.first : Rank.eighth;
        if ((movedRole == Role.knight || movedRole == Role.bishop) &&
            nm.from.rank == backRank &&
            nm.to.rank != backRank &&
            move.ply <= 24) {
          isDevelopment = true;
        }

        if (pieceBefore?.role == Role.king &&
            (nm.from.file - nm.to.file).abs() > 1) {
          isCastle = true;
          isKingsideCastle = nm.to.file > nm.from.file;
        } else if (move.san.startsWith('O-O')) {
          isCastle = true;
          isKingsideCastle = !move.san.startsWith('O-O-O');
        }

        if (pieceBefore?.role == Role.pawn &&
            nm.from.file != nm.to.file &&
            targetBefore == null) {
          isEnPassant = true;
          capturedRole = Role.pawn;
        } else if (targetBefore != null) {
          capturedRole = targetBefore.role;
        }
      }

      // Check missed forced checkmate or allowed forced checkmate.
      final int? mateBefore = move.evalBefore.mateIn;
      final int? mateAfter = move.evalAfter.mateIn;
      final bool moverHadMate = mateBefore != null &&
          (move.moverSide == Side.white ? mateBefore > 0 : mateBefore < 0);
      final bool moverHasMateAfter = mateAfter != null &&
          (move.moverSide == Side.white ? mateAfter > 0 : mateAfter < 0);
      final bool missedForcedMate = moverHadMate && !moverHasMateAfter && !isCheckmate;

      final bool opponentHadMate = mateBefore != null &&
          (move.moverSide == Side.white ? mateBefore < 0 : mateBefore > 0);
      final bool opponentHasMateAfter = mateAfter != null &&
          (move.moverSide == Side.white ? mateAfter < 0 : mateAfter > 0);
      final bool allowedForcedMate = !opponentHadMate && opponentHasMateAfter;

      // Detect hanging friendly pieces after the move.
      final enemy = move.moverSide.opposite;
      final hangingAfter = _findMostValuableHangingPiece(
        posAfter.board,
        owner: move.moverSide,
        attacker: enemy,
        prioritySquare: destSquare,
        boardBefore: posBefore.board,
      );

      // Detect fork / double attack created by the moved piece.
      final forkTargets = _findForkTargets(
        posAfter.board,
        moverSide: move.moverSide,
        destSquare: destSquare,
        isCheck: isCheck,
      );

      // Compute exact SAN for bestMoveUci on posBefore.
      String? bestSan;
      final bestUci = move.bestMoveUci;
      if (bestUci != null && !isSameMove(posBefore, bestUci, move.uci)) {
        final parsedBest = Move.parse(bestUci);
        if (parsedBest != null) {
          final normBest =
              parsedBest is NormalMove ? posBefore.normalizeMove(parsedBest) : parsedBest;
          if (posBefore.isLegal(normBest)) {
            final (_, san) = posBefore.makeSan(normBest);
            bestSan = san;
          }
        }
      }

      // Detect open file claimed by rook/queen and friendly hanging piece saved.
      bool claimedOpenFile = false;
      bool savedHangingPiece = false;
      if (move.move is NormalMove) {
        final nm = move.move as NormalMove;
        if (movedRole == Role.rook || movedRole == Role.queen) {
          var hasOwnPawn = false;
          for (final sq in posAfter.board.bySide(move.moverSide).intersect(posAfter.board.pawns).squares) {
            if (sq.file == nm.to.file) {
              hasOwnPawn = true;
              break;
            }
          }
          claimedOpenFile = !hasOwnPawn;
        }
        final wasHanging = _isSquareHanging(
          posBefore.board,
          nm.from,
          move.moverSide,
          enemy,
        );
        final isNowHanging = _isSquareHanging(
          posAfter.board,
          nm.to,
          move.moverSide,
          enemy,
        );
        savedHangingPiece = wasHanging && !isNowHanging && (movedRole != Role.pawn);
      }

      return _PositionFacts(
        isCheckmate: isCheckmate,
        isCheck: isCheck,
        isCastle: isCastle,
        isKingsideCastle: isKingsideCastle,
        isEnPassant: isEnPassant,
        isCenterControl: isCenterControl,
        isDevelopment: isDevelopment,
        claimedOpenFile: claimedOpenFile,
        savedHangingPiece: savedHangingPiece,
        capturedRole: capturedRole,
        promotedRole: promotedRole,
        movedRole: movedRole,
        missedForcedMate: missedForcedMate,
        allowedForcedMate: allowedForcedMate,
        hangingPiece: hangingAfter,
        forkTargets: forkTargets,
        bestSan: bestSan,
      );
    } catch (_) {
      return const _PositionFacts();
    }
  }

  static _HangingPieceInfo? _findMostValuableHangingPiece(
    Board boardAfter, {
    required Side owner,
    required Side attacker,
    required Square? prioritySquare,
    required Board boardBefore,
  }) {
    _HangingPieceInfo? best;
    for (final sq in boardAfter.bySide(owner).squares) {
      final role = boardAfter.roleAt(sq);
      if (role == null || role == Role.king) continue;

      final value = _roleValue(role);
      // Only highlight minor/major pieces, or the just-moved pawn if undefended.
      if (value < 3 && sq != prioritySquare) continue;

      final attackers = boardAfter.attacksTo(sq, attacker);
      if (attackers.isEmpty) continue;

      final defenders = boardAfter.attacksTo(sq, owner);
      final minAttacker = _minRoleValue(boardAfter, attackers);
      final isHanging = defenders.isEmpty || minAttacker < value;
      if (!isHanging) continue;

      final isMovedSquare = sq == prioritySquare;
      final wasHangingBefore = _isSquareHanging(boardBefore, sq, owner, attacker);
      final priorityScore =
          value * 100 + (isMovedSquare ? 30 : 0) + (!wasHangingBefore ? 15 : 0);

      if (best == null || priorityScore > best.score) {
        best = _HangingPieceInfo(
          role: role,
          square: sq,
          isMovedPiece: isMovedSquare,
          score: priorityScore,
        );
      }
    }
    return best;
  }

  static bool _isSquareHanging(
    Board board,
    Square sq,
    Side owner,
    Side attacker,
  ) {
    final piece = board.pieceAt(sq);
    if (piece == null || piece.color != owner || piece.role == Role.king) {
      return false;
    }
    final attackers = board.attacksTo(sq, attacker);
    if (attackers.isEmpty) return false;
    final defenders = board.attacksTo(sq, owner);
    return defenders.isEmpty || _minRoleValue(board, attackers) < _roleValue(piece.role);
  }

  static List<Role> _findForkTargets(
    Board boardAfter, {
    required Side moverSide,
    required Square? destSquare,
    required bool isCheck,
  }) {
    if (destSquare == null) return const [];
    final movedPiece = boardAfter.pieceAt(destSquare);
    if (movedPiece == null || movedPiece.color != moverSide) return const [];

    final enemy = moverSide.opposite;
    final attacked = attacks(movedPiece, destSquare, boardAfter.occupied) &
        boardAfter.bySide(enemy);

    final nonKingTargets = <Role>[];
    final movedVal = _roleValue(movedPiece.role);

    for (final sq in attacked.squares) {
      final role = boardAfter.roleAt(sq);
      if (role == null || role == Role.king) continue;

      final targetVal = _roleValue(role);
      final enemyDefenders = boardAfter.attacksTo(sq, enemy);
      final isUndefended = enemyDefenders.isEmpty;
      final isHigherValue = targetVal > movedVal;

      if (role != Role.pawn || isUndefended) {
        if (isUndefended || isHigherValue || targetVal >= 3) {
          nonKingTargets.add(role);
        }
      }
    }

    if (nonKingTargets.length >= 2) {
      return nonKingTargets;
    }
    if (isCheck && nonKingTargets.isNotEmpty) {
      return [Role.king, ...nonKingTargets];
    }
    return const [];
  }

  static int _minRoleValue(Board board, SquareSet squares) {
    var minVal = 999;
    for (final sq in squares.squares) {
      final role = board.roleAt(sq);
      if (role != null) {
        final v = _roleValue(role);
        if (v < minVal) minVal = v;
      }
    }
    return minVal;
  }

  static int _roleValue(Role role) {
    switch (role) {
      case Role.pawn:
        return 1;
      case Role.knight:
        return 3;
      case Role.bishop:
        return 3;
      case Role.rook:
        return 5;
      case Role.queen:
        return 9;
      case Role.king:
        return 100;
    }
  }

  static String _pieceNameAr(Role role) {
    switch (role) {
      case Role.pawn:
        return 'البيدق';
      case Role.knight:
        return 'الحصان';
      case Role.bishop:
        return 'الفيل';
      case Role.rook:
        return 'الرخ';
      case Role.queen:
        return 'الوزير';
      case Role.king:
        return 'الملك';
    }
  }

  static String _pieceNameEn(Role role) {
    switch (role) {
      case Role.pawn:
        return 'pawn';
      case Role.knight:
        return 'knight';
      case Role.bishop:
        return 'bishop';
      case Role.rook:
        return 'rook';
      case Role.queen:
        return 'queen';
      case Role.king:
        return 'king';
    }
  }

  static String _explainBook(
    AnalyzedMove move, {
    required bool isArabic,
    required String? openingName,
    required bool isCastle,
    required bool isKingsideCastle,
  }) {
    final cleanOpening = openingName?.trim();
    if (cleanOpening != null && cleanOpening.isNotEmpty) {
      return isArabic
          ? 'نقلة افتتاحية قياسية (${move.san}) ضمن افتتاح $cleanOpening، تساهم في الانتشار السليم والسيطرة على الوسط.'
          : 'Standard book move (${move.san}) in the $cleanOpening, developing cleanly and contesting the center.';
    }
    if (isCastle) {
      final sideAr = isKingsideCastle ? 'جهة الملك' : 'جهة الوزير';
      final sideEn = isKingsideCastle ? 'kingside' : 'queenside';
      return isArabic
          ? 'تبييت كتابي سليم على $sideAr يؤمّن الملك ويُدخل الرخ في اللعب.'
          : 'Sound theoretical $sideEn castling, tucking the king to safety and activating the rook.';
    }
    return isArabic
        ? 'نقلة افتتاحية قياسية (${move.san}) تحافظ على توازن الوسط وتساعد على انتشار القطع بسرعة.'
        : 'Solid opening book move (${move.san}) that contests the center and supports smooth development.';
  }

  static String _explainBrilliant(
    AnalyzedMove move,
    _PositionFacts f, {
    required bool isArabic,
  }) {
    if (f.isCheckmate) {
      return isArabic
          ? 'نقلة عبقرية حاسمة (${move.san}) تُنهي المباراة بكش مات رائع!'
          : 'Brilliant finishing blow (${move.san}) that delivers a decisive checkmate!';
    }
    if (f.forkTargets.length >= 2) {
      return isArabic
          ? 'نقلة عبقرية (${move.san}) تصنع شوكة مزدوجة حاسمة وتفرض أفضلية ساحقة.'
          : 'Brilliant tactical strike (${move.san}) creating a devastating double attack.';
    }
    if (f.capturedRole != null || f.isCheck) {
      return isArabic
          ? 'نقلة عبقرية (${move.san})! تضحية أو ضربة تكتيكية دقيقة تحطّم دفاع الخصم.'
          : 'Brilliant move (${move.san})! A razor-sharp tactical shot that shatters the opponent\'s defense.';
    }
    return isArabic
        ? 'نقلة عبقرية (${move.san})! رؤية عميقة للموقف تمنحك اليد العليا في المباراة.'
        : 'Brilliant move (${move.san})! Deep positional and tactical insight that seizes a winning edge.';
  }

  static String _explainGreat(
    AnalyzedMove move,
    _PositionFacts f, {
    required bool isArabic,
  }) {
    final gapCp = move.secondBestGapCp;
    final gapText = gapCp != null ? (gapCp / 100.0).toStringAsFixed(1) : null;
    if (f.isCheckmate) {
      return isArabic
          ? 'نقلة حاسمة (${move.san}) — تنهي المباراة بكش مات فوري!'
          : 'Great finishing move (${move.san}) — delivers immediate checkmate!';
    }
    if (f.forkTargets.length >= 2) {
      final targetsAr = f.forkTargets.take(2).map(_pieceNameAr).join(' و');
      final targetsEn = f.forkTargets.take(2).map(_pieceNameEn).join(' and ');
      return isArabic
          ? 'نقلة حاسمة (${move.san})! الضربة الوحيدة التي تصنع شوكة على $targetsAr.'
          : 'Great move (${move.san})! The sole tactic that forks the $targetsEn.';
    }
    if (f.savedHangingPiece && f.movedRole != null) {
      final pAr = _pieceNameAr(f.movedRole!);
      final pEn = _pieceNameEn(f.movedRole!);
      return isArabic
          ? 'نقلة حاسمة (${move.san})! تنقذ $pAr من التهديد وتحافظ على تفوقك${gapText != null ? ' بفارق $gapText بيدق عن البديل الثاني' : ''}.'
          : 'Great move (${move.san})! Rescues your $pEn and preserves your edge${gapText != null ? ' by $gapText pawns over any alternative' : ''}.';
    }
    if (gapText != null) {
      return isArabic
          ? 'نقلة حاسمة (${move.san}) — الخيار الوحيد الذي يحافظ على الموقف بفارق $gapText بيدق عن أقرب بديل.'
          : 'Great move (${move.san}) — the only move keeping the position together by $gapText pawns over the runner-up.';
    }
    return isArabic
        ? 'نقلة حاسمة (${move.san}) — الوحيدة التي تحفظ الأفضلية في موقف حرج.'
        : 'Great move (${move.san}) — the critical resource holding your advantage.';
  }

  static String _explainBest(
    AnalyzedMove move,
    _PositionFacts f, {
    required bool isArabic,
  }) {
    if (f.isCheckmate) {
      return isArabic
          ? 'أفضل نقلة (${move.san}) — كش مات فوري يحسم المباراة لصالحك.'
          : 'Best move (${move.san}) — delivers immediate checkmate to win the game.';
    }
    if (f.forkTargets.length >= 2) {
      final targetsAr = f.forkTargets.take(2).map(_pieceNameAr).join(' و');
      final targetsEn = f.forkTargets.take(2).map(_pieceNameEn).join(' and ');
      return isArabic
          ? 'أفضل نقلة! ${move.san} تفرض شوكة قوية تهاجم $targetsAr في وقت واحد.'
          : 'Best move! ${move.san} launches a powerful fork attacking the $targetsEn simultaneously.';
    }
    if (f.savedHangingPiece && f.movedRole != null) {
      final pAr = _pieceNameAr(f.movedRole!);
      final pEn = _pieceNameEn(f.movedRole!);
      return isArabic
          ? 'أفضل نقلة (${move.san}) — تنقذ $pAr المهدد وتحافظ على تماسك الموقف.'
          : 'Best move (${move.san}) — saves your threatened $pEn and keeps the position solid.';
    }
    if (f.promotedRole != null) {
      final promoAr = _pieceNameAr(f.promotedRole!);
      final promoEn = _pieceNameEn(f.promotedRole!);
      return isArabic
          ? 'أفضل نقلة! الترقية إلى $promoAr (${move.san}) تمنحك تفوقاً حاسماً.'
          : 'Best move! Promoting to a $promoEn (${move.san}) secures a decisive advantage.';
    }
    if (f.isCastle) {
      final sideAr = f.isKingsideCastle ? 'القصير' : 'الطويل';
      final sideEn = f.isKingsideCastle ? 'kingside' : 'queenside';
      return isArabic
          ? 'أفضل نقلة! التبييت $sideAr (${move.san}) يحمي الملك ويربط الرخاخ بفاعلية.'
          : 'Best move! Castling $sideEn (${move.san}) safeguards your king and connects the rooks.';
    }
    if (f.isCheck && f.capturedRole != null) {
      final capAr = _pieceNameAr(f.capturedRole!);
      final capEn = _pieceNameEn(f.capturedRole!);
      return isArabic
          ? 'أفضل نقلة! أخذ $capAr مع كش (${move.san}) يُبقي المبادرة بيدك.'
          : 'Best move! Capturing the $capEn with check (${move.san}) keeps full initiative.';
    }
    if (f.isCheck) {
      return isArabic
          ? 'أفضل نقلة! الكش الدقيق (${move.san}) يقيّد حركة ملك الخصم ويزيد الضغط.'
          : 'Best move! The accurate check (${move.san}) restricts the enemy king and builds pressure.';
    }
    if (f.capturedRole != null) {
      final capAr = _pieceNameAr(f.capturedRole!);
      final capEn = _pieceNameEn(f.capturedRole!);
      final epNoteAr = f.isEnPassant ? ' بالمرور' : '';
      final epNoteEn = f.isEnPassant ? ' en passant' : '';
      return isArabic
          ? 'أفضل نقلة! أخذ $capAr$epNoteAr (${move.san}) يحقق مكسباً واضحاً في الموقف.'
          : 'Best move! Capturing the $capEn$epNoteEn (${move.san}) secures a clean advantage.';
    }
    if (f.isDevelopment && f.movedRole != null) {
      final pAr = _pieceNameAr(f.movedRole!);
      final pEn = _pieceNameEn(f.movedRole!);
      return isArabic
          ? 'ممتاز! إخراج $pAr مبكراً (${move.san}) ينشّط قطعك ويجهّزك للتبييت بسرعة.'
          : 'Great choice! Developing your $pEn early (${move.san}) activates your army and prepares castling.';
    }
    if (f.claimedOpenFile && f.movedRole != null) {
      final pAr = _pieceNameAr(f.movedRole!);
      final pEn = _pieceNameEn(f.movedRole!);
      return isArabic
          ? 'أفضل نقلة (${move.san}) — $pAr يسيطر على عمود مفتوح ويزيد الضغط على معسكر الخصم.'
          : 'Best move (${move.san}) — puts your $pEn on an open file to build pressure.';
    }
    if (f.isCenterControl) {
      return isArabic
          ? 'نقلة ذكية (${move.san}) تفرض سيطرتك على مربعات الوسط وتضيّق المساحة على الخصم.'
          : 'Smart move (${move.san}) seizing the center and cramping your opponent\'s pieces.';
    }
    return isArabic
        ? 'أفضل نقلة (${move.san}) — تحافظ على تناسق قطعك وتمنع تهديدات الخصم.'
        : 'Best move (${move.san}) — keeps your pieces coordinated and neutralizes threats.';
  }

  static String _explainGood(
    AnalyzedMove move,
    _PositionFacts f, {
    required String? bestSan,
    required bool isArabic,
  }) {
    if (f.savedHangingPiece && f.movedRole != null) {
      final pAr = _pieceNameAr(f.movedRole!);
      final pEn = _pieceNameEn(f.movedRole!);
      return isArabic
          ? 'نقلة جيدة (${move.san}) — تسحب $pAr من دائرة الخطر وتحافظ على التوازن.'
          : 'Good move (${move.san}) — moves your $pEn to safety and keeps balance.';
    }
    if (f.claimedOpenFile && f.movedRole != null) {
      final pAr = _pieceNameAr(f.movedRole!);
      final pEn = _pieceNameEn(f.movedRole!);
      return isArabic
          ? 'نقلة جيدة (${move.san}) — تنشّط $pAr على عمود مفتوح.'
          : 'Good move (${move.san}) — activates your $pEn on an open file.';
    }
    if (f.forkTargets.length >= 2) {
      return isArabic
          ? 'نقلة جيدة (${move.san}) تخلق هجوماً مزدوجاً مزعجاً على قطع الخصم.'
          : 'Good move (${move.san}) creating an awkward double attack against enemy pieces.';
    }
    if (f.isCastle) {
      return isArabic
          ? 'نقلة جيدة! التبييت (${move.san}) يعزز أمان الملك ويُكمل الانتشار.'
          : 'Good move! Castling (${move.san}) improves king safety and completes development.';
    }
    if (f.capturedRole != null) {
      final capAr = _pieceNameAr(f.capturedRole!);
      final capEn = _pieceNameEn(f.capturedRole!);
      final hintAr = bestSan != null ? ' كانت $bestSan أدق قليلاً.' : '';
      final hintEn = bestSan != null ? ' $bestSan was slightly sharper.' : '';
      return isArabic
          ? 'نقلة جيدة بأخذ $capAr (${move.san}).$hintAr'
          : 'Solid capture of the $capEn (${move.san}).$hintEn';
    }
    if (bestSan != null) {
      return isArabic
          ? 'نقلة جيدة ومتماسكة (${move.san})، مع أفضلية طفيفة للنقلة $bestSan.'
          : 'Solid, playable move (${move.san}), though $bestSan was slightly more accurate.';
    }
    return isArabic
        ? 'نقلة جيدة (${move.san}) تُبقي وضعك متماسكاً ومستقراً.'
        : 'Good, solid move (${move.san}) that keeps your position healthy.';
  }
}

class _HangingPieceInfo {
  const _HangingPieceInfo({
    required this.role,
    required this.square,
    required this.isMovedPiece,
    required this.score,
  });

  final Role role;
  final Square square;
  final bool isMovedPiece;
  final int score;
}

class _PositionFacts {
  const _PositionFacts({
    this.isCheckmate = false,
    this.isCheck = false,
    this.isCastle = false,
    this.isKingsideCastle = false,
    this.isEnPassant = false,
    this.isCenterControl = false,
    this.isDevelopment = false,
    this.claimedOpenFile = false,
    this.savedHangingPiece = false,
    this.capturedRole,
    this.promotedRole,
    this.movedRole,
    this.missedForcedMate = false,
    this.allowedForcedMate = false,
    this.hangingPiece,
    this.forkTargets = const [],
    this.bestSan,
  });

  final bool isCheckmate;
  final bool isCheck;
  final bool isCastle;
  final bool isKingsideCastle;
  final bool isEnPassant;
  final bool isCenterControl;
  final bool isDevelopment;
  final bool claimedOpenFile;
  final bool savedHangingPiece;
  final Role? capturedRole;
  final Role? promotedRole;
  final Role? movedRole;
  final bool missedForcedMate;
  final bool allowedForcedMate;
  final _HangingPieceInfo? hangingPiece;
  final List<Role> forkTargets;
  final String? bestSan;
}
