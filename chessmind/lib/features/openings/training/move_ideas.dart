/// "Why this move?" — one short idea sentence for every move of an opening
/// line, shown as a quiet line under the training board.
///
/// Ideas are built only from facts dartchess can verify on the board
/// (development from the home square, centre squares occupied or controlled,
/// newly attacked / defended pieces, pins, castling and the squares it needs,
/// lines opened for bishops and the queen). A small curated table adds the
/// typical plan for the most common openings; every curated claim is checked
/// against the board in `test/qa_n_opening_ideas_test.dart`. When nothing
/// certain can be said, there is no idea (the app stays quiet).
library;

import 'package:dartchess/dartchess.dart';

import '../../../core/coach/coach_text.dart';
import '../../../core/coach/move_facts.dart';
import '../../../core/storage/app_storage.dart';

/// One idea sentence in the three coach registers.
class OpeningMoveIdea {
  const OpeningMoveIdea({
    required this.ply,
    required this.san,
    required this.fusha,
    required this.egy,
    required this.en,
    this.curated = false,
  });

  /// 0-based ply index in the line.
  final int ply;
  final String san;
  final String fusha;
  final String egy;
  final String en;

  /// True when the sentence comes from the curated table.
  final bool curated;

  /// `3.Bb5` / `3…a6` (wrapped in an LTR isolate for Arabic text).
  String get moveLabel {
    final n = ply ~/ 2 + 1;
    return '\u2066${ply.isEven ? '$n.' : '$n…'}$san\u2069';
  }

  String textFor(CoachRegister r) =>
      '$moveLabel: ${coachTextFor(r, fusha: fusha, egy: egy, en: en)}';

  String text(AppSettings s) => textFor(coachRegisterOf(s));
}

// ---------------------------------------------------------------------------
// Board facts
// ---------------------------------------------------------------------------

enum IdeaFact {
  mate,
  castle,
  capture,
  check,
  escape,
  pin,
  attackPiece,
  develop,
  occupyCentre,
  defend,
  prepareBreak,
  attackPawn,
  keepPressure,
  longDiagonal,
  prepareCastle,
  openLine,
  controlCentre,
}

/// A verified fact plus its phrase in each register.
class _Fact {
  const _Fact(this.kind, this.fusha, this.egy, this.en);
  final IdeaFact kind;
  final String fusha;
  final String egy;
  final String en;
}

const _centre = ['d4', 'e4', 'd5', 'e5'];

String _sq(Square s) => '\u2066${s.name}\u2069';

String _nameAr(Role r) => switch (r) {
      Role.pawn => 'البيدق',
      Role.knight => 'الحصان',
      Role.bishop => 'الفيل',
      Role.rook => 'الرخ',
      Role.queen => 'الوزير',
      Role.king => 'الملك',
    };

/// "لـ" + name (للفيل، للوزير …).
String _toAr(Role r) => switch (r) {
      Role.pawn => 'للبيدق',
      Role.knight => 'للحصان',
      Role.bishop => 'للفيل',
      Role.rook => 'للرخ',
      Role.queen => 'للوزير',
      Role.king => 'للملك',
    };

String _nameEn(Role r) => switch (r) {
      Role.pawn => 'pawn',
      Role.knight => 'knight',
      Role.bishop => 'bishop',
      Role.rook => 'rook',
      Role.queen => 'queen',
      Role.king => 'king',
    };

bool _isHomeSquare(Role role, Side side, Square sq) {
  final rank = side == Side.white ? '1' : '8';
  return switch (role) {
    Role.knight => sq.name == 'b$rank' || sq.name == 'g$rank',
    Role.bishop => sq.name == 'c$rank' || sq.name == 'f$rank',
    _ => false,
  };
}

/// The most valuable piece [attacker] (on [sq]) defends that the other side
/// attacks — "which defends the e5 pawn".
Square? _defendedTarget(Board board, Square sq, Piece attacker) {
  final own = board.bySide(attacker.color);
  Square? best;
  var bestValue = 0;
  for (final t in attacks(attacker, sq, board.occupied).intersect(own).squares) {
    final r = board.roleAt(t);
    if (r == null || r == Role.king) continue;
    if (board.attacksTo(t, attacker.color.opposite).isEmpty) continue;
    final v = pieceValue(r);
    if (v > bestValue) {
      bestValue = v;
      best = t;
    }
  }
  return best;
}

