use crate::pos_cache::escape_json;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Color {
    White = 0,
    Black = 1,
}

impl Color {
    fn opp(self) -> Self {
        match self {
            Color::White => Color::Black,
            Color::Black => Color::White,
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum PieceKind {
    Pawn = 0,
    Knight = 1,
    Bishop = 2,
    Rook = 3,
    Queen = 4,
    King = 5,
}

impl PieceKind {
    fn value(self) -> i32 {
        match self {
            PieceKind::Pawn => 100,
            PieceKind::Knight => 320,
            PieceKind::Bishop => 330,
            PieceKind::Rook => 500,
            PieceKind::Queen => 900,
            PieceKind::King => 20000,
        }
    }

    fn name_ar(self) -> &'static str {
        match self {
            PieceKind::Pawn => "البيدق",
            PieceKind::Knight => "الحصان",
            PieceKind::Bishop => "الفيل",
            PieceKind::Rook => "الرخ",
            PieceKind::Queen => "الوزير",
            PieceKind::King => "الملك",
        }
    }

    fn name_en(self) -> &'static str {
        match self {
            PieceKind::Pawn => "pawn",
            PieceKind::Knight => "knight",
            PieceKind::Bishop => "bishop",
            PieceKind::Rook => "rook",
            PieceKind::Queen => "queen",
            PieceKind::King => "king",
        }
    }
}

#[derive(Clone, Copy)]
struct Board {
    squares: [Option<(Color, PieceKind)>; 64],
    turn: Color,
    ep_square: Option<usize>,
}

impl Board {
    fn from_fen(fen: &str) -> Option<Self> {
        let mut parts = fen.split_whitespace();
        let placement = parts.next()?;
        let turn_str = parts.next().unwrap_or("w");
        let turn = if turn_str == "b" { Color::Black } else { Color::White };
        let _castling = parts.next();
        let ep_square = parts.next().and_then(|ep| {
            let b = ep.trim().as_bytes();
            if b.len() == 2 {
                let f = (b[0] as i32) - (b'a' as i32);
                let r = (b[1] as i32) - (b'1' as i32);
                if (0..8).contains(&f) && (0..8).contains(&r) {
                    return Some((r * 8 + f) as usize);
                }
            }
            None
        });
        let mut squares = [None; 64];
        let mut rank: i32 = 7;
        let mut file: i32 = 0;

        for ch in placement.chars() {
            if ch == '/' {
                rank -= 1;
                file = 0;
                continue;
            }
            if let Some(d) = ch.to_digit(10) {
                file += d as i32;
                continue;
            }
            if !(0..8).contains(&rank) || !(0..8).contains(&file) {
                return None;
            }
            let color = if ch.is_ascii_uppercase() {
                Color::White
            } else {
                Color::Black
            };
            let kind = match ch.to_ascii_lowercase() {
                'p' => PieceKind::Pawn,
                'n' => PieceKind::Knight,
                'b' => PieceKind::Bishop,
                'r' => PieceKind::Rook,
                'q' => PieceKind::Queen,
                'k' => PieceKind::King,
                _ => return None,
            };
            squares[(rank * 8 + file) as usize] = Some((color, kind));
            file += 1;
        }
        Some(Self {
            squares,
            turn,
            ep_square,
        })
    }

    fn apply_uci(&self, uci: &str) -> Option<(Self, Option<PieceKind>, bool, bool, bool)> {
        let (from, to, promo) = parse_uci(uci)?;
        let mut next = *self;
        let (mover_color, mover_kind) = next.squares[from]?;
        let target_is_own_rook = matches!(
            next.squares[to],
            Some((c, PieceKind::Rook)) if c == mover_color
        );
        let is_castle = mover_kind == PieceKind::King
            && ((((from as i32 % 8) - (to as i32 % 8)).abs() == 2) || target_is_own_rook);
        let mut captured = if is_castle {
            None
        } else {
            next.squares[to].map(|(_, k)| k)
        };
        let is_ep = !is_castle
            && mover_kind == PieceKind::Pawn
            && (from % 8) != (to % 8)
            && captured.is_none();

        next.squares[from] = None;
        if is_ep {
            let cap_sq = (from / 8) * 8 + (to % 8);
            next.squares[cap_sq] = None;
            captured = Some(PieceKind::Pawn);
        }
        if is_castle {
            let rank = from / 8;
            let kingside = (to % 8) > (from % 8);
            let rook_from = if target_is_own_rook {
                to
            } else if kingside {
                rank * 8 + 7
            } else {
                rank * 8
            };
            next.squares[rook_from] = None;
            let king_to = rank * 8 + if kingside { 6 } else { 2 };
            let rook_to = rank * 8 + if kingside { 5 } else { 3 };
            next.squares[king_to] = Some((mover_color, PieceKind::King));
            next.squares[rook_to] = Some((mover_color, PieceKind::Rook));
        } else {
            let placed = promo.unwrap_or(mover_kind);
            next.squares[to] = Some((mover_color, placed));
        }
        next.turn = mover_color.opp();
        next.ep_square = if mover_kind == PieceKind::Pawn
            && ((from as i32 / 8) - (to as i32 / 8)).abs() == 2
        {
            let mid_r = ((from as i32 / 8) + (to as i32 / 8)) / 2;
            Some((mid_r * 8 + (from as i32 % 8)) as usize)
        } else {
            None
        };
        Some((next, captured, is_castle, promo.is_some(), is_ep))
    }

