import 'package:dartchess/dartchess.dart';

import '../../core/audio/review_voice/narration_script.dart';
import '../../core/engine/chess_engine_service.dart';
import 'game_review_service.dart';
import 'review_confidence.dart';

/// Composes the spoken commentary of one reviewed move ("voiced game review").
///
/// English sentences are built only from fragments of the imported Lotus
/// Chess 4.0.6 phrase pack (`p:` prose + `s:` SAN / square / file / number
/// slots), so they can be voiced seamlessly by concatenating clips. Arabic
/// sentences use ChessMind's own offline pack (see `arabic_review_phrases.dart`)
/// with the same slot design: verdict, move (piece + square), detail, better
/// move.
///
/// The composer is pure: [has] tells which clip keys exist in the pack, so a
/// sentence that cannot be voiced completely is dropped from the voice plan
/// (its caption is kept) instead of being half-spoken.
class ReviewNarrationComposer {
  const ReviewNarrationComposer._();

  static const int _winCp = 300;

  /// Voiced commentary of [move].
  ///
  /// Obeys the same confidence rule as the written review: when the verdict
  /// is withheld ([confidence], default the move's own, is not confident) no
  /// verdict ("is a mistake", "Brilliant Move.") and no judgement detail
  /// ("is left hanging", "gives away the win", "misses the mate") is spoken —
  /// only board facts and "The engine prefers X."
  static NarrationScript compose(
    AnalyzedMove move, {
    AnalyzedMove? previous,
    required bool isArabic,
    bool coachEgyptian = false,
    required bool Function(String key) has,
    VerdictConfidence? confidence,
  }) {
    final f = _Facts.of(move, previous);
    if (f == null) {
      final lang = isArabic ? (coachEgyptian ? 'ar_eg' : 'ar') : 'en';
      return NarrationScript(lang: lang, lines: const []);
    }
    final conf = confidence ?? move.confidence;
    final withheld = ReviewConfidence.isJudgement(move.classification) &&
        conf != VerdictConfidence.confident;
    return isArabic
        ? _arabic(move, f, has,
            withheld: withheld, coachEgyptian: coachEgyptian)
        : _english(move, f, has, withheld: withheld);
  }

  // ---------------------------------------------------------------- English