/// An own pawn of [side] could advance (single or double push) to [x].
bool _canPushTo(Board board, Side side, Square x) {
  final dir = side == Side.white ? 1 : -1;
  final r1 = x.rank - dir;
  if (r1 < 0 || r1 > 7) return false;
  final one = Square.fromCoords(x.file, Rank(r1));
  final p1 = board.pieceAt(one);
  if (p1 != null) return p1.color == side && p1.role == Role.pawn;
  final startRank = side == Side.white ? 1 : 6;
  final r2 = x.rank - 2 * dir;
  if (r2 != startRank) return false;
  final p2 = board.pieceAt(Square.fromCoords(x.file, Rank(r2)));
  return p2 != null && p2.color == side && p2.role == Role.pawn;
}

/// Facts about [move] in [before]; [recapture] is true when the previous ply
/// captured on the same square.
List<_Fact> _factsOf(Position before, NormalMove move, {required bool recapture}) {
  final f = moveFactsOf(before, move);
  if (f == null) return const [];
  final out = <_Fact>[];
  final after = f.after;
  final me = f.mover;
  final enemy = me.opposite;
  final piece = Piece(color: me, role: f.promotion ?? f.role);

  if (f.isMate) {
    out.add(const _Fact(IdeaFact.mate, 'تعطي كش مات', 'بتدي كش مات', 'delivers checkmate'));
    return out;
  }
  if (f.isCastling) {
    final long = f.move.to.file < f.move.from.file;
    out.add(_Fact(
      IdeaFact.castle,
      'تبيّت الملك ${long ? 'تبييتاً طويلاً ' : ''}فتبعده عن الوسط وتُدخل الرخ إلى اللعب',
      'بتبيّت الملك${long ? ' تبييت طويل' : ''} وتبعده عن النص وتدخّل الرخ في اللعب',
      '${long ? 'castles queenside' : 'castles'}: the king leaves the centre and the rook joins the game',
    ));
  }
  if (f.isCapture && f.capturedSquare != null) {
    final s = _sq(f.capturedSquare!);
    if (recapture) {
      out.add(_Fact(IdeaFact.capture, 'تردّ بالأخذ على $s', 'بتاخد بالمقابل على $s', 'recaptures on ${f.capturedSquare!.name}'));
    } else {
      final r = f.captured!;
      out.add(_Fact(
        IdeaFact.capture,
        'تأخذ ${_nameAr(r)} على $s',
        'بتاخد ${_nameAr(r)} اللي على $s',
        'takes the ${_nameEn(r)} on ${f.capturedSquare!.name}',
      ));
    }
  }
  if (f.givesCheck) {
    out.add(const _Fact(IdeaFact.check, 'تعطي كش', 'بتدي كش', 'gives check'));
  }

  // The moved piece was really threatened (attacked by a cheaper piece, or
  // attacked and undefended) and is no longer attacked.
  final threats = before.board.attacksTo(f.move.from, enemy);
  final wasThreatened = threats.squares.any(
        (a) => pieceValue(before.board.roleAt(a)!) < pieceValue(f.role),
      ) ||
      (threats.isNotEmpty && before.board.attacksTo(f.move.from, me).isEmpty);
  if (!f.isCastling &&
      f.role != Role.king &&
      wasThreatened &&
      after.board.attacksTo(f.move.to, enemy).isEmpty) {
    out.add(_Fact(
      IdeaFact.escape,
      'تُبعد ${_nameAr(f.role)} عن الهجوم',
      'بتبعد ${_nameAr(f.role)} عن الهجوم',
      'moves the ${_nameEn(f.role)} out of attack',
    ));
  }

  // Pins made by the moved slider: an enemy piece that cannot move without
  // exposing its king (or a more valuable queen / rook) behind it.
  if (!f.isCastling &&
      (piece.role == Role.bishop || piece.role == Role.rook || piece.role == Role.queen)) {
    final toAtt = attacks(piece, f.move.to, after.board.occupied);
    _Fact? pin;
    for (final p in toAtt.intersect(after.board.bySide(enemy)).squares) {
      final pr = after.board.roleAt(p);
      if (pr == null || pr == Role.king) continue;
      for (final t in after.board.bySide(enemy).squares) {
        final tr = after.board.roleAt(t);
        if (tr == null || t == p) continue;
        final behindValue = pieceValue(tr);
        if (!(tr == Role.king || behindValue > pieceValue(pr))) continue;
        if (!ray(f.move.to, p).has(t)) continue;
        final mid = between(f.move.to, t);
        if (!mid.has(p) || mid.intersect(after.board.occupied).size != 1) continue;
        pin = _Fact(
          IdeaFact.pin,
          'تثبّت ${_nameAr(pr)} على ${_sq(p)} أمام ${_nameAr(tr)}',
          'بتثبّت ${_nameAr(pr)} اللي على ${_sq(p)} قدّام ${_nameAr(tr)}',
          'pins the ${_nameEn(pr)} on ${p.name} to the ${_nameEn(tr)}',
        );
        break;
      }
      if (pin != null) break;
    }
    if (pin != null) out.add(pin);
  }

  // Newly attacked enemy pieces (not the king).
  if (!f.isCastling) {
    final fromAtt = attacks(Piece(color: me, role: f.role), f.move.from, before.board.occupied);
    final toAtt = attacks(piece, f.move.to, after.board.occupied);
    Square? bestPiece;
    Square? bestPawn;
    Square? kept;
    var bestValue = 0;
    for (final s in toAtt.intersect(after.board.bySide(enemy)).squares) {
      if (fromAtt.has(s) && f.role != Role.pawn) {
        final kr = after.board.roleAt(s);
        if (kr != null && kr != Role.king && kr != Role.pawn) kept = s;
        continue;
      }
      final r = after.board.roleAt(s);
      if (r == null || r == Role.king) continue;
      if (r == Role.pawn) {
        // Prefer a centre pawn.
        if (bestPawn == null || _centre.contains(s.name)) bestPawn = s;
        continue;
      }
      if (pieceValue(r) > bestValue) {
        bestValue = pieceValue(r);
        bestPiece = s;
      }
    }
    if (bestPiece != null && !out.any((x) => x.kind == IdeaFact.pin)) {
      final r = after.board.roleAt(bestPiece)!;
      final defended = _defendedTarget(after.board, bestPiece, Piece(color: enemy, role: r));
      final dr = defended == null ? null : after.board.roleAt(defended);
      out.add(_Fact(
        IdeaFact.attackPiece,
        'تهاجم ${_nameAr(r)} على ${_sq(bestPiece)}'
            '${dr == null ? '' : ' الذي يحمي ${_nameAr(dr)} على ${_sq(defended!)}'}',
        'بتهاجم ${_nameAr(r)} اللي على ${_sq(bestPiece)}'
            '${dr == null ? '' : ' واللي بيحمي ${_nameAr(dr)} على ${_sq(defended!)}'}',
        'attacks the ${_nameEn(r)} on ${bestPiece.name}'
            '${dr == null ? '' : ', which defends the ${_nameEn(dr)} on ${defended!.name}'}',
      ));
    }
    if (bestPawn != null) {
      out.add(_Fact(
        IdeaFact.attackPawn,
        'تهاجم البيدق على ${_sq(bestPawn)}',
        'بتهاجم البيدق اللي على ${_sq(bestPawn)}',
        'attacks the pawn on ${bestPawn.name}',
      ));
    }

    if (kept != null) {
      final r = after.board.roleAt(kept)!;
      out.add(_Fact(
        IdeaFact.keepPressure,
        'تبقي الضغط على ${_nameAr(r)} على ${_sq(kept)}',
        'بتفضل ضاغطة على ${_nameAr(r)} اللي على ${_sq(kept)}',
        'keeps the pressure on the ${_nameEn(r)} on ${kept.name}',
      ));
    }

    // Development of a minor piece from its home square.
    if (_isHomeSquare(f.role, me, f.move.from)) {
      out.add(_Fact(
        IdeaFact.develop,
        'تطوّر ${_nameAr(f.role)}',
        'بتطلّع ${_nameAr(f.role)}',
        'develops the ${_nameEn(f.role)}',
      ));
    }

    // Centre occupied by a pawn.
    if (f.role == Role.pawn && !f.isCapture && _centre.contains(f.move.to.name)) {
      out.add(const _Fact(
        IdeaFact.occupyCentre,
        'تحتل المركز',
        'بتاخد مكان في النص',
        'takes space in the centre',
      ));
    }

    // Defends an own piece that the opponent attacks.
    Square? defended;
    var defValue = 0;
    for (final s in toAtt.intersect(after.board.bySide(me)).squares) {
      if (fromAtt.has(s) && f.role != Role.pawn) continue;
      final r = after.board.roleAt(s);
      if (r == null || r == Role.king) continue;
      if (after.board.attacksTo(s, enemy).isEmpty) continue;
      if (pieceValue(r) > defValue) {
        defValue = pieceValue(r);
        defended = s;
      }
    }
    if (defended != null) {
      final r = after.board.roleAt(defended)!;
      out.add(_Fact(
        IdeaFact.defend,
        'تحمي ${_nameAr(r)} على ${_sq(defended)}',
        'بتحمي ${_nameAr(r)} اللي على ${_sq(defended)}',
        'defends the ${_nameEn(r)} on ${defended.name}',
      ));
    }

    // Bishop on the long diagonal.
    if (piece.role == Role.bishop && const ['b2', 'g2', 'b7', 'g7'].contains(f.move.to.name)) {
      out.add(const _Fact(
        IdeaFact.longDiagonal,
        'تضع الفيل على القطر الطويل',
        'بتحط الفيل على القطر الطويل',
        'puts the bishop on the long diagonal',
      ));
    }

    // Clears the squares castling needs.
    for (final cs in CastlingSide.values) {
      final rook = after.castles.rookOf(me, cs);
      if (rook == null) continue;
      final path = after.castles.pathOf(me, cs);
      if (path.isEmpty) continue;
      if (path.intersect(after.board.occupied).isEmpty &&
          path.intersect(before.board.occupied).isNotEmpty) {
        final long = cs == CastlingSide.queen;
        out.add(_Fact(
          IdeaFact.prepareCastle,
          'تخلي الطريق للتبييت ${long ? 'الطويل' : 'القصير'}',
          'بتفضّي السكة للتبييت ${long ? 'الطويل' : 'القصير'}',
          'clears the way to castle ${long ? 'queenside' : 'kingside'}',
        ));
        break;
      }
    }

    // Lines opened for own bishops / queen (a piece that now reaches more squares).
    if (f.role == Role.pawn) {
      final opened = <Role>{};
      for (final s in after.board.bySide(me).squares) {
        final r = after.board.roleAt(s);
        if (r != Role.bishop && r != Role.queen) continue;
        if (s == f.move.to) continue;
        final p = Piece(color: me, role: r!);
        final b0 = attacks(p, s, before.board.occupied).size;
        final b1 = attacks(p, s, after.board.occupied).size;
        if (b1 > b0) opened.add(r);
      }
      if (opened.isNotEmpty) {
        final roles = [for (final r in const [Role.bishop, Role.queen]) if (opened.contains(r)) r];
        out.add(_Fact(
          IdeaFact.openLine,
          'تفتح الطريق ${roles.map(_toAr).join(' و')}',
          'بتفتح السكة ${roles.map(_toAr).join(' و')}',
          'opens lines for the ${roles.map(_nameEn).join(' and the ')}',
        ));
      }
    }

    // A pawn move that supports an own pawn advance to an empty centre
    // square ("prepares d4").
    final prepared = <Square>[];
    if (f.role == Role.pawn) {
      for (final n in _centre) {
        final x = Square.fromName(n);
        if (!toAtt.has(x) || after.board.occupied.has(x)) continue;
        if (_canPushTo(after.board, me, x)) prepared.add(x);
      }
      if (prepared.isNotEmpty) {
        final x = prepared.first;
        out.add(_Fact(
          IdeaFact.prepareBreak,
          'تجهّز دفع البيدق إلى ${_sq(x)} بدعمه',
          'بتجهّز إن البيدق يتقدّم لـ ${_sq(x)} وهو مسنود',
          'prepares the pawn advance to ${x.name} with support',
        ));
      }
    }

    // Empty centre squares newly controlled.
    final ctrl = [
      for (final n in _centre)
        if (toAtt.has(Square.fromName(n)) &&
            !fromAtt.has(Square.fromName(n)) &&
            !after.board.occupied.has(Square.fromName(n)) &&
            !prepared.contains(Square.fromName(n)))
          Square.fromName(n),
    ];
    if (ctrl.isNotEmpty && f.role != Role.king) {
      final two = ctrl.take(2).toList();
      final ar = two.length == 1
          ? 'مربع المركز ${_sq(two.first)}'
          : 'مربعي المركز ${_sq(two[0])} و${_sq(two[1])}';
      out.add(_Fact(
        IdeaFact.controlCentre,
        'تراقب $ar',
        'بتراقب $ar',
        two.length == 1
            ? 'controls the central square ${two.first.name}'
            : 'controls the central squares ${two[0].name} and ${two[1].name}',
      ));
    }
  }
  return out;
}

