import 'dart:collection';

import 'package:dartchess/dartchess.dart';

/// Pure (Flutter-free) rules for the course lesson player's exercises.
///
/// Kept free of Flutter / asset-loader imports so it can be unit-tested and
/// reused (e.g. by the course navigator to skip uncompletable lessons).

/// Snippet kinds as far as exercise rules are concerned (mirrors the course
/// wire types `lesson`, `key_position`, `playable_exercise`, `puzzle`,
/// `move_to_play`, `move_to_square`, `move_four_times`).
enum SnippetKind {
  lesson,
  keyPosition,
  playableExercise,
  puzzle,
  moveToPlay,
  moveToSquare,
  moveFourTimes,
}

/// Minimal, loader-independent description of one lesson snippet.
class SnippetSpec {
  const SnippetSpec({
    required this.kind,
    required this.fen,
    this.movesUci = const [],
    this.arrows = const {},
    this.circles = const {},
    this.hasQuiz = false,
  });

  final SnippetKind kind;
  final String fen;
  final List<String> movesUci;
  final Map<String, String> arrows;
  final Map<String, String> circles;
  final bool hasQuiz;
}

/// Green arrows (`green` / `g`) are the answer key in the course data; yellow
/// arrows mark threats or context.
bool isAnswerShapeColor(String code) {
  final c = code.trim().toLowerCase();
  return c == 'green' || c == 'g';
}

/// All green-arrow moves of a snippet, in data order.
List<NormalMove> answerArrowMoves(Map<String, String> arrows) {
  final out = <NormalMove>[];
  for (final e in arrows.entries) {
    if (!isAnswerShapeColor(e.value)) continue;
    final m = Move.parse(e.key);
    if (m is NormalMove) out.add(m);
  }
  return out;
}

/// Same origin and destination; promotion only compared when both carry one.
bool sameFromTo(NormalMove a, NormalMove b) =>
    a.from == b.from &&
    a.to == b.to &&
    (a.promotion == null || b.promotion == null || a.promotion == b.promotion);

/// A board that is either a legal standard chess [Position] or a tutorial
/// (kingless / single-king) diagram such as `8/8/8/8/4R3/8/8/8 w - - 0 0`.
///
/// Tutorial boards use simple piece-movement rules, but a king of the side to
/// move may never step onto (or stay on) an attacked square, so e.g. in
/// `8/8/8/8/Kq6/8/8/8 w` the only legal move is `Kxb4`.
class ExerciseBoard {
  ExerciseBoard._({
    required this.board,
    required this.turn,
    required this.fullmoves,
    this.position,
  });

  factory ExerciseBoard.fromFen(String fen) {
    final setup = Setup.parseFen(fen);
    try {
      final pos = Chess.fromSetup(setup);
      return ExerciseBoard._(
        board: pos.board,
        turn: pos.turn,
        fullmoves: pos.fullmoves,
        position: pos,
      );
    } on PositionSetupException {
      return ExerciseBoard._(
        board: setup.board,
        turn: setup.turn,
        fullmoves: setup.fullmoves,
      );
    }
  }

  final Board board;
  final Side turn;
  final int fullmoves;

  /// Non-null for a valid standard chess position.
  final Position? position;

  bool get isTutorial => position == null;

  Map<Square, Set<Square>>? _moves;

  /// Destinations per origin square for the side to move.
  Map<Square, Set<Square>> get moves =>
      _moves ??= position != null
          ? makeLegalMoves(position!)
          : tutorialMoves(board, turn);

  String get fen =>
      position?.fen ??
      Setup(
        board: board,
        turn: turn,
        castlingRights: SquareSet.empty,
        halfmoves: 0,
        fullmoves: fullmoves,
      ).fen;

  bool isLegal(Move m) {
    if (m is! NormalMove) return false;
    if (position != null) return position!.isLegal(m);
    return moves[m.from]?.contains(m.to) ?? false;
  }

  /// Plays [m]. With [keepTurn] the same side moves again (single-piece
  /// route drills such as `move_to_square`).
  ExerciseBoard play(NormalMove m, {bool keepTurn = false}) {
    if (position != null && !keepTurn) {
      final next = position!.playUnchecked(position!.normalizeMove(m));
      return ExerciseBoard._(
        board: next.board,
        turn: next.turn,
        fullmoves: next.fullmoves,
        position: next,
      );
    }
    final moving = board.pieceAt(m.from);
    if (moving == null) return this;
    final lastRank = moving.color == Side.white ? Rank.eighth : Rank.first;
    final placed = m.promotion != null
        ? Piece(color: moving.color, role: m.promotion!)
        : (moving.role == Role.pawn && m.to.rank == lastRank
            ? Piece(color: moving.color, role: Role.queen)
            : moving);
    final nextBoard = board.removePieceAt(m.from).setPieceAt(m.to, placed);
    final nextTurn = keepTurn ? turn : turn.opposite;
    final nextFull = fullmoves + 1;
    final setup = Setup(
      board: nextBoard,
      turn: nextTurn,
      castlingRights: SquareSet.empty,
      halfmoves: 0,
      fullmoves: nextFull,
    );
    try {
      final pos = Chess.fromSetup(setup);
      return ExerciseBoard._(
        board: pos.board,
        turn: pos.turn,
        fullmoves: pos.fullmoves,
        position: pos,
      );
    } on PositionSetupException {
      return ExerciseBoard._(board: nextBoard, turn: nextTurn, fullmoves: nextFull);
    }
  }
}