  static NarrationScript _english(
    AnalyzedMove move,
    _Facts f,
    bool Function(String) has, {
    bool withheld = false,
  }) {
    final lines = <NarrationLine>[];
    NarrationLineBuilder b() => NarrationLineBuilder(has);
    final san = move.san;

    // Pick the first fully voiced candidate of a group of alternatives.
    void addFirst(List<NarrationLine Function()> candidates) {
      for (final c in candidates) {
        final line = c();
        if (line.voiced) {
          lines.add(line);
          return;
        }
      }
    }

    // 1. Verdict (none when the engine isn't sure of it).
    final cls = withheld ? MoveClassification.good : move.classification;
    if (!withheld) {
      switch (cls) {
        case MoveClassification.brilliant:
          addFirst([() => b().phrase('Brilliant Move.').build()]);
        case MoveClassification.great:
          addFirst([() => b().phrase('Best Move.').build()]);
        case MoveClassification.best:
          addFirst([() => b().phrase('Best Move.').build()]);
        case MoveClassification.book:
          addFirst([
            () => b()
                .phrase(move.isUserRepertoireMove ? 'Your Theory.' : 'Book Move.')
                .build(),
          ]);
        case MoveClassification.good:
          addFirst([() => b().phrase('Good Move.').build()]);
        case MoveClassification.inaccuracy:
          addFirst([
            () => b().enMove(san).phrase('is an inaccuracy.').build(),
            () => b().phrase('Inaccuracy.').build(),
          ]);
        case MoveClassification.mistake:
          addFirst([
            () => b().enMove(san).phrase('is a mistake.').build(),
            () => b().phrase('Mistake.').build(),
          ]);
        case MoveClassification.blunder:
          addFirst([
            () => b().enMove(san).phrase('is a blunder.').build(),
            () => b().phrase('Blunder.').build(),
          ]);
      }
    }

    // 2. What the move does (most important applicable fact).
    final detail = <NarrationLine Function()>[];
    var statedWinLoss = false;
    if (f.played.isMate) {
      detail.add(() => b().enMove(san).phrase('is checkmate.').build());
    }
    if (f.missedForcedMate && !withheld) {
      statedWinLoss = true;
      if (f.moverAfter >= _winCp) {
        detail.add(() => b()
            .enMove(san)
            .phrase('misses the mate: the position is still won, but there was a forced mate.')
            .build());
      } else {
        detail.add(() => b().enMove(san).phrase('misses a win.').build());
      }
    }
    if (f.allowedMateIn != null) {
      final n = f.allowedMateIn!;
      if (n == 1) {
        detail.add(() => b().enMove(san).phrase('allows mate in one.').build());
      } else if (n >= 2 && n <= 6) {
        detail.add(() => b()
            .enMove(san)
            .phrase('looks natural, but it leads to mate in')
            .enNumber(n)
            .build());
      }
    }
    if (f.forcesMateIn != null && f.forcesMateIn! >= 2 && f.forcesMateIn! <= 6) {
      detail.add(() => b().phrase('It forces mate in').enNumber(f.forcesMateIn!).build());
    }
    if (f.onlyLegalMove) {
      detail.add(() => b().enMove(san).phrase('is the only legal move.').build());
    }
    if (f.played.promotion == Role.queen) {
      detail.add(() => b()
          .phrase('The pawn promotes to a queen on')
          .enSquare(f.played.to.name, end: true, suffix: '.')
          .build());
    }
    if (f.played.isCastle) {
      detail.add(() => b()
          .phrase(f.rooksConnected
              ? 'Castling: the king is safe and the rooks are connected.'
              : 'Castling brings the king to safety.')
          .build());
    }
    if (f.movedPieceHanging && cls.index >= MoveClassification.inaccuracy.index) {
      detail.add(() => b().enMove(san).phrase('is left hanging.').build());
    }
    if (f.isRecapture) {
      final who = _enPieceWord(f.played.role);
      detail.add(() => b()
          .phrase('The $who takes back on')
          .enSquare(f.played.to.name, end: true, suffix: '.')
          .build());
    }
    if (f.winsQueen) {
      detail.add(() => b().enMove(san).phrase('wins the queen.').build());
    }
    if (f.targets.isNotEmpty) {
      final t0 = f.targets.first;
      if (f.played.isCheck) {
        detail.add(() => _enAlsoAttacks(b().enMove(san).phrase('gives check.'), t0, has));
      } else if (f.targets.length >= 2 || _value(t0.role) > _value(f.played.role)) {
        // With two targets (a fork) the loop below appends "It also attacks".
        detail.add(() => b()
            .enMove(san)
            .phrase('attacks the ${_enPieceWord(t0.role)} on')
            .enSquare(t0.square.name, end: true, suffix: '.')
            .build());
      }
    }
    if (f.played.isCheck) {
      detail.add(() => b().enMove(san).phrase('gives check.').build());
    }
    if (f.queenEarly) {
      detail.add(() => b().enMove(san).phrase('comes out early in the opening.').build());
    }
    if (f.develops) {
      detail.add(() => b().enMove(san).phrase('develops.').build());
    }
    if (f.centerPawn) {
      detail.add(() => b().enMove(san).phrase('takes space in the centre.').build());
    }
    if (f.centerPiece) {
      detail.add(() => b().enMove(san).phrase('moves into the centre.').build());
    }
    if (f.openFile != null) {
      detail.add(() => b()
          .enMove(san)
          .phrase(f.openFileHalf ? 'moves to the half-open' : 'moves to the open')
          .enFile(f.openFile!, end: true)
          .build());
    }
    if (f.movesToSafety) {
      detail.add(() => b().enMove(san).phrase('moves to safety.').build());
    }
    if (f.retreat) {
      detail.add(() => b().enMove(san).phrase('moves back.').build());
    }
    // The targets case may contribute two sentences (fork): keep both.
    final before = lines.length;
    for (final c in detail) {
      final line = c();
      if (!line.voiced) continue;
      lines.add(line);
      // A fork announcement is followed by its "It also attacks" sentence.
      if (line.text.contains(' attacks the ') &&
          !f.played.isCheck &&
          f.targets.length >= 2) {
        final also = _enAlsoAttacks(b(), f.targets[1], has);
        if (also.voiced) lines.add(also);
      }
      break;
    }
    final saidDetail = lines.length > before;

    // 3. Evaluation swing.
    if (!statedWinLoss) {
      if (f.givesAwayWin && cls.index >= MoveClassification.inaccuracy.index) {
        addFirst([() => b().phrase('This gives away the win.').build()]);
      } else if (f.nowWon && cls.index <= MoveClassification.good.index) {
        addFirst([() => b().phrase('The position is now won.').build()]);
      } else if (f.notLostAnymore && cls.index <= MoveClassification.good.index) {
        addFirst([() => b().phrase('The position is not lost anymore.').build()]);
      }
    }

    // 4. Better move.
    final bestSan = f.bestSan;
    if (bestSan != null && withheld) {
      addFirst([() => b().phrase('The engine prefers').enMove(bestSan, end: true, suffix: '.').build()]);
    } else if (bestSan != null && cls.index >= MoveClassification.inaccuracy.index) {
      NarrationLine better() => b().enMove(bestSan).phrase('was better.').build();
      NarrationLine prefers() =>
          b().phrase('The engine prefers').enMove(bestSan, end: true, suffix: '.').build();
      addFirst(move.ply.isEven ? [better, prefers] : [prefers, better]);
    } else if (!saidDetail && bestSan != null && cls == MoveClassification.good) {
      addFirst([() => b().phrase('The engine prefers').enMove(bestSan, end: true, suffix: '.').build()]);
    }

    return NarrationScript(lang: 'en', lines: lines);
  }