    fn attacks_from(&self, sq: usize, color: Color, kind: PieceKind) -> u64 {
        let r = (sq / 8) as i32;
        let f = (sq % 8) as i32;
        let mut mask = 0u64;
        match kind {
            PieceKind::Pawn => {
                let dr = if color == Color::White { 1 } else { -1 };
                for df in [-1, 1] {
                    let nr = r + dr;
                    let nf = f + df;
                    if (0..8).contains(&nr) && (0..8).contains(&nf) {
                        mask |= 1u64 << ((nr * 8 + nf) as usize);
                    }
                }
            }
            PieceKind::Knight => {
                const KN: [(i32, i32); 8] = [
                    (-2, -1), (-2, 1), (-1, -2), (-1, 2),
                    (1, -2), (1, 2), (2, -1), (2, 1),
                ];
                for (dr, df) in KN {
                    let nr = r + dr;
                    let nf = f + df;
                    if (0..8).contains(&nr) && (0..8).contains(&nf) {
                        mask |= 1u64 << ((nr * 8 + nf) as usize);
                    }
                }
            }
            PieceKind::King => {
                for dr in -1..=1 {
                    for df in -1..=1 {
                        if dr == 0 && df == 0 {
                            continue;
                        }
                        let nr = r + dr;
                        let nf = f + df;
                        if (0..8).contains(&nr) && (0..8).contains(&nf) {
                            mask |= 1u64 << ((nr * 8 + nf) as usize);
                        }
                    }
                }
            }
            PieceKind::Bishop | PieceKind::Rook | PieceKind::Queen => {
                let dirs: &[(i32, i32)] = match kind {
                    PieceKind::Bishop => &[(-1, -1), (-1, 1), (1, -1), (1, 1)],
                    PieceKind::Rook => &[(-1, 0), (1, 0), (0, -1), (0, 1)],
                    _ => &[
                        (-1, -1), (-1, 1), (1, -1), (1, 1),
                        (-1, 0), (1, 0), (0, -1), (0, 1),
                    ],
                };
                for &(dr, df) in dirs {
                    let mut nr = r + dr;
                    let mut nf = f + df;
                    while (0..8).contains(&nr) && (0..8).contains(&nf) {
                        let idx = (nr * 8 + nf) as usize;
                        mask |= 1u64 << idx;
                        if self.squares[idx].is_some() {
                            break;
                        }
                        nr += dr;
                        nf += df;
                    }
                }
            }
        }
        mask
    }

    fn all_attacks_by(&self, color: Color) -> u64 {
        let mut mask = 0u64;
        for sq in 0..64 {
            if let Some((c, k)) = self.squares[sq] {
                if c == color {
                    mask |= self.attacks_from(sq, c, k);
                }
            }
        }
        mask
    }

    fn min_attacker_value(&self, sq: usize, attacker_color: Color) -> Option<i32> {
        let target_bit = 1u64 << sq;
        let mut min_val: Option<i32> = None;
        for from in 0..64 {
            if let Some((c, k)) = self.squares[from] {
                if c == attacker_color && (self.attacks_from(from, c, k) & target_bit) != 0 {
                    let v = k.value();
                    if min_val.map(|cur| v < cur).unwrap_or(true) {
                        min_val = Some(v);
                    }
                }
            }
        }
        min_val
    }

    fn king_square(&self, color: Color) -> Option<usize> {
        for sq in 0..64 {
            if self.squares[sq] == Some((color, PieceKind::King)) {
                return Some(sq);
            }
        }
        None
    }

    fn is_in_check(&self, color: Color) -> bool {
        if let Some(ksq) = self.king_square(color) {
            (self.all_attacks_by(color.opp()) & (1u64 << ksq)) != 0
        } else {
            false
        }
    }