/// Joins at most two facts (development first, it reads best).
({String fusha, String egy, String en})? _compose(List<_Fact> facts) {
  if (facts.isEmpty) return null;
  final sorted = [...facts]..sort((a, b) => a.kind.index.compareTo(b.kind.index));
  final picked = <_Fact>[sorted.first];
  for (final f in sorted.skip(1)) {
    if (picked.length == 2) break;
    if (f.kind == IdeaFact.check && picked.first.kind == IdeaFact.mate) continue;
    // "attacks the pawn" adds little next to "attacks the knight".
    if (f.kind == IdeaFact.attackPawn && picked.first.kind == IdeaFact.attackPiece) continue;
    picked.add(f);
  }
  picked.sort((a, b) {
    if (a.kind == IdeaFact.develop) return -1;
    if (b.kind == IdeaFact.develop) return 1;
    return a.kind.index.compareTo(b.kind.index);
  });
  if (picked.length == 1) {
    final f = picked.first;
    return (fusha: f.fusha, egy: f.egy, en: f.en);
  }
  final a = picked[0], b = picked[1];
  return (
    fusha: '${a.fusha} و${b.fusha}',
    egy: '${a.egy} و${b.egy}',
    en: '${a.en} and ${b.en}',
  );
}

// ---------------------------------------------------------------------------
// Curated typical plans (keyed by the SAN sequence up to the move)
// ---------------------------------------------------------------------------