  static NarrationLine _enAlsoAttacks(
    NarrationLineBuilder builder,
    _Target t,
    bool Function(String) has,
  ) {
    final word = _enPieceWord(t.role);
    return builder
        .phrase('It also attacks the $word on')
        .enSquare(t.square.name, end: true, suffix: '.')
        .build();
  }

  static String _enPieceWord(Role role) => switch (role) {
        Role.pawn => 'pawn',
        Role.knight => 'knight',
        Role.bishop => 'bishop',
        Role.rook => 'rook',
        Role.queen => 'queen',
        Role.king => 'king',
      };

  // ----------------------------------------------------------------- Arabic

  static NarrationScript _arabic(
    AnalyzedMove move,
    _Facts f,
    bool Function(String) has, {
    bool withheld = false,
    bool coachEgyptian = false,
  }) {
    final lines = <NarrationLine>[];
    NarrationLineBuilder b() =>
        NarrationLineBuilder(has, arabicEgyptian: coachEgyptian);

    void add(NarrationLine line) {
      if (line.voiced) lines.add(line);
    }

    final cls = withheld ? MoveClassification.good : move.classification;
    final verdict = switch (cls) {
      MoveClassification.brilliant => 'v:brilliant',
      MoveClassification.great => 'v:best',
      MoveClassification.best => 'v:best',
      MoveClassification.book => move.isUserRepertoireMove ? 'v:theory' : 'v:book',
      MoveClassification.good => 'v:good',
      MoveClassification.inaccuracy => 'v:inaccuracy',
      MoveClassification.mistake => 'v:mistake',
      MoveClassification.blunder => 'v:blunder',
    };
    if (!withheld) add(b().ar(verdict).build());
    add(_arMove(b(), f.played).build());

    var statedWinLoss = false;
    final detail = <NarrationLine Function()>[];
    if (f.missedForcedMate && !withheld) {
      statedWinLoss = true;
      detail.add(() => b().ar(f.moverAfter >= _winCp ? 'd:misses_mate' : 'e:gives_away_win').build());
    }
    if (f.allowedMateIn != null) {
      final n = f.allowedMateIn!;
      if (n == 1) {
        detail.add(() => b().ar('d:allows_mate1').build());
      } else if (n <= 10) {
        detail.add(() => b().ar('d:leads_to_mate').ar('n:mate_in_$n').build());
      }
    }
    if (f.forcesMateIn != null && f.forcesMateIn! >= 2 && f.forcesMateIn! <= 10) {
      detail.add(() => b().ar('d:forces_mate').ar('n:mate_in_${f.forcesMateIn}').build());
    }
    if (f.onlyLegalMove) detail.add(() => b().ar('d:only_move').build());
    if (f.played.isCastle) {
      detail.add(() => b().ar(f.rooksConnected ? 'd:castle_connected' : 'd:castle_safe').build());
    }
    if (f.movedPieceHanging && cls.index >= MoveClassification.inaccuracy.index) {
      detail.add(() => b().ar('d:left_hanging').build());
    }
    if (f.isRecapture) detail.add(() => b().ar('d:takes_back').build());
    if (f.winsQueen) detail.add(() => b().ar('d:wins_queen').build());
    if (f.targets.isNotEmpty) {
      final t0 = f.targets.first;
      if (f.played.isCheck) {
        detail.add(() => b()
            .ar('d:also_attacks_${_letter(t0.role)}')
            .ar('sq:${t0.square.name}')
            .build());
      } else if (f.targets.length >= 2 || _value(t0.role) > _value(f.played.role)) {
        detail.add(() {
          final line = b().ar('d:attacks_${_letter(t0.role)}').ar('sq:${t0.square.name}');
          if (f.targets.length >= 2) {
            final t1 = f.targets[1];
            line.ar('d:also_attacks_${_letter(t1.role)}').ar('sq:${t1.square.name}');
          }
          return line.build();
        });
      }
    }
    if (f.queenEarly) detail.add(() => b().ar('d:queen_early').build());
    if (f.develops) detail.add(() => b().ar('d:develops').build());
    if (f.centerPawn) detail.add(() => b().ar('d:center_space').build());
    if (f.centerPiece) detail.add(() => b().ar('d:center_piece').build());
    if (f.openFile != null) {
      detail.add(() => b().ar(f.openFileHalf ? 'd:half_open_file' : 'd:open_file').build());
    }
    if (f.movesToSafety) detail.add(() => b().ar('d:to_safety').build());
    if (f.retreat) detail.add(() => b().ar('d:moves_back').build());
    for (final c in detail) {
      final line = c();
      if (line.voiced) {
        lines.add(line);
        break;
      }
    }

    if (!statedWinLoss) {
      if (f.givesAwayWin && cls.index >= MoveClassification.inaccuracy.index) {
        add(b().ar('e:gives_away_win').build());
      } else if (f.nowWon && cls.index <= MoveClassification.good.index) {
        add(b().ar('e:now_won').build());
      } else if (f.notLostAnymore && cls.index <= MoveClassification.good.index) {
        add(b().ar('e:not_lost').build());
      }
    }

    final best = f.best;
    if (best != null && withheld) {
      add(_arMove(b().ar('b:engine_prefers'), best).build());
    } else if (best != null && cls.index >= MoveClassification.inaccuracy.index) {
      final lead = move.ply.isEven ? 'b:better' : 'b:engine_prefers';
      add(_arMove(b().ar(lead), best).build());
    }
    return NarrationScript(
      lang: coachEgyptian ? 'ar_eg' : 'ar',
      lines: lines,
    );
  }