    fn has_any_legal_move(&self, color: Color) -> bool {
        for from in 0..64 {
            let Some((c, kind)) = self.squares[from] else {
                continue;
            };
            if c != color {
                continue;
            }
            let r = (from / 8) as i32;
            let f = (from % 8) as i32;
            let mut try_dest = |to: usize, promo: Option<PieceKind>| -> bool {
                let mut next = *self;
                next.squares[from] = None;
                next.squares[to] = Some((color, promo.unwrap_or(kind)));
                !next.is_in_check(color)
            };

            match kind {
                PieceKind::Pawn => {
                    let dr = if color == Color::White { 1 } else { -1 };
                    let nr = r + dr;
                    if (0..8).contains(&nr) {
                        let promo = if nr == 0 || nr == 7 { Some(PieceKind::Queen) } else { None };
                        let fwd = (nr * 8 + f) as usize;
                        if self.squares[fwd].is_none() && try_dest(fwd, promo) {
                            return true;
                        }
                        if ((color == Color::White && r == 1) || (color == Color::Black && r == 6))
                            && self.squares[fwd].is_none()
                        {
                            let nr2 = r + dr * 2;
                            let fwd2 = (nr2 * 8 + f) as usize;
                            if self.squares[fwd2].is_none() && try_dest(fwd2, None) {
                                return true;
                            }
                        }
                        for df in [-1, 1] {
                            let nf = f + df;
                            if (0..8).contains(&nf) {
                                let cap_sq = (nr * 8 + nf) as usize;
                                if matches!(self.squares[cap_sq], Some((tc, _)) if tc != color)
                                    && try_dest(cap_sq, promo)
                                {
                                    return true;
                                }
                                if self.ep_square == Some(cap_sq) {
                                    let ep_victim = (r * 8 + nf) as usize;
                                    if matches!(self.squares[ep_victim], Some((tc, PieceKind::Pawn)) if tc != color) {
                                        let mut next = *self;
                                        next.squares[from] = None;
                                        next.squares[ep_victim] = None;
                                        next.squares[cap_sq] = Some((color, PieceKind::Pawn));
                                        if !next.is_in_check(color) {
                                            return true;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                _ => {
                    let mut mask = self.attacks_from(from, color, kind);
                    while mask != 0 {
                        let to = mask.trailing_zeros() as usize;
                        mask &= mask - 1;
                        if matches!(self.squares[to], Some((tc, _)) if tc == color) {
                            continue;
                        }
                        if try_dest(to, None) {
                            return true;
                        }
                    }
                }
            }
        }
        false
    }

    /// Detect pin or skewer along sliding rays from `sq`.
    fn detect_pin_or_skewer(&self, sq: usize, mover: Color, kind: PieceKind) -> (bool, bool) {
        let dirs: &[(i32, i32)] = match kind {
            PieceKind::Bishop => &[(-1, -1), (-1, 1), (1, -1), (1, 1)],
            PieceKind::Rook => &[(-1, 0), (1, 0), (0, -1), (0, 1)],
            PieceKind::Queen => &[
                (-1, -1), (-1, 1), (1, -1), (1, 1),
                (-1, 0), (1, 0), (0, -1), (0, 1),
            ],
            _ => return (false, false),
        };
        let opp = mover.opp();
        let r0 = (sq / 8) as i32;
        let f0 = (sq % 8) as i32;
        let mut pin = false;
        let mut skewer = false;
        for &(dr, df) in dirs {
            let mut nr = r0 + dr;
            let mut nf = f0 + df;
            let mut first: Option<PieceKind> = None;
            while (0..8).contains(&nr) && (0..8).contains(&nf) {
                let idx = (nr * 8 + nf) as usize;
                if let Some((c, k)) = self.squares[idx] {
                    if first.is_none() {
                        if c == opp && k != PieceKind::Pawn {
                            first = Some(k);
                        } else {
                            break;
                        }
                    } else {
                        if c == opp {
                            let f_val = first.unwrap().value();
                            let s_val = k.value();
                            if s_val > f_val + 100 {
                                pin = true;
                            } else if f_val >= PieceKind::Rook.value() && s_val >= PieceKind::Knight.value() {
                                skewer = true;
                            }
                        }
                        break;
                    }
                }
                nr += dr;
                nf += df;
            }
        }
        (pin, skewer)
    }
}

fn parse_uci(uci: &str) -> Option<(usize, usize, Option<PieceKind>)> {
    let b = uci.trim().as_bytes();
    if b.len() < 4 {
        return None;
    }
    let f1 = (b[0] as i32) - (b'a' as i32);
    let r1 = (b[1] as i32) - (b'1' as i32);
    let f2 = (b[2] as i32) - (b'a' as i32);
    let r2 = (b[3] as i32) - (b'1' as i32);
    if !(0..8).contains(&f1) || !(0..8).contains(&r1) || !(0..8).contains(&f2) || !(0..8).contains(&r2) {
        return None;
    }
    let promo = if b.len() >= 5 {
        match (b[4] as char).to_ascii_lowercase() {
            'q' => Some(PieceKind::Queen),
            'r' => Some(PieceKind::Rook),
            'b' => Some(PieceKind::Bishop),
            'n' => Some(PieceKind::Knight),
            _ => None,
        }
    } else {
        None
    };
    Some(((r1 * 8 + f1) as usize, (r2 * 8 + f2) as usize, promo))
}

fn sq_name(sq: usize) -> String {
    let f = ((sq % 8) as u8 + b'a') as char;
    let r = ((sq / 8) as u8 + b'1') as char;
    format!("{}{}", f, r)
}

fn canonical_uci_for_board(b: &Board, uci: &str) -> String {
    let trimmed = uci.trim().to_ascii_lowercase();
    if let Some((from, to, _)) = parse_uci(&trimmed) {
        if matches!(
            b.squares[from],
            Some((c, PieceKind::King))
                if matches!(b.squares[to], Some((rc, PieceKind::Rook)) if rc == c)
        ) {
            let rank = from / 8;
            let kingside = (to % 8) > (from % 8);
            if from % 8 == 4 && (rank == 0 || rank == 7) {
                return sq_name(from) + &sq_name(rank * 8 + if kingside { 6 } else { 2 });
            }
        }
    }
    trimmed
}

fn effective_cp(cp: i32, has_cp: bool, mate: i32, has_mate: bool) -> i32 {
    if has_mate {
        if mate == 0 {
            if has_cp {
                cp
            } else {
                0
            }
        } else if mate > 0 {
            10000 - mate.saturating_abs().min(99) * 10
        } else {
            -10000 + mate.saturating_abs().min(99) * 10
        }
    } else if has_cp {
        cp
    } else {
        0
    }
}

fn white_win_prob(white_cp: i32) -> f64 {
    let clamped = (white_cp.clamp(-1500, 1500)) as f64;
    1.0 / (1.0 + (-0.00368208 * clamped).exp())
}

#[allow(clippy::too_many_arguments)]
pub fn analyze_move_json(
    fen_before: &str,
    move_uci: &str,
    best_move_uci: &str,
    eval_before_cp: i32,
    has_eval_before: bool,
    mate_before: i32,
    has_mate_before: bool,
    eval_after_cp: i32,
    has_eval_after: bool,
    mate_after: i32,
    has_mate_after: bool,
    is_book: bool,
) -> String {
    let before = match Board::from_fen(fen_before) {
        Some(b) => b,
        None => return "{\"error\":\"invalid_fen\"}".to_string(),
    };
    let mover = before.turn;
    let opp = mover.opp();
    let (from_sq, to_sq, _) = match parse_uci(move_uci) {
        Some(m) => m,
        None => return "{\"error\":\"invalid_uci\"}".to_string(),
    };
    let moved_piece = before.squares[from_sq].map(|(_, k)| k).unwrap_or(PieceKind::Pawn);
    let (after, captured, is_castle, is_promo, _is_ep) = match before.apply_uci(move_uci) {
        Some(res) => res,
        None => return "{\"error\":\"illegal_move\"}".to_string(),
    };

    let opp_attacks_after = after.all_attacks_by(opp);
    let mover_attacks_after = after.all_attacks_by(mover);
    let gave_check = after.is_in_check(opp);
    let is_checkmate = gave_check && !after.has_any_legal_move(opp);

    let w_before = effective_cp(eval_before_cp, has_eval_before, mate_before, has_mate_before);
    let w_after = if is_checkmate {
        if mover == Color::White { 10000 } else { -10000 }
    } else {
        effective_cp(eval_after_cp, has_eval_after, mate_after, has_mate_after)
    };
    let m_before = if mover == Color::White { w_before } else { -w_before };
    let m_after = if mover == Color::White { w_after } else { -w_after };

    let wp_before = if mover == Color::White {
        white_win_prob(w_before)
    } else {
        1.0 - white_win_prob(w_before)
    };
    let wp_after = if mover == Color::White {
        white_win_prob(w_after)
    } else {
        1.0 - white_win_prob(w_after)
    };
    let wp_loss = if is_checkmate { 0.0 } else { (wp_before - wp_after).max(0.0) };
    let cpl = if is_checkmate { 0 } else { (m_before - m_after).max(0).min(1500) };
    let accuracy = if is_checkmate {
        100.0
    } else {
        (103.1668 * (-0.04354 * (wp_loss * 100.0)).exp() - 3.1669).clamp(0.0, 100.0)
    };

    let landed_sq = if is_castle {
        let rank = from_sq / 8;
        let kingside = (to_sq % 8) > (from_sq % 8);
        rank * 8 + if kingside { 6 } else { 2 }
    } else {
        to_sq
    };

    let moved_attacked_after = (opp_attacks_after & (1u64 << landed_sq)) != 0;
    let moved_defended_after = (mover_attacks_after & (1u64 << landed_sq)) != 0;
    let cap_val = captured.map(|c| c.value()).unwrap_or(0);
    let min_opp_attacker_val = after
        .min_attacker_value(landed_sq, opp)
        .unwrap_or(PieceKind::King.value());
    let is_sacrifice = moved_attacked_after
        && moved_piece != PieceKind::King
        && moved_piece.value() >= PieceKind::Knight.value()
        && moved_piece.value() > cap_val + 150
        && (!moved_defended_after
            || moved_piece.value() > min_opp_attacker_val + cap_val + 100);

    // Detect fork: moved piece attacks >= 2 valuable enemy pieces (or king + piece)
    let moved_kind_after = after.squares[landed_sq].map(|(_, k)| k).unwrap_or(moved_piece);
    let piece_att = after.attacks_from(landed_sq, mover, moved_kind_after);
    let mut fork_targets = 0usize;
    let mut highlight_squares: Vec<String> = vec![sq_name(landed_sq)];
    for sq in 0..64 {
        if (piece_att & (1u64 << sq)) != 0 {
            if let Some((c, k)) = after.squares[sq] {
                if c == opp && (k.value() >= PieceKind::Knight.value() || (k == PieceKind::Pawn && (opp_attacks_after & (1u64 << sq)) == 0)) {
                    if k.value() > moved_kind_after.value() || (opp_attacks_after & (1u64 << sq)) == 0 || k == PieceKind::King {
                        fork_targets += 1;
                        if highlight_squares.len() < 4 {
                            highlight_squares.push(sq_name(sq));
                        }
                    }
                }
            }
        }
    }
    let piece_safe = !moved_attacked_after || moved_defended_after || is_sacrifice;
    let is_fork = piece_safe && fork_targets >= 2;
    let (raw_pin, raw_skewer) = after.detect_pin_or_skewer(landed_sq, mover, moved_kind_after);
    let is_pin = piece_safe && raw_pin;
    let is_skewer = piece_safe && raw_skewer;

    // Back-rank pressure: rook/queen lands on opp back rank giving check
    let opp_back_rank = if opp == Color::White { 0 } else { 7 };
    let is_back_rank = gave_check
        && (landed_sq / 8) == opp_back_rank
        && matches!(moved_kind_after, PieceKind::Rook | PieceKind::Queen);

    // Hanging piece left by mover (on a bad move)
    let mut hanging_sq: Option<usize> = None;
    if wp_loss >= 0.08 {
        let mut worst_val = 0;
        for sq in 0..64 {
            if let Some((c, k)) = after.squares[sq] {
                if c == mover && k != PieceKind::King && k.value() >= PieceKind::Knight.value() {
                    let att = (opp_attacks_after & (1u64 << sq)) != 0;
                    let def = (mover_attacks_after & (1u64 << sq)) != 0;
                    if att && !def && k.value() > worst_val {
                        worst_val = k.value();
                        hanging_sq = Some(sq);
                    }
                }
            }
        }
    }

    let is_best_exact = !best_move_uci.is_empty()
        && canonical_uci_for_board(&before, move_uci)
            == canonical_uci_for_board(&before, best_move_uci);

    // Lotus / Lichess 8-tier classification
    let (classification, badge) = if is_book {
        ("book", "B")
    } else if (is_best_exact || cpl <= 15) && is_sacrifice && m_after >= 150 && m_before >= -50 {
        ("brilliant", "!!")
    } else if is_best_exact
        && !is_checkmate // a mating move is "best" (huge eval jump is inherent, not "great")
        && (is_fork || is_pin || is_skewer || is_back_rank)
        && wp_loss <= 0.015
    {
        ("great", "!")
    } else if is_best_exact || (wp_loss <= 0.018 && cpl <= 20) {
        ("best", "★")
    } else if wp_loss <= 0.055 || cpl <= 45 {
        ("good", "✓")
    } else if wp_loss <= 0.115 || cpl <= 95 {
        ("inaccuracy", "?!")
    } else if wp_loss <= 0.21 {
        ("mistake", "?")
    } else {
        ("blunder", "??")
    };

    let mut motifs: Vec<&'static str> = Vec::new();
    if is_checkmate {
        motifs.push("checkmate");
    }
    if is_back_rank {
        motifs.push("back_rank");
    }
    if is_sacrifice && matches!(classification, "brilliant" | "great" | "best") {
        motifs.push("sacrifice");
    }
    if is_fork {
        motifs.push("fork");
    }
    if is_pin {
        motifs.push("pin");
    }
    if is_skewer {
        motifs.push("skewer");
    }
    if is_promo {
        motifs.push("promotion");
    }
    if is_castle {
        motifs.push("castle");
    }
    if hanging_sq.is_some() {
        motifs.push("hanging_piece");
    }
    if gave_check && !is_checkmate {
        motifs.push("check");
    }
    if motifs.is_empty() {
        let to_f = landed_sq % 8;
        let to_r = landed_sq / 8;
        if (2..=5).contains(&to_f) && (2..=5).contains(&to_r) {
            motifs.push("center_control");
        }
    }

    let primary_motif = motifs.first().copied().unwrap_or(classification);
    let voice_clip_key = match primary_motif {
        "checkmate" | "back_rank" | "sacrifice" | "fork" | "pin" | "skewer" | "promotion" | "hanging_piece" => {
            if matches!(classification, "blunder" | "mistake") && hanging_sq.is_some() {
                "hanging_piece"
            } else if matches!(classification, "brilliant" | "great" | "best" | "good") {
                primary_motif
            } else {
                classification
            }
        }
        _ => classification,
    };

    let target_sq_str = sq_name(landed_sq);
    let (headline_ar, headline_en, reason_ar, reason_en) = build_bilingual_copy(
        classification,
        primary_motif,
        moved_piece,
        &target_sq_str,
        hanging_sq.map(sq_name).as_deref(),
        best_move_uci,
    );

    let motifs_json: Vec<String> = motifs.iter().map(|m| format!("\"{}\"", m)).collect();
    let hl_json: Vec<String> = highlight_squares
        .iter()
        .map(|s| format!("\"{}\"", s))
        .collect();

    format!(
        "{{\"classification\":\"{}\",\"badge\":\"{}\",\"accuracy\":{:.1},\"cpl\":{},\"win_prob_delta\":{:.4},\"primary_motif\":\"{}\",\"voice_clip_key\":\"{}\",\"motifs\":[{}],\"highlight_squares\":[{}],\"headline_ar\":\"{}\",\"headline_en\":\"{}\",\"reason_ar\":\"{}\",\"reason_en\":\"{}\"}}",
        classification,
        badge,
        accuracy,
        cpl,
        wp_after - wp_before,
        primary_motif,
        voice_clip_key,
        motifs_json.join(","),
        hl_json.join(","),
        escape_json(&headline_ar),
        escape_json(&headline_en),
        escape_json(&reason_ar),
        escape_json(&reason_en),
    )
}

fn build_bilingual_copy(
    cls: &str,
    motif: &str,
    piece: PieceKind,
    to_sq: &str,
    hanging_sq: Option<&str>,
    best_uci: &str,
) -> (String, String, String, String) {
    if let Some(hsq) = hanging_sq {
        if matches!(cls, "blunder" | "mistake") {
            return (
                if cls == "blunder" { "خطأ فادح (??)".into() } else { "خطأ تكتيكي (?)".into() },
                if cls == "blunder" { "Blunder (??)".into() } else { "Mistake (?)".into() },
                format!(
                    "تترك قطعة غير محمية على {} — كانت النقلة {} أكثر أماناً.",
                    hsq,
                    if best_uci.is_empty() { "الأفضل" } else { best_uci }
                ),
                format!(
                    "Leaves a piece undefended on {} — {} was much safer.",
                    hsq,
                    if best_uci.is_empty() { "the engine move" } else { best_uci }
                ),
            );
        }
    }
    match motif {
        "checkmate" => (
            "كش مات حاسم!".into(),
            "Decisive Checkmate!".into(),
            format!("{} ينهي المباراة بضربة قاضية على {}.", piece.name_ar(), to_sq),
            format!("The {} delivers checkmate on {}.", piece.name_en(), to_sq),
        ),
        "fork" if matches!(cls, "brilliant" | "great" | "best" | "good") => (
            "شوكة تكتيكية رائعة!".into(),
            "Sharp Tactical Fork!".into(),
            format!("{} على {} يهاجم هدفين ثمينين في وقت واحد.", piece.name_ar(), to_sq),
            format!("{} on {} attacks two valuable targets simultaneously.", piece.name_en(), to_sq),
        ),
        "pin" if matches!(cls, "brilliant" | "great" | "best" | "good") => (
            "تثبيت قوي على الخط!".into(),
            "Crushing Tactical Pin!".into(),
            format!("{} على {} يثبّت قطعة الخصم أمام هدف أثمن خلفها.", piece.name_ar(), to_sq),
            format!("{} on {} pins the enemy piece to a higher-value target behind it.", piece.name_en(), to_sq),
        ),
        "skewer" if matches!(cls, "brilliant" | "great" | "best" | "good") => (
            "تكتيك السيخ القاتل!".into(),
            "Deadly Skewer!".into(),
            format!("{} على {} يجبر القطعة الأمامية على الابتعاد لكسب ما خلفها.", piece.name_ar(), to_sq),
            format!("{} on {} forces the front piece away to win material behind it.", piece.name_en(), to_sq),
        ),
        "sacrifice" if matches!(cls, "brilliant" | "great" | "best") => (
            "نقلة عبقرية بتضحية (!!)".into(),
            "Brilliant Sacrifice (!!)".into(),
            format!("تضحية جريئة بـ{} على {} تفتح خطوطاً حاسمة للهجوم!", piece.name_ar(), to_sq),
            format!("Bold {} sacrifice on {} breaks open decisive attacking lines!", piece.name_en(), to_sq),
        ),
        "back_rank" => (
            "ضربة على الصف الخلفي!".into(),
            "Back-Rank Strike!".into(),
            format!("{} يقتحم الصف الخلفي {} ويحاصر الملك.", piece.name_ar(), to_sq),
            format!("The {} invades the back rank on {} trapping the king.", piece.name_en(), to_sq),
        ),
        "promotion" => (
            "ترقية حاسمة!".into(),
            "Winning Promotion!".into(),
            format!("ترقية البيدق على {} تمنح تفوقاً مادياً كاسحاً.", to_sq),
            format!("Promoting on {} converts a decisive material advantage.", to_sq),
        ),
        "castle" => (
            "تبييت وحماية الملك".into(),
            "King Safety Castling".into(),
            "تأمين الملك وربط الرخين لبدء الهجوم من الوسط.".into(),
            "Tucks the king into safety and activates the rook toward the center.".into(),
        ),
        _ => match cls {
            "book" => (
                "نقلة نظرية (Book)".into(),
                "Opening Book Move".into(),
                "نقلة قياسية معتمدة في نظرية الافتتاحيات.".into(),
                "Standard main-line opening theory.".into(),
            ),
            "brilliant" => (
                "نقلة عبقرية (!!)".into(),
                "Brilliant Move (!!)".into(),
                "فكرة استثنائية تكتسب أفضلية حاسمة!".into(),
                "Exceptional tactical idea seizing a decisive advantage!".into(),
            ),
            "great" => (
                "نقلة رائعة (!)".into(),
                "Great Move (!)".into(),
                "التقطت النقلة الوحيدة الحاسمة في الموقف.".into(),
                "Found the critical winning continuation.".into(),
            ),
            "best" => (
                "أفضل نقلة (★)".into(),
                "Best Move (★)".into(),
                format!("{} إلى {} هي الخيار الأدق في هذا الموقف.", piece.name_ar(), to_sq),
                format!("{} to {} is the most accurate choice here.", piece.name_en(), to_sq),
            ),
            "good" => (
                "نقلة جيدة (✓)".into(),
                "Good Move (✓)".into(),
                "نقلة متماسكة تحافظ على توازن الموقف.".into(),
                "Solid move maintaining good piece coordination.".into(),
            ),
            "inaccuracy" => (
                "عدم دقة (?!)".into(),
                "Inaccuracy (?!)".into(),
                format!("كان هناك خيار أنشط عبر {} — اضغط (أرني لماذا).", if best_uci.is_empty() { "النقلة المثلى" } else { best_uci }),
                format!("A more active choice was {} — tap Show Why.", if best_uci.is_empty() { "the top engine line" } else { best_uci }),
            ),
            "mistake" => (
                "خطأ تكتيكي (?)".into(),
                "Mistake (?)".into(),
                format!("تسمح للخصم بمبادرة قوية؛ الأفضل كان {}.", if best_uci.is_empty() { "الدفاع الأدق" } else { best_uci }),
                format!("Gives the opponent strong counterplay; {} was better.", if best_uci.is_empty() { "the engine line" } else { best_uci }),
            ),
            _ => (
                "خطأ فادح (??)".into(),
                "Blunder (??)".into(),
                format!("تفقد أفضلية كبيرة؛ راجع النقلة {} عبر (أرني لماذا).", if best_uci.is_empty() { "الأفضل" } else { best_uci }),
                format!("Drops major advantage; inspect {} with Show Why.", if best_uci.is_empty() { "the best move" } else { best_uci }),
            ),
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_castling_king_onto_rook_and_chess960() {
        // Standard chess e1h1 (dartchess normalized UCI)
        let std_fen = "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1";
        let b = Board::from_fen(std_fen).unwrap();
        let (next_ks, cap_ks, castle_ks, _, _) = b.apply_uci("e1h1").unwrap();
        assert!(castle_ks);
        assert_eq!(cap_ks, None);
        assert_eq!(next_ks.squares[6], Some((Color::White, PieceKind::King)));
        assert_eq!(next_ks.squares[5], Some((Color::White, PieceKind::Rook)));
        assert_eq!(next_ks.squares[4], None);
        assert_eq!(next_ks.squares[7], None);

        // Standard chess e1a1 (queenside)
        let (next_qs, cap_qs, castle_qs, _, _) = b.apply_uci("e1a1").unwrap();
        assert!(castle_qs);
        assert_eq!(cap_qs, None);
        assert_eq!(next_qs.squares[2], Some((Color::White, PieceKind::King)));
        assert_eq!(next_qs.squares[3], Some((Color::White, PieceKind::Rook)));
        assert_eq!(next_qs.squares[0], None);

        // Standard chess e1g1
        let (next_std, cap_std, castle_std, _, _) = b.apply_uci("e1g1").unwrap();
        assert!(castle_std);
        assert_eq!(cap_std, None);
        assert_eq!(next_std.squares[6], Some((Color::White, PieceKind::King)));
        assert_eq!(next_std.squares[5], Some((Color::White, PieceKind::Rook)));

        // Chess960 castling: King on c1, Rook on f1 -> c1f1
        let fen960 = "2k2r2/8/8/8/8/8/8/2K2R2 w CFcf - 0 1";
        let b960 = Board::from_fen(fen960).unwrap();
        let (next_960, cap_960, castle_960, _, _) = b960.apply_uci("c1f1").unwrap();
        assert!(castle_960);
        assert_eq!(cap_960, None);
        assert_eq!(next_960.squares[6], Some((Color::White, PieceKind::King)));
        assert_eq!(next_960.squares[5], Some((Color::White, PieceKind::Rook)));
        assert_eq!(next_960.squares[2], None);

        // Ensure analyze_move_json recognizes e1h1 as castle, not hanging/blunder capture
        let json = analyze_move_json(
            std_fen, "e1h1", "e1g1", 20, true, 0, false, 20, true, 0, false, false,
        );
        assert!(json.contains("\"castle\""), "Expected castle motif: {json}");
        assert!(json.contains("\"g1\""), "Expected king landed_sq g1 in highlights: {json}");
    }

    #[test]
    fn test_mate_zero_and_real_checkmate() {
        assert_eq!(effective_cp(10000, true, 0, true), 10000);
        assert_eq!(effective_cp(0, false, 0, true), 0);
        assert_eq!(effective_cp(0, false, i32::MIN, true), -9010);

        // Fool's mate position right before Qh4# -> checkmate is verified directly from board
        let pre_mate = "rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2";
        let cm_json = analyze_move_json(
            pre_mate, "d8h4", "d8h4", -150, true, 0, false, -10000, true, 0, true, false,
        );
        assert!(cm_json.contains("\"checkmate\""), "Expected checkmate motif: {cm_json}");

        // Non-mate check even with mate_after == 1 must NOT report checkmate
        let check_not_mate = "4k3/8/8/8/8/8/4Q3/4K3 w - - 0 1";
        let nc_json = analyze_move_json(
            check_not_mate, "e2e7", "e2e7", 900, true, 2, true, 950, true, 1, true, false,
        );
        assert!(!nc_json.contains("\"checkmate\""), "Non-mate check flagged as checkmate: {nc_json}");
    }

    #[test]
    fn test_wave4_checkmate_without_eval_ep_escape_king_sacrifice_and_castle_best() {
        // Checkmate delivered with mate_after == 0, has_eval_after == false -> "best", not "blunder"
        let pre_mate = "rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2";
        let cm_no_eval = analyze_move_json(
            pre_mate, "d8h4", "d8h4", -150, true, 0, false, 0, false, 0, false, false,
        );
        assert!(cm_no_eval.contains("\"checkmate\""), "Expected checkmate motif: {cm_no_eval}");
        assert!(cm_no_eval.contains("\"classification\":\"best\""), "Expected best class on checkmate: {cm_no_eval}");
        assert!(!cm_no_eval.contains("\"blunder\""), "Checkmate must never be blunder: {cm_no_eval}");
        assert!(cm_no_eval.contains("\"accuracy\":100.0"), "Checkmate must have 100.0 accuracy: {cm_no_eval}");

        // En passant escape prevents false checkmate: White pawn on d4 (defended by Rd1)
        // checks Black King on e5; only cxd3/exd3 e.p. removes the checking pawn.
        let ep_mate_fen = "8/8/3ppp2/3pkp2/2pPpp2/8/8/3R2K1 b - - 0 1";
        let ep_mate_b = Board::from_fen(ep_mate_fen).unwrap();
        assert!(ep_mate_b.is_in_check(Color::Black));
        assert!(!ep_mate_b.has_any_legal_move(Color::Black));

        let ep_escape_fen = "8/8/3ppp2/3pkp2/2pPpp2/8/8/3R2K1 b - d3 0 1";
        let ep_b = Board::from_fen(ep_escape_fen).unwrap();
        assert!(ep_b.is_in_check(Color::Black));
        assert!(ep_b.has_any_legal_move(Color::Black), "En passant cxd3/exd3 removes checking pawn d4!");

        // King move onto defended square is not flagged as sacrifice
        let king_fen = "4r3/8/8/8/8/8/4P3/4K3 w - - 0 1";
        let k_json = analyze_move_json(
            king_fen, "e1d1", "e1d1", 0, true, 0, false, 0, true, 0, false, false,
        );
        assert!(!k_json.contains("\"brilliant\""), "King move must not be brilliant sacrifice: {k_json}");

        // Castling alias e1h1 matches best_move_uci e1g1 -> "best"
        let std_fen = "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1";
        let castle_json = analyze_move_json(
            std_fen, "e1h1", "e1g1", 20, true, 0, false, 20, true, 0, false, false,
        );
        assert!(castle_json.contains("\"classification\":\"best\""), "Expected e1h1 == e1g1 best: {castle_json}");
    }
}
