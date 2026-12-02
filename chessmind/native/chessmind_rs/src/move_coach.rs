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
}

impl Board {
    fn from_fen(fen: &str) -> Option<Self> {
        let mut parts = fen.split_whitespace();
        let placement = parts.next()?;
        let turn_str = parts.next().unwrap_or("w");
        let turn = if turn_str == "b" { Color::Black } else { Color::White };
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
        Some(Self { squares, turn })
    }

    fn apply_uci(&self, uci: &str) -> Option<(Self, Option<PieceKind>, bool, bool, bool)> {
        let (from, to, promo) = parse_uci(uci)?;
        let mut next = *self;
        let (mover_color, mover_kind) = next.squares[from]?;
        let mut captured = next.squares[to].map(|(_, k)| k);
        let is_castle = mover_kind == PieceKind::King && ((from as i32 % 8) - (to as i32 % 8)).abs() == 2;
        let is_ep = mover_kind == PieceKind::Pawn
            && (from % 8) != (to % 8)
            && captured.is_none();

        next.squares[from] = None;
        if is_ep {
            let cap_sq = (from / 8) * 8 + (to % 8);
            next.squares[cap_sq] = None;
            captured = Some(PieceKind::Pawn);
        }
        if is_castle {
            let rank = to / 8;
            if to % 8 == 6 {
                next.squares[rank * 8 + 7] = None;
                next.squares[rank * 8 + 5] = Some((mover_color, PieceKind::Rook));
            } else if to % 8 == 2 {
                next.squares[rank * 8] = None;
                next.squares[rank * 8 + 3] = Some((mover_color, PieceKind::Rook));
            }
        }
        let placed = promo.unwrap_or(mover_kind);
        next.squares[to] = Some((mover_color, placed));
        next.turn = mover_color.opp();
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

fn effective_cp(cp: i32, has_cp: bool, mate: i32, has_mate: bool) -> i32 {
    if has_mate {
        if mate > 0 {
            10000 - mate.abs().min(99) * 10
        } else {
            -10000 + mate.abs().min(99) * 10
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

    let w_before = effective_cp(eval_before_cp, has_eval_before, mate_before, has_mate_before);
    let w_after = effective_cp(eval_after_cp, has_eval_after, mate_after, has_mate_after);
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
    let wp_loss = (wp_before - wp_after).max(0.0);
    let cpl = (m_before - m_after).max(0).min(1500);
    let accuracy = (103.1668 * (-0.04354 * (wp_loss * 100.0)).exp() - 3.1669).clamp(0.0, 100.0);

    let opp_attacks_after = after.all_attacks_by(opp);
    let mover_attacks_after = after.all_attacks_by(mover);
    let gave_check = after.is_in_check(opp);
    let is_checkmate = has_mate_after && ((mover == Color::White && mate_after == 1) || (mover == Color::Black && mate_after == -1));

    let moved_attacked_after = (opp_attacks_after & (1u64 << to_sq)) != 0;
    let moved_defended_after = (mover_attacks_after & (1u64 << to_sq)) != 0;
    let cap_val = captured.map(|c| c.value()).unwrap_or(0);
    let is_sacrifice = moved_attacked_after
        && (!moved_defended_after || moved_piece.value() >= cap_val + 200)
        && moved_piece.value() >= PieceKind::Knight.value();

    // Detect fork: moved piece attacks >= 2 valuable enemy pieces (or king + piece)
    let moved_kind_after = after.squares[to_sq].map(|(_, k)| k).unwrap_or(moved_piece);
    let piece_att = after.attacks_from(to_sq, mover, moved_kind_after);
    let mut fork_targets = 0usize;
    let mut highlight_squares: Vec<String> = vec![sq_name(to_sq)];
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
    let is_fork = fork_targets >= 2;
    let (is_pin, is_skewer) = after.detect_pin_or_skewer(to_sq, mover, moved_kind_after);

    // Back-rank pressure: rook/queen lands on opp back rank giving check
    let opp_back_rank = if opp == Color::White { 0 } else { 7 };
    let is_back_rank = gave_check
        && (to_sq / 8) == opp_back_rank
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

    let is_best_exact = !best_move_uci.is_empty() && move_uci.eq_ignore_ascii_case(best_move_uci);

    // Lotus / Lichess 8-tier classification
    let (classification, badge) = if is_book {
        ("book", "B")
    } else if (is_best_exact || cpl <= 15) && is_sacrifice && m_after >= 150 && m_before >= -50 {
        ("brilliant", "!!")
    } else if is_best_exact && (is_fork || is_pin || is_skewer || is_back_rank || (m_after - m_before >= 180)) && wp_loss <= 0.015 {
        ("great", "!")
    } else if is_best_exact || (wp_loss <= 0.018 && cpl <= 20) {
        ("best", "★")
    } else if wp_loss <= 0.055 && cpl <= 55 {
        ("good", "✓")
    } else if wp_loss <= 0.115 && cpl <= 115 {
        ("inaccuracy", "?!")
    } else if wp_loss <= 0.21 && cpl <= 230 {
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
        let to_f = to_sq % 8;
        let to_r = to_sq / 8;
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

    let target_sq_str = sq_name(to_sq);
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