  /// `piece إلى|يأخذ في square [promotion] [كش|كش مات]` or castling.
  static NarrationLineBuilder _arMove(NarrationLineBuilder b, _MoveInfo m) {
    if (m.isCastle) {
      b.ar(m.isKingside ? 'm:castle_short' : 'm:castle_long');
    } else {
      b
          .ar('pc:${_letter(m.role)}')
          .ar(m.captured != null ? 'm:takes' : 'm:to')
          .ar('sq:${m.to.name}');
      if (m.promotion != null) b.ar('m:promo_${_letter(m.promotion!)}');
    }
    if (m.isMate) {
      b.ar('m:mate');
    } else if (m.isCheck) {
      b.ar('m:check');
    }
    return b;
  }

  static String _letter(Role role) => switch (role) {
        Role.pawn => 'P',
        Role.knight => 'N',
        Role.bishop => 'B',
        Role.rook => 'R',
        Role.queen => 'Q',
        Role.king => 'K',
      };

  static int _value(Role role) => switch (role) {
        Role.pawn => 1,
        Role.knight => 3,
        Role.bishop => 3,
        Role.rook => 5,
        Role.queen => 9,
        Role.king => 100,
      };
}

class _Target {
  const _Target(this.role, this.square);
  final Role role;
  final Square square;
}