/// Pseudo-legal moves on a tutorial board for [turn], filtered so that the
/// side's king (if it has exactly one) is never left on an attacked square.
Map<Square, Set<Square>> tutorialMoves(Board board, Side turn) {
  final map = <Square, Set<Square>>{};
  final own = board.bySide(turn);
  for (final sq in own.squares) {
    final piece = board.pieceAt(sq);
    if (piece == null) continue;
    final targets = piece.role == Role.pawn
        ? _pawnTargets(board, sq, turn)
        : attacks(piece, sq, board.occupied).diff(own);
    final safe = <Square>{};
    for (final to in targets.squares) {
      if (isTutorialMoveSafe(board, turn, NormalMove(from: sq, to: to))) {
        safe.add(to);
      }
    }
    if (safe.isNotEmpty) map[sq] = safe;
  }
  return map;
}

SquareSet _pawnTargets(Board board, Square sq, Side turn) {
  var targets = SquareSet.empty;
  final dir = turn == Side.white ? 1 : -1;
  final startRank = turn == Side.white ? Rank.second : Rank.seventh;
  final r = sq.rank + dir;
  if (r < 0 || r > 7) return targets;
  final one = Square.fromCoords(sq.file, Rank(r));
  if (board.pieceAt(one) == null) {
    targets = targets.withSquare(one);
    if (sq.rank == startRank) {
      final two = Square.fromCoords(sq.file, Rank(r + dir));
      if (board.pieceAt(two) == null) targets = targets.withSquare(two);
    }
  }
  return targets.union(
    pawnAttacks(turn, sq).intersect(board.bySide(turn.opposite)),
  );
}

/// `true` unless [m] leaves the mover's (single) king attacked.
bool isTutorialMoveSafe(Board board, Side turn, NormalMove m) {
  final kings = board.byPiece(Piece(color: turn, role: Role.king));
  if (kings.size != 1) return true;
  final moving = board.pieceAt(m.from);
  if (moving == null) return false;
  final after = board.removePieceAt(m.from).setPieceAt(m.to, moving);
  final kingSq = moving.role == Role.king ? m.to : kings.singleSquare!;
  return after
      .attacksTo(kingSq, turn.opposite, occupied: after.occupied)
      .isEmpty;
}

/// `move_to_square`: steer one piece to a circled square in a few moves.
///
/// The course data circles both the piece's start square and the target(s),
/// and every reference exercise needs 2–4 moves, so intermediate moves of the
/// designated piece must be allowed (the same side keeps moving).
class MoveToSquareTask {
  MoveToSquareTask._({
    required this.pieceSquare,
    required this.targets,
    required this.minMoves,
  });

  /// Search horizon for routes (reference data needs at most 4).
  static const int maxSearchDepth = 6;

  /// Extra moves tolerated beyond the shortest route before a reset.
  static const int slack = 1;

  factory MoveToSquareTask.fromSnippet(String fen, Map<String, String> circles) {
    final start = ExerciseBoard.fromFen(fen);
    final own = start.board.bySide(start.turn);
    final circled = <Square>{
      for (final k in circles.keys)
        ?Square.parse(k),
    };
    Square? piece;
    for (final sq in circled) {
      if (own.has(sq)) {
        piece = sq;
        break;
      }
    }
    piece ??= own.size == 1 ? own.singleSquare : null;
    final targets = {
      for (final sq in circled)
        if (!own.has(sq)) sq,
    };
    final route = targets.isEmpty
        ? null
        : shortestRoute(start, piece, targets);
    return MoveToSquareTask._(
      pieceSquare: piece,
      targets: targets,
      minMoves: route?.length,
    );
  }

  /// Start square of the piece the learner must move (null = any piece).
  final Square? pieceSquare;

  /// Squares that complete the exercise when reached.
  final Set<Square> targets;

  /// Shortest number of moves to a target (null = unreachable / no target).
  final int? minMoves;

  bool get isSolvable => minMoves != null;

  /// Total moves allowed before the drill resets.
  int get budget => (minMoves ?? 0) + slack;

  /// Moves allowed for the designated piece currently on [pieceSq].
  static Map<Square, Set<Square>> pieceMoves(
    ExerciseBoard board,
    Square? pieceSq,
  ) {
    final all = board.moves;
    if (pieceSq == null) return all;
    final dests = all[pieceSq];
    return dests == null ? const {} : {pieceSq: dests};
  }