class CuratedIdea {
  const CuratedIdea(this.fusha, this.egy, this.en);
  final String fusha;
  final String egy;
  final String en;
}

const String _ltrA = '\u2066';
const String _ltrB = '\u2069';

/// Typical plans for the most common lines. Each entry is verified against
/// the board in `test/qa_n_opening_ideas_test.dart`.
const Map<String, CuratedIdea> kCuratedOpeningIdeas = {
  'e4 e5 Nf3 Nc6 Bc4': CuratedIdea(
    'الإيطالية: يطوّر الأبيض الفيل ليصوّب على ${_ltrA}f7$_ltrB، وهو مربع لا يحميه إلا الملك الأسود',
    'الإيطالي: الأبيض بيطلّع الفيل يصوّب على ${_ltrA}f7$_ltrB، والمربع ده مفيش حد بيحميه غير الملك الأسود',
    'Italian: the bishop develops to aim at f7, a square only Black\'s king defends',
  ),
  'e4 e5 Nf3 Nc6 d4': CuratedIdea(
    'الاسكتلندية: يفتح الأبيض المركز فوراً بمهاجمة البيدق على ${_ltrA}e5$_ltrB',
    'الإسكتلندي: الأبيض بيفتح النص على طول وبيهاجم بيدق ${_ltrA}e5$_ltrB',
    'Scotch: White opens the centre at once by attacking the e5 pawn',
  ),
  'e4 e5 Nf3 Nf6': CuratedIdea(
    'بتروف: يرد الأسود بهجوم مضاد على البيدق على ${_ltrA}e4$_ltrB بدل حماية ${_ltrA}e5$_ltrB',
    'بتروف: الأسود بيرد بهجوم على بيدق ${_ltrA}e4$_ltrB بدل ما يحمي ${_ltrA}e5$_ltrB',
    'Petrov: Black counter-attacks the e4 pawn instead of defending e5',
  ),
  'e4 e5 f4': CuratedIdea(
    'جامبيت الملك: يعرض الأبيض البيدق على ${_ltrA}f4$_ltrB ليُبعد البيدق على ${_ltrA}e5$_ltrB عن المركز',
    'جامبيت الملك: الأبيض بيعرض بيدق ${_ltrA}f4$_ltrB عشان يبعد بيدق ${_ltrA}e5$_ltrB عن النص',
    'King\'s Gambit: White offers the f4 pawn to pull the e5 pawn away from the centre',
  ),
  'e4 c5': CuratedIdea(
    'الصقلية: يقاتل الأسود على المربع ${_ltrA}d4$_ltrB ببيدق جانبي بدل ${_ltrA}e5$_ltrB، فيصبح الموقف غير متماثل',
    'الصقلية: الأسود بيحارب على ${_ltrA}d4$_ltrB ببيدق من الجنب بدل ${_ltrA}e5$_ltrB، والموقف بيبقى مش متماثل',
    'Sicilian: Black fights for d4 with a flank pawn instead of ...e5, so the position is unbalanced',
  ),
  'e4 c5 Nf3 d6 d4': CuratedIdea(
    'يفتح الأبيض المركز: إذا أخذ الأسود ${_ltrA}cxd4$_ltrB يستعيد الحصان البيدق على ${_ltrA}d4$_ltrB',
    'الأبيض بيفتح النص: لو الأسود خد ${_ltrA}cxd4$_ltrB الحصان بيسترد على ${_ltrA}d4$_ltrB',
    'White opens the centre: after ...cxd4 the knight recaptures on d4',
  ),
  'e4 c5 Nf3 Nc6 d4': CuratedIdea(
    'يفتح الأبيض المركز: إذا أخذ الأسود ${_ltrA}cxd4$_ltrB يستعيد الحصان البيدق على ${_ltrA}d4$_ltrB',
    'الأبيض بيفتح النص: لو الأسود خد ${_ltrA}cxd4$_ltrB الحصان بيسترد على ${_ltrA}d4$_ltrB',
    'White opens the centre: after ...cxd4 the knight recaptures on d4',
  ),
  'e4 c5 Nf3 e6 d4': CuratedIdea(
    'يفتح الأبيض المركز: إذا أخذ الأسود ${_ltrA}cxd4$_ltrB يستعيد الحصان البيدق على ${_ltrA}d4$_ltrB',
    'الأبيض بيفتح النص: لو الأسود خد ${_ltrA}cxd4$_ltrB الحصان بيسترد على ${_ltrA}d4$_ltrB',
    'White opens the centre: after ...cxd4 the knight recaptures on d4',
  ),
  'e4 e6': CuratedIdea(
    'الفرنسية: يجهّز الأسود ${_ltrA}d5$_ltrB ليتحدى البيدق على ${_ltrA}e4$_ltrB',
    'الفرنساوي: الأسود بيجهّز ${_ltrA}d5$_ltrB عشان يتحدى بيدق ${_ltrA}e4$_ltrB',
    'French: Black prepares ...d5 to challenge the e4 pawn',
  ),
  'e4 c6': CuratedIdea(
    'كارو-كان: يجهّز الأسود ${_ltrA}d5$_ltrB بحيث يحميه البيدق على ${_ltrA}c6$_ltrB',
    'كارو-كان: الأسود بيجهّز ${_ltrA}d5$_ltrB وبيدق ${_ltrA}c6$_ltrB بيحميه',
    'Caro-Kann: Black prepares ...d5, backed by the c6 pawn',
  ),
  'd4 d5 c4': CuratedIdea(
    'مناورة الوزير: يعرض الأبيض البيدق على ${_ltrA}c4$_ltrB ليُبعد البيدق على ${_ltrA}d5$_ltrB عن المركز',
    'جامبيت الوزير: الأبيض بيعرض بيدق ${_ltrA}c4$_ltrB عشان يبعد بيدق ${_ltrA}d5$_ltrB عن النص',
    'Queen\'s Gambit: White offers the c4 pawn to pull the d5 pawn away from the centre',
  ),
  'd4 Nf6 c4 g6': CuratedIdea(
    'يجهّز الأسود خروج الفيل إلى ${_ltrA}g7$_ltrB على القطر الطويل',
    'الأسود بيجهّز الفيل يطلع ${_ltrA}g7$_ltrB على القطر الطويل',
    'Black prepares to put the bishop on g7, on the long diagonal',
  ),
  'd4 Nf6 c4 e6 Nc3 Bb4': CuratedIdea(
    'النمزو-هندية: يثبّت الأسود الحصان على ${_ltrA}c3$_ltrB أمام الملك، فيُضعف سيطرة الأبيض على ${_ltrA}e4$_ltrB',
    'النمزو: الأسود بيثبّت الحصان اللي على ${_ltrA}c3$_ltrB قدّام الملك، فسيطرة الأبيض على ${_ltrA}e4$_ltrB بتضعف',
    'Nimzo-Indian: Black pins the c3 knight to the king, weakening White\'s grip on e4',
  ),
  'd4 d5 Bf4': CuratedIdea(
    'نظام لندن: يخرج الفيل قبل ${_ltrA}e3$_ltrB حتى لا يُحبس خلف بيدقه',
    'نظام لندن: الفيل بيطلع قبل ${_ltrA}e3$_ltrB عشان ما يتحبسش ورا البيدق',
    'London System: the bishop comes out before e3 so it is not shut in behind its own pawn',
  ),
  'd4 Nf6 Bf4': CuratedIdea(
    'نظام لندن: يخرج الفيل قبل ${_ltrA}e3$_ltrB حتى لا يُحبس خلف بيدقه',
    'نظام لندن: الفيل بيطلع قبل ${_ltrA}e3$_ltrB عشان ما يتحبسش ورا البيدق',
    'London System: the bishop comes out before e3 so it is not shut in behind its own pawn',
  ),
  'd4 d5 Nf3 Nf6 Bf4': CuratedIdea(
    'نظام لندن: يخرج الفيل قبل ${_ltrA}e3$_ltrB حتى لا يُحبس خلف بيدقه',
    'نظام لندن: الفيل بيطلع قبل ${_ltrA}e3$_ltrB عشان ما يتحبسش ورا البيدق',
    'London System: the bishop comes out before e3 so it is not shut in behind its own pawn',
  ),
};