/// Board facts of one move played from a position.
class _MoveInfo {
  _MoveInfo({
    required this.role,
    required this.from,
    required this.to,
    required this.captured,
    required this.promotion,
    required this.isCastle,
    required this.isKingside,
    required this.isCheck,
    required this.isMate,
    required this.after,
  });

  final Role role;
  final Square from;
  final Square to;
  final Role? captured;
  final Role? promotion;
  final bool isCastle;
  final bool isKingside;
  final bool isCheck;
  final bool isMate;
  final Position after;

  static _MoveInfo? of(Position before, Move move, {String? san}) {
    if (move is! NormalMove) return null;
    final piece = before.board.pieceAt(move.from);
    if (piece == null) return null;
    final target = before.board.pieceAt(move.to);
    final isCastle = (piece.role == Role.king &&
            ((move.from.file - move.to.file).abs() > 1 ||
                (target != null && target.color == piece.color))) ||
        (san?.startsWith('O-O') ?? false);
    final isKingside = isCastle && !(san?.startsWith('O-O-O') ?? false) && move.to.file > move.from.file;
    Role? captured;
    if (!isCastle) {
      if (target != null && target.color != piece.color) {
        captured = target.role;
      } else if (piece.role == Role.pawn && move.from.file != move.to.file) {
        captured = Role.pawn; // en passant
      }
    }
    Position after;
    try {
      final normalized = before.normalizeMove(move);
      after = before.play(normalized);
    } catch (_) {
      return null;
    }
    return _MoveInfo(
      role: piece.role,
      from: move.from,
      to: isCastle
          ? Square.fromCoords(
              isKingside ? File.g : File.c,
              move.from.rank,
            )
          : move.to,
      captured: captured,
      promotion: move.promotion,
      isCastle: isCastle,
      isKingside: isKingside,
      isCheck: after.isCheck && !after.isCheckmate,
      isMate: after.isCheckmate,
      after: after,
    );
  }
}

class _Facts {
  _Facts({
    required this.played,
    required this.best,
    required this.bestSan,
    required this.moverBefore,
    required this.moverAfter,
    required this.missedForcedMate,
    required this.allowedMateIn,
    required this.forcesMateIn,
    required this.onlyLegalMove,
    required this.isRecapture,
    required this.winsQueen,
    required this.movedPieceHanging,
    required this.targets,
    required this.rooksConnected,
    required this.queenEarly,
    required this.develops,
    required this.centerPawn,
    required this.centerPiece,
    required this.openFile,
    required this.openFileHalf,
    required this.movesToSafety,
    required this.retreat,
  });