  /// Breadth-first shortest route for the piece on [pieceSq] (or any own piece
  /// when null) to any of [targets], keeping the same side to move.
  static List<NormalMove>? shortestRoute(
    ExerciseBoard start,
    Square? pieceSq,
    Set<Square> targets, {
    int maxDepth = maxSearchDepth,
  }) {
    if (targets.isEmpty) return null;
    final queue = Queue<(ExerciseBoard, Square?, List<NormalMove>)>()
      ..add((start, pieceSq, const <NormalMove>[]));
    final seen = <String>{'${start.board.fen}|${pieceSq?.name}'};
    while (queue.isNotEmpty) {
      final (board, sq, path) = queue.removeFirst();
      if (path.length >= maxDepth) continue;
      final moves = pieceMoves(board, sq);
      for (final e in moves.entries) {
        for (final to in e.value) {
          final m = NormalMove(from: e.key, to: to);
          final nextPath = [...path, m];
          if (targets.contains(to)) return nextPath;
          final next = board.play(m, keepTurn: true);
          final nextSq = sq == null ? null : to;
          final key = '${next.board.fen}|${nextSq?.name}';
          if (seen.add(key)) queue.add((next, nextSq, nextPath));
        }
      }
    }
    return null;
  }
}

/// Snippet interactivity, overriding the loader's rule for `key_position`
/// (which only looked at scripted moves — the data has none, so all of them
/// were passive slides with the answer arrows already drawn).
bool snippetIsInteractive(SnippetSpec s) {
  switch (s.kind) {
    case SnippetKind.lesson:
      return s.hasQuiz;
    case SnippetKind.keyPosition:
      return s.movesUci.isNotEmpty || legalAnswerMoves(s).isNotEmpty;
    case SnippetKind.playableExercise:
    case SnippetKind.moveFourTimes:
      return true;
    case SnippetKind.puzzle:
      return s.movesUci.isNotEmpty;
    case SnippetKind.moveToPlay:
      return s.movesUci.isNotEmpty || s.arrows.isNotEmpty;
    case SnippetKind.moveToSquare:
      return s.circles.isNotEmpty || s.movesUci.isNotEmpty;
  }
}

/// Green-arrow moves that are legal in the snippet's start position.
List<NormalMove> legalAnswerMoves(SnippetSpec s) {
  final ExerciseBoard board;
  try {
    board = ExerciseBoard.fromFen(s.fen);
  } catch (_) {
    return const [];
  }
  return [
    for (final m in answerArrowMoves(s.arrows))
      if (board.isLegal(m) || _isLegalIgnoringPromotion(board, m)) m,
  ];
}

bool _isLegalIgnoringPromotion(ExerciseBoard board, NormalMove m) =>
    board.moves[m.from]?.contains(m.to) ?? false;

/// Whether a learner can finish this snippet under the player's rules. Used
/// as a safety valve (an uncompletable step is shown as a passive slide) and
/// by the course navigator ("Continue" must never open a dead end).
bool snippetIsCompletable(SnippetSpec s) {
  if (!snippetIsInteractive(s)) return true;
  if (s.kind == SnippetKind.lesson) return true; // quiz
  final ExerciseBoard board;
  try {
    board = ExerciseBoard.fromFen(s.fen);
  } catch (_) {
    return false;
  }
  if (s.movesUci.isNotEmpty) return scriptedLineIsPlayable(board, s.movesUci);
  switch (s.kind) {
    case SnippetKind.moveToSquare:
      final task = MoveToSquareTask.fromSnippet(s.fen, s.circles);
      if (task.targets.isEmpty) return board.moves.isNotEmpty;
      return task.isSolvable;
    case SnippetKind.moveToPlay:
      final answers = answerArrowMoves(s.arrows);
      if (answers.isEmpty) return board.moves.isNotEmpty;
      return legalAnswerMoves(s).isNotEmpty;
    case SnippetKind.keyPosition:
      return legalAnswerMoves(s).isNotEmpty;
    case SnippetKind.lesson:
    case SnippetKind.playableExercise:
    case SnippetKind.puzzle:
    case SnippetKind.moveFourTimes:
      return board.moves.isNotEmpty;
  }
}

/// The learner plays the even plies of a scripted line; a malformed opponent
/// reply simply ends the step, but an illegal learner move is a dead end.
bool scriptedLineIsPlayable(ExerciseBoard start, List<String> movesUci) {
  var board = start;
  for (var i = 0; i < movesUci.length; i++) {
    final m = Move.parse(movesUci[i]);
    final legal = m is NormalMove && board.isLegal(m);
    if (!legal) return i.isOdd;
    board = board.play(m);
  }
  return true;
}

/// Board orientation for a whole lesson: the learner's side. Black only when
/// every interactive snippet of the lesson is played by Black; otherwise
/// White. Never flips between steps.
Side lessonOrientation(Iterable<SnippetSpec> snippets) {
  var sawInteractive = false;
  for (final s in snippets) {
    if (!snippetIsInteractive(s) || s.kind == SnippetKind.lesson) continue;
    final Side side;
    try {
      side = Setup.parseFen(s.fen).turn;
    } catch (_) {
      continue;
    }
    if (side == Side.white) return Side.white;
    sawInteractive = true;
  }
  return sawInteractive ? Side.black : Side.white;
}