// ---------------------------------------------------------------------------
// Public API
// ---------------------------------------------------------------------------

/// Idea for every ply of [movesUci] from the standard start (null where
/// nothing certain can be said). Returns an empty list for an illegal line.
List<OpeningMoveIdea?> openingLineIdeas(List<String> movesUci) {
  final key = movesUci.join(' ');
  final cached = _cache[key];
  if (cached != null) return cached;
  final out = <OpeningMoveIdea?>[];
  Position pos = Chess.initial;
  NormalMove? prev;
  Position? prevBefore;
  final sans = <String>[];
  for (var i = 0; i < movesUci.length; i++) {
    final m = legalNormalMove(pos, Move.parse(movesUci[i]));
    if (m == null) {
      out.clear();
      break;
    }
    final (after, san) = pos.makeSan(m);
    sans.add(san);
    final recapture = prev != null &&
        prevBefore != null &&
        prev.to == m.to &&
        prevBefore.board.pieceAt(prev.to) != null;
    final curated = kCuratedOpeningIdeas[sans.join(' ')];
    if (curated != null) {
      out.add(OpeningMoveIdea(
        ply: i,
        san: san,
        fusha: curated.fusha,
        egy: curated.egy,
        en: curated.en,
        curated: true,
      ));
    } else {
      final c = _compose(_factsOf(pos, m, recapture: recapture));
      out.add(c == null
          ? null
          : OpeningMoveIdea(ply: i, san: san, fusha: c.fusha, egy: c.egy, en: c.en));
    }
    prevBefore = pos;
    prev = m;
    pos = after;
  }
  if (_cache.length > 64) _cache.remove(_cache.keys.first);
  _cache[key] = out;
  return out;
}

final Map<String, List<OpeningMoveIdea?>> _cache = {};

/// The idea to show under the board, or null.
///
/// * Guided learning (arrow shown, the user's turn): the idea of the move the
///   arrow shows — "why this move".
/// * Otherwise: the idea of the last move played (usually the opponent's
///   reply), so nothing is given away before the user moves.
OpeningMoveIdea? trainingMoveIdea({
  required List<String> lineMovesUci,
  required int cursor,
  required bool explainNextMove,
}) {
  final ideas = openingLineIdeas(lineMovesUci);
  final ply = explainNextMove ? cursor : cursor - 1;
  if (ply < 0 || ply >= ideas.length) return null;
  return ideas[ply];
}