  final _MoveInfo played;
  final _MoveInfo? best;
  final String? bestSan;
  final int moverBefore;
  final int moverAfter;
  final bool missedForcedMate;
  final int? allowedMateIn;
  final int? forcesMateIn;
  final bool onlyLegalMove;
  final bool isRecapture;
  final bool winsQueen;
  final bool movedPieceHanging;
  final List<_Target> targets;
  final bool rooksConnected;
  final bool queenEarly;
  final bool develops;
  final bool centerPawn;
  final bool centerPiece;
  final String? openFile;
  final bool openFileHalf;
  final bool movesToSafety;
  final bool retreat;

  bool get givesAwayWin => moverBefore >= 300 && moverAfter < 150;
  bool get nowWon => moverBefore < 250 && moverAfter >= 300;
  bool get notLostAnymore => moverBefore <= -300 && moverAfter > -120;

  static int _forMover(EngineEvaluation e, Side mover) {
    final v = e.effectiveCentipawns();
    return mover == Side.white ? v : -v;
  }

  static int _value(Role r) => ReviewNarrationComposer._value(r);

  static bool _hanging(Board board, Square sq, Side owner) {
    final piece = board.pieceAt(sq);
    if (piece == null || piece.color != owner || piece.role == Role.king) return false;
    final attackers = board.attacksTo(sq, owner.opposite);
    if (attackers.isEmpty) return false;
    final defenders = board.attacksTo(sq, owner);
    var minAttacker = 999;
    for (final a in attackers.squares) {
      final r = board.roleAt(a);
      if (r != null && _value(r) < minAttacker) minAttacker = _value(r);
    }
    return defenders.isEmpty || minAttacker < _value(piece.role);
  }

  static _Facts? of(AnalyzedMove move, AnalyzedMove? previous) {
    try {
      final before = Chess.fromSetup(Setup.parseFen(move.fenBefore));
      final played = _MoveInfo.of(before, move.move, san: move.san);
      if (played == null) return null;
      final mover = move.moverSide;
      final enemy = mover.opposite;
      final boardAfter = played.after.board;

      // Best move (when different from the played one).
      _MoveInfo? best;
      String? bestSan;
      final bestUci = move.bestMoveUci;
      if (bestUci != null && !isSameMove(before, bestUci, move.uci)) {
        final parsed = Move.parse(bestUci);
        if (parsed is NormalMove) {
          final norm = before.normalizeMove(parsed);
          if (before.isLegal(norm)) {
            bestSan = before.makeSan(norm).$2;
            best = _MoveInfo.of(before, parsed, san: bestSan);
          }
        }
      }

      // Mate facts (mate distances are from White's perspective).
      final mb = move.evalBefore.mateIn;
      final ma = move.evalAfter.mateIn;
      bool forMover(int? m) => m != null && m != 0 && (mover == Side.white ? m > 0 : m < 0);
      bool forEnemy(int? m) => m != null && m != 0 && (mover == Side.white ? m < 0 : m > 0);
      final missedMate = forMover(mb) && !forMover(ma) && !played.isMate;
      final allowedMateIn = (!forEnemy(mb) && forEnemy(ma)) ? ma!.abs() : null;
      final forcesMateIn = (!played.isMate && forMover(ma)) ? ma!.abs() : null;

      var legalCount = 0;
      for (final s in before.legalMoves.values) {
        legalCount += s.size;
      }

      // Recapture: the previous move captured on the square we take back on.
      var isRecapture = false;
      if (previous != null && played.captured != null) {
        try {
          final prevPos = Chess.fromSetup(Setup.parseFen(previous.fenBefore));
          final prev = _MoveInfo.of(prevPos, previous.move, san: previous.san);
          isRecapture = prev != null && prev.captured != null && prev.to == played.to;
        } catch (_) {}
      }

      final defendedByEnemy = boardAfter.attacksTo(played.to, enemy).isNotEmpty;
      final winsQueen = played.captured == Role.queen &&
          !isRecapture &&
          (played.role != Role.queen || !defendedByEnemy);

      final movedHanging = !played.isCastle && _hanging(boardAfter, played.to, mover);

      // Pieces attacked by the moved piece.
      final targets = <_Target>[];
      if (!played.isCastle) {
        final movedPiece = boardAfter.pieceAt(played.to);
        if (movedPiece != null) {
          final attacked = attacks(movedPiece, played.to, boardAfter.occupied) &
              boardAfter.bySide(enemy);
          for (final sq in attacked.squares) {
            final r = boardAfter.roleAt(sq);
            if (r == null || r == Role.king || r == Role.pawn) continue;
            final undefended = boardAfter.attacksTo(sq, enemy).isEmpty;
            if (undefended || _value(r) > _value(movedPiece.role)) {
              targets.add(_Target(r, sq));
            }
          }
          targets.sort((a, b) => _value(b.role).compareTo(_value(a.role)));
        }
      }

      // Rooks connected on the back rank after castling.
      var rooksConnected = false;
      if (played.isCastle) {
        final backRank = mover == Side.white ? Rank.first : Rank.eighth;
        final rooks = (boardAfter.rooks & boardAfter.bySide(mover))
            .squares
            .where((s) => s.rank == backRank)
            .toList();
        if (rooks.length == 2) {
          final lo = rooks[0].file < rooks[1].file ? rooks[0] : rooks[1];
          final hi = lo == rooks[0] ? rooks[1] : rooks[0];
          rooksConnected = true;
          for (var file = lo.file + 1; file < hi.file; file++) {
            if (boardAfter.pieceAt(Square.fromCoords(File(file), backRank)) != null) {
              rooksConnected = false;
              break;
            }
          }
        }
      }

      final quiet = played.captured == null && !played.isCastle;
      final backRank = mover == Side.white ? Rank.first : Rank.eighth;
      const center = {Square.d4, Square.e4, Square.d5, Square.e5};
      final queenEarly = played.role == Role.queen && quiet && move.ply <= 14 && played.from.rank == backRank;
      final develops = quiet &&
          (played.role == Role.knight || played.role == Role.bishop) &&
          played.from.rank == backRank &&
          move.ply <= 24;
      final centerPawn = played.role == Role.pawn && center.contains(played.to) && played.promotion == null;
      final centerPiece = quiet &&
          (played.role == Role.knight || played.role == Role.bishop || played.role == Role.queen) &&
          center.contains(played.to);

      String? openFile;
      var openFileHalf = false;
      if (quiet && played.role == Role.rook && played.from.file != played.to.file) {
        final fileMask = SquareSet.fromFile(played.to.file);
        final ownPawns = boardAfter.pawns & boardAfter.bySide(mover) & fileMask;
        final enemyPawns = boardAfter.pawns & boardAfter.bySide(enemy) & fileMask;
        if (ownPawns.isEmpty) {
          openFile = played.to.name[0];
          openFileHalf = enemyPawns.isNotEmpty;
        }
      }

      final movesToSafety = quiet &&
          played.role != Role.pawn &&
          _hanging(before.board, played.from, mover) &&
          !movedHanging;
      final retreat = quiet &&
          !movesToSafety &&
          played.role != Role.pawn &&
          played.role != Role.king &&
          (mover == Side.white ? played.to.rank < played.from.rank : played.to.rank > played.from.rank);

      return _Facts(
        played: played,
        best: best,
        bestSan: bestSan,
        moverBefore: _forMover(move.evalBefore, mover),
        moverAfter: _forMover(move.evalAfter, mover),
        missedForcedMate: missedMate,
        allowedMateIn: allowedMateIn,
        forcesMateIn: forcesMateIn,
        onlyLegalMove: legalCount == 1,
        isRecapture: isRecapture,
        winsQueen: winsQueen,
        movedPieceHanging: movedHanging,
        targets: targets,
        rooksConnected: rooksConnected,
        queenEarly: queenEarly,
        develops: develops,
        centerPawn: centerPawn,
        centerPiece: centerPiece,
        openFile: openFile,
        openFileHalf: openFileHalf,
        movesToSafety: movesToSafety,
        retreat: retreat,
      );
    } catch (_) {
      return null;
    }
  }
}
