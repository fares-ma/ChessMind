use std::time::Instant;

// ============================================================================
// Boss Battles Engine — Native Rust Core (`Hex King`, `Alien Pawn`, `Arcane Boss`, `Alien UFO`, `The Wall`)
// ============================================================================

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum BossStage {
    HexKing,
    AlienPawn,
    ArcaneBoss,
    AlienUfo,
    TheWall,
}

impl BossStage {
    pub fn from_str(s: &str) -> Option<Self> {
        match s.trim() {
            "hex_king" => Some(Self::HexKing),
            "alien_pawn" => Some(Self::AlienPawn),
            "arcane_boss" => Some(Self::ArcaneBoss),
            "alien_ufo" => Some(Self::AlienUfo),
            "the_wall" => Some(Self::TheWall),
            _ => None,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::HexKing => "hex_king",
            Self::AlienPawn => "alien_pawn",
            Self::ArcaneBoss => "arcane_boss",
            Self::AlienUfo => "alien_ufo",
            Self::TheWall => "the_wall",
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum BossDifficulty {
    Easy,
    Medium,
    Hard,
}

impl BossDifficulty {
    pub fn from_str(s: &str) -> Self {
        match s.trim() {
            "medium" => Self::Medium,
            "hard" => Self::Hard,
            _ => Self::Easy,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Easy => "easy",
            Self::Medium => "medium",
            Self::Hard => "hard",
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug, Hash)]
pub enum Side {
    White = 0,
    Black = 1,
}

impl Side {
    pub fn opp(self) -> Self {
        match self {
            Self::White => Self::Black,
            Self::Black => Self::White,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::White => "w",
            Self::Black => "b",
        }
    }

    pub fn from_str(s: &str) -> Option<Self> {
        match s.trim() {
            "w" | "white" => Some(Self::White),
            "b" | "black" => Some(Self::Black),
            _ => None,
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug, Hash)]
pub enum PieceKind {
    Pawn = 0,
    Knight = 1,
    Bishop = 2,
    Rook = 3,
    Queen = 4,
    King = 5,
    HexKing = 6,
    HexKnight = 7,
    HexBishop = 8,
    HexRook = 9,
    HexQueen = 10,
    AlienPawn = 11,
    AlienBeast = 12,
    ArcaneBoss = 13,
    AlienUfo = 14,
    Cow = 15,
    WallSegment = 16,
    SpearKnight = 17,
    RoyalLancer = 18,
}

impl PieceKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Pawn => "pawn",
            Self::Knight => "knight",
            Self::Bishop => "bishop",
            Self::Rook => "rook",
            Self::Queen => "queen",
            Self::King => "king",
            Self::HexKing => "hex_king",
            Self::HexKnight => "hex_knight",
            Self::HexBishop => "hex_bishop",
            Self::HexRook => "hex_rook",
            Self::HexQueen => "hex_queen",
            Self::AlienPawn => "alien_pawn",
            Self::AlienBeast => "alien_beast",
            Self::ArcaneBoss => "arcane_boss",
            Self::AlienUfo => "alien_ufo",
            Self::Cow => "cow",
            Self::WallSegment => "wall_segment",
            Self::SpearKnight => "spear_knight",
            Self::RoyalLancer => "royal_lancer",
        }
    }

    pub fn from_str(s: &str) -> Option<Self> {
        match s.trim() {
            "pawn" => Some(Self::Pawn),
            "knight" => Some(Self::Knight),
            "bishop" => Some(Self::Bishop),
            "rook" => Some(Self::Rook),
            "queen" => Some(Self::Queen),
            "king" => Some(Self::King),
            "hex_king" => Some(Self::HexKing),
            "hex_knight" => Some(Self::HexKnight),
            "hex_bishop" => Some(Self::HexBishop),
            "hex_rook" => Some(Self::HexRook),
            "hex_queen" => Some(Self::HexQueen),
            "alien_pawn" => Some(Self::AlienPawn),
            "alien_beast" => Some(Self::AlienBeast),
            "arcane_boss" => Some(Self::ArcaneBoss),
            "alien_ufo" => Some(Self::AlienUfo),
            "cow" => Some(Self::Cow),
            "wall_segment" => Some(Self::WallSegment),
            "spear_knight" => Some(Self::SpearKnight),
            "royal_lancer" => Some(Self::RoyalLancer),
            _ => None,
        }
    }

    pub fn is_royal(self) -> bool {
        matches!(self, Self::King)
    }

    pub fn is_alien(self) -> bool {
        matches!(self, Self::AlienPawn | Self::AlienBeast)
    }

    pub fn is_tractor_convertible(self) -> bool {
        matches!(self, Self::Knight | Self::Bishop | Self::Rook | Self::Queen)
    }

    pub fn arcane_energy_value(self) -> u8 {
        match self {
            Self::Pawn | Self::Cow => 1,
            Self::Knight | Self::Bishop => 3,
            Self::Rook => 5,
            Self::Queen => 9,
            _ => 0,
        }
    }

    pub fn value_cp(self) -> i32 {
        match self {
            Self::Pawn => 100,
            Self::Cow => 160,
            Self::Knight => 320,
            Self::Bishop => 335,
            Self::Rook => 500,
            Self::Queen => 900,
            Self::King => 20000,
            Self::HexKing => 1350,
            Self::HexKnight => 460,
            Self::HexBishop => 550,
            Self::HexRook => 720,
            Self::HexQueen => 1250,
            Self::AlienPawn => 260,
            Self::AlienBeast => 1150,
            Self::ArcaneBoss => 1350,
            Self::AlienUfo => 1500,
            Self::WallSegment => 0,
            Self::SpearKnight => 420,
            Self::RoyalLancer => 760,
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Slot {
    pub side: Side,
    pub kind: PieceKind,
    pub frozen_turns: u8,
    pub cow_turns: u8,
    pub shield_hp: u8,
    pub diag_attack: bool,
}

impl Slot {
    pub fn new(side: Side, kind: PieceKind) -> Self {
        Self {
            side,
            kind,
            frozen_turns: 0,
            cow_turns: 0,
            shield_hp: 0,
            diag_attack: false,
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Outcome {
    Ongoing,
    WhiteWin,
    BlackWin,
    Draw,
}

impl Outcome {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Ongoing => "ongoing",
            Self::WhiteWin => "white_win",
            Self::BlackWin => "black_win",
            Self::Draw => "draw",
        }
    }

    pub fn from_str(s: &str) -> Self {
        match s.trim() {
            "white_win" => Self::WhiteWin,
            "black_win" => Self::BlackWin,
            "draw" => Self::Draw,
            _ => Self::Ongoing,
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum ActionKind {
    Move,
    HiveMarch,
    FrostLock,
    ArcaneBlast,
    ArcaneShield,
    TractorBeam,
    WallAdvance,
    WallRetreat,
    SummonSpear,
    GravityPull,
    InstantMutate,
    WarpSwap,
}

impl ActionKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Move => "move",
            Self::HiveMarch => "hive_march",
            Self::FrostLock => "frost_lock",
            Self::ArcaneBlast => "arcane_blast",
            Self::ArcaneShield => "arcane_shield",
            Self::TractorBeam => "tractor_beam",
            Self::WallAdvance => "wall_advance",
            Self::WallRetreat => "wall_retreat",
            Self::SummonSpear => "summon_spear",
            Self::GravityPull => "gravity_pull",
            Self::InstantMutate => "instant_mutate",
            Self::WarpSwap => "warp_swap",
        }
    }

    pub fn from_str(s: &str) -> Self {
        match s.trim() {
            "hive_march" => Self::HiveMarch,
            "frost_lock" => Self::FrostLock,
            "arcane_blast" => Self::ArcaneBlast,
            "arcane_shield" => Self::ArcaneShield,
            "tractor_beam" => Self::TractorBeam,
            "wall_advance" => Self::WallAdvance,
            "wall_retreat" => Self::WallRetreat,
            "summon_spear" => Self::SummonSpear,
            "gravity_pull" => Self::GravityPull,
            "instant_mutate" => Self::InstantMutate,
            "warp_swap" => Self::WarpSwap,
            _ => Self::Move,
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct BossAction {
    pub kind: ActionKind,
    pub from: i32,
    pub to: i32,
    pub is_queen_leap: bool,
    pub promotion: Option<PieceKind>,
}

impl BossAction {
    pub fn move_sq(from: usize, to: usize) -> Self {
        Self {
            kind: ActionKind::Move,
            from: from as i32,
            to: to as i32,
            is_queen_leap: false,
            promotion: None,
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct LegalActionInfo {
    pub action: BossAction,
    pub is_capture: bool,
    pub causes_stalemate: bool,
}

#[derive(Clone, Debug)]
pub struct VisualEvent {
    pub event_type: &'static str,
    pub squares: Vec<usize>,
    pub kind: Option<PieceKind>,
}

#[derive(Clone, Debug)]
pub struct BossState {
    pub stage: BossStage,
    pub difficulty: BossDifficulty,
    pub turn: Side,
    pub turn_number: u16,
    pub white_kills: u8,
    pub queen_leap_cd: u8,
    pub hive_march_cd: u8,
    pub arcane_energy: u8,
    pub arcane_shield_hp: u8,
    pub mothership_used: bool,
    pub wall_rank: i32,
    pub wall_hp: u8,
    pub wall_t5_applied: bool,
    pub special_cd: u8,
    pub mutate_charges: u8,
    /// Per-match random seed for the bot's tie-breaking and Easy noise.
    /// Not part of the rules or the repetition hash; 0 = fixed (tests).
    pub seed: u32,
    pub black_castling: u8,
    pub outcome: Outcome,
    pub outcome_reason: String,
    pub board: [Option<Slot>; 64],
    pub history_hashes: Vec<u64>,
}

impl BossState {
    pub fn new(stage: BossStage, difficulty: BossDifficulty) -> Self {
        let mut board = [None; 64];
        let back_rank = [
            PieceKind::Rook,
            PieceKind::Knight,
            PieceKind::Bishop,
            PieceKind::Queen,
            PieceKind::King,
            PieceKind::Bishop,
            PieceKind::Knight,
            PieceKind::Rook,
        ];
        for (f, &kind) in back_rank.iter().enumerate() {
            board[7 * 8 + f] = Some(Slot::new(Side::Black, kind));
            board[6 * 8 + f] = Some(Slot::new(Side::Black, PieceKind::Pawn));
        }

        let mut arcane_energy = 0;
        let mut arcane_shield_hp = 0;
        let mut wall_rank = -1;
        let mut wall_hp = 0;
        match stage {
            BossStage::HexKing => {
                board[4] = Some(Slot::new(Side::White, PieceKind::King));
                board[12] = Some(Slot {
                    side: Side::White,
                    kind: PieceKind::HexKing,
                    frozen_turns: 0,
                    cow_turns: 0,
                    shield_hp: 2,
                    diag_attack: false,
                });
            }
            BossStage::AlienPawn => {
                board[4] = Some(Slot::new(Side::White, PieceKind::King));
                board[11] = Some(Slot::new(Side::White, PieceKind::AlienPawn));
                board[12] = Some(Slot::new(Side::White, PieceKind::AlienPawn));
            }
            BossStage::ArcaneBoss => {
                board[4] = Some(Slot::new(Side::White, PieceKind::King));
                board[12] = Some(Slot::new(Side::White, PieceKind::ArcaneBoss));
                arcane_energy = 5;
                arcane_shield_hp = 1;
            }
            BossStage::AlienUfo => {
                board[4] = Some(Slot::new(Side::White, PieceKind::King));
                board[12] = Some(Slot::new(Side::White, PieceKind::AlienUfo));
            }
            BossStage::TheWall => {
                board[4] = Some(Slot::new(Side::White, PieceKind::King));
                wall_rank = 1;
                wall_hp = 6;
                for f in 0..8 {
                    board[8 + f] = Some(Slot::new(Side::White, PieceKind::WallSegment));
                }
            }
        }

        let mut s = Self {
            stage,
            difficulty,
            turn: Side::White,
            turn_number: 1,
            white_kills: 0,
            queen_leap_cd: 0,
            hive_march_cd: 0,
            arcane_energy,
            arcane_shield_hp,
            mothership_used: false,
            wall_rank,
            wall_hp,
            wall_t5_applied: false,
            special_cd: 0,
            mutate_charges: 0,
            seed: 0,
            black_castling: 3,
            outcome: Outcome::Ongoing,
            outcome_reason: String::new(),
            board,
            history_hashes: Vec::with_capacity(64),
        };
        let h = s.zobrist_hash();
        s.history_hashes.push(h);
        s
    }

    pub fn zobrist_hash(&self) -> u64 {
        let mut h: u64 = 0x9E37_79B9_7F4A_7C15;
        for (sq, cell) in self.board.iter().enumerate() {
            if let Some(slot) = cell {
                let code = ((slot.side as u64) << 15)
                    | ((slot.kind as u64 + 1) << 10)
                    | ((slot.frozen_turns as u64) << 6)
                    | ((slot.cow_turns as u64) << 3)
                    | ((slot.shield_hp as u64) << 1)
                    | (slot.diag_attack as u64);
                h ^= splitmix64(((sq as u64 + 1) << 16) ^ code);
            }
        }
        h ^= splitmix64(
            ((self.turn as u64) << 32)
                | ((self.black_castling as u64) << 28)
                | ((self.queen_leap_cd as u64) << 23)
                | ((self.hive_march_cd as u64) << 18)
                | ((self.arcane_energy as u64) << 12)
                | ((self.arcane_shield_hp as u64) << 10)
                | (((self.wall_rank + 2) as u64) << 6)
                | ((self.wall_hp as u64) << 2)
                | ((self.special_cd as u64) << 40)
                | ((self.mutate_charges as u64) << 46)
                | ((self.wall_t5_applied as u64) << 1)
                | (self.mothership_used as u64),
        );
        h
    }

    pub fn find_king(&self, side: Side) -> Option<usize> {
        self.find_kind(side, PieceKind::King).or_else(|| {
            self.board
                .iter()
                .position(|c| matches!(c, Some(s) if s.side == side && s.kind.is_royal()))
        })
    }

    pub fn find_kind(&self, side: Side, kind: PieceKind) -> Option<usize> {
        self.board
            .iter()
            .position(|c| matches!(c, Some(s) if s.side == side && s.kind == kind))
    }

    pub fn alien_count(&self) -> usize {
        self.board
            .iter()
            .filter(|c| matches!(c, Some(s) if s.side == Side::White && s.kind.is_alien()))
            .count()
    }

    pub fn is_square_attacked(&self, sq: usize, by: Side) -> bool {
        let tf = (sq % 8) as i32;
        let tr = (sq / 8) as i32;

        for (i, cell) in self.board.iter().enumerate() {
            let Some(slot) = cell else { continue };
            if slot.side != by || slot.frozen_turns > 0 {
                continue;
            }
            let f = (i % 8) as i32;
            let r = (i / 8) as i32;
            let df = tf - f;
            let dr = tr - r;
            if df == 0 && dr == 0 {
                continue;
            }
            let adf = df.abs();
            let adr = dr.abs();

            match slot.kind {
                PieceKind::Pawn => {
                    let dir = if by == Side::White { 1 } else { -1 };
                    if dr == dir && adf == 1 {
                        return true;
                    }
                }
                PieceKind::AlienPawn => {
                    if dr == 1 && adf == 1 {
                        return true;
                    }
                }
                PieceKind::Knight => {
                    if (adf == 1 && adr == 2) || (adf == 2 && adr == 1) {
                        return true;
                    }
                }
                PieceKind::HexKnight => {
                    if (adf == 1 && adr == 2)
                        || (adf == 2 && adr == 1)
                        || (adf <= 1 && adr <= 1)
                    {
                        return true;
                    }
                }
                PieceKind::King | PieceKind::Cow => {
                    if adf <= 1 && adr <= 1 {
                        return true;
                    }
                }
                PieceKind::HexKing => {
                    if (df == 0 || dr == 0 || adf == adr) && adf <= 2 && adr <= 2 {
                        return true;
                    }
                }
                PieceKind::Bishop => {
                    if adf == adr && self.ray_clear(f, r, df.signum(), dr.signum(), tf, tr) {
                        return true;
                    }
                }
                PieceKind::HexBishop => {
                    if adf == adr {
                        return true;
                    }
                }
                PieceKind::Rook => {
                    if (df == 0 || dr == 0)
                        && self.ray_clear(f, r, df.signum(), dr.signum(), tf, tr)
                    {
                        return true;
                    }
                }
                PieceKind::HexRook => {
                    if df == 0 || dr == 0 {
                        return true;
                    }
                }
                PieceKind::Queen | PieceKind::AlienBeast => {
                    if (df == 0 || dr == 0 || adf == adr)
                        && self.ray_clear(f, r, df.signum(), dr.signum(), tf, tr)
                    {
                        return true;
                    }
                }
                PieceKind::HexQueen => {
                    if df == 0 || dr == 0 || adf == adr {
                        return true;
                    }
                }
                PieceKind::ArcaneBoss => {
                    if ((df == 0 || dr == 0 || adf == adr)
                        && self.ray_clear(f, r, df.signum(), dr.signum(), tf, tr))
                        || ((adf == 1 && adr == 2) || (adf == 2 && adr == 1))
                    {
                        return true;
                    }
                }
                PieceKind::AlienUfo => {
                    if self.ufo_reaches_square(i, sq) {
                        return true;
                    }
                }
                PieceKind::WallSegment => {}
                PieceKind::SpearKnight => {
                    if df == 0 && (dr == 1 || dr == 3) {
                        return true;
                    }
                    if slot.diag_attack && dr == 1 && adf == 1 {
                        return true;
                    }
                }
                PieceKind::RoyalLancer => {
                    if (df == 0 && (adr == 1 || adr == 3)) || (dr == 0 && (adf == 1 || adf == 3)) {
                        return true;
                    }
                }
            }
        }
        false
    }

    fn ufo_reaches_square(&self, from: usize, target: usize) -> bool {
        let f = (from % 8) as i32;
        let r = (from / 8) as i32;
        let tf = (target % 8) as i32;
        let tr = (target / 8) as i32;
        let df = tf - f;
        let dr = tr - r;
        let adf = df.abs();
        let adr = dr.abs();

        // 1) Queen rays
        if (df == 0 || dr == 0 || adf == adr)
            && self.ray_clear(f, r, df.signum(), dr.signum(), tf, tr)
        {
            return true;
        }
        // 2) Grasshopper: square immediately after the first hurdle on any Queen ray
        if df == 0 || dr == 0 || adf == adr {
            let sf = df.signum();
            let sr = dr.signum();
            let mut cf = f + sf;
            let mut cr = r + sr;
            let mut jumped = false;
            while (0..8).contains(&cf) && (0..8).contains(&cr) {
                let csq = (cr as usize) * 8 + (cf as usize);
                if !jumped {
                    if self.board[csq].is_some() {
                        jumped = true;
                    }
                } else {
                    if csq == target {
                        return true;
                    }
                    break;
                }
                cf += sf;
                cr += sr;
            }
        }
        // 3) Knightrider
        for &(kf, kr) in &KNIGHT_DELTAS {
            let mut cf = f + kf;
            let mut cr = r + kr;
            while (0..8).contains(&cf) && (0..8).contains(&cr) {
                let csq = (cr as usize) * 8 + (cf as usize);
                if csq == target {
                    return true;
                }
                if self.board[csq].is_some() {
                    break;
                }
                cf += kf;
                cr += kr;
            }
        }
        false
    }

    fn ray_clear(&self, mut f: i32, mut r: i32, sf: i32, sr: i32, tf: i32, tr: i32) -> bool {
        loop {
            f += sf;
            r += sr;
            if f == tf && r == tr {
                return true;
            }
            if !(0..8).contains(&f) || !(0..8).contains(&r) {
                return false;
            }
            if self.board[(r as usize) * 8 + (f as usize)].is_some() {
                return false;
            }
        }
    }

    pub fn is_in_check(&self, side: Side) -> bool {
        if let Some(ksq) = self.find_king(side) {
            self.is_square_attacked(ksq, side.opp())
        } else {
            false
        }
    }

    fn arcane_reach_squares(&self, sq: usize) -> Vec<usize> {
        let mut dests = Vec::new();
        let mut seen = [false; 64];
        let f = (sq % 8) as i32;
        let r = (sq / 8) as i32;

        // Queen rays
        for &(df, dr) in &KING_DELTAS {
            let mut nf = f + df;
            let mut nr = r + dr;
            while (0..8).contains(&nf) && (0..8).contains(&nr) {
                let nsq = (nr as usize) * 8 + (nf as usize);
                match self.board[nsq] {
                    None => {
                        if !seen[nsq] {
                            seen[nsq] = true;
                            dests.push(nsq);
                        }
                    }
                    Some(t) => {
                        if t.side == Side::Black && !seen[nsq] {
                            seen[nsq] = true;
                            dests.push(nsq);
                        }
                        break;
                    }
                }
                nf += df;
                nr += dr;
            }
        }
        // Knight jumps
        for &(df, dr) in &KNIGHT_DELTAS {
            let nf = f + df;
            let nr = r + dr;
            if (0..8).contains(&nf) && (0..8).contains(&nr) {
                let nsq = (nr as usize) * 8 + (nf as usize);
                if !matches!(self.board[nsq], Some(t) if t.side == Side::White) && !seen[nsq] {
                    seen[nsq] = true;
                    dests.push(nsq);
                }
            }
        }
        dests
    }

    fn ufo_reach_squares(&self, sq: usize) -> Vec<usize> {
        let mut dests = Vec::new();
        let mut seen = [false; 64];
        let f = (sq % 8) as i32;
        let r = (sq / 8) as i32;

        // 1) Queen rays + Grasshopper
        for &(df, dr) in &KING_DELTAS {
            let mut nf = f + df;
            let mut nr = r + dr;
            let mut hit_hurdle = false;
            while (0..8).contains(&nf) && (0..8).contains(&nr) {
                let nsq = (nr as usize) * 8 + (nf as usize);
                if !hit_hurdle {
                    match self.board[nsq] {
                        None => {
                            if !seen[nsq] {
                                seen[nsq] = true;
                                dests.push(nsq);
                            }
                        }
                        Some(t) => {
                            if t.side == Side::Black && !seen[nsq] {
                                seen[nsq] = true;
                                dests.push(nsq);
                            }
                            hit_hurdle = true;
                        }
                    }
                } else {
                    if !matches!(self.board[nsq], Some(t) if t.side == Side::White) && !seen[nsq] {
                        seen[nsq] = true;
                        dests.push(nsq);
                    }
                    break;
                }
                nf += df;
                nr += dr;
            }
        }
        // 2) Knightrider
        for &(df, dr) in &KNIGHT_DELTAS {
            let mut nf = f + df;
            let mut nr = r + dr;
            while (0..8).contains(&nf) && (0..8).contains(&nr) {
                let nsq = (nr as usize) * 8 + (nf as usize);
                match self.board[nsq] {
                    None => {
                        if !seen[nsq] {
                            seen[nsq] = true;
                            dests.push(nsq);
                        }
                    }
                    Some(t) => {
                        if t.side == Side::Black && !seen[nsq] {
                            seen[nsq] = true;
                            dests.push(nsq);
                        }
                        break;
                    }
                }
                nf += df;
                nr += dr;
            }
        }
        dests
    }

    pub fn generate_pseudo_actions(&self) -> Vec<BossAction> {
        let mut out = Vec::with_capacity(64);
        if self.outcome != Outcome::Ongoing {
            return out;
        }
        let side = self.turn;

        if side == Side::White && self.stage == BossStage::HexKing && self.special_cd == 0 {
            if let Some(joker_sq) = self.find_kind(Side::White, PieceKind::HexKing) {
                let jf = (joker_sq % 8) as i32;
                let jr = (joker_sq / 8) as i32;
                let mut added = [false; 64];
                for sq in 0..64 {
                    if let Some(t) = self.board[sq] {
                        if t.side == Side::Black && t.kind != PieceKind::King {
                            let dist = ((sq % 8) as i32 - jf)
                                .abs()
                                .max(((sq / 8) as i32 - jr).abs());
                            if dist <= 4 {
                                added[sq] = true;
                                out.push(BossAction {
                                    kind: ActionKind::GravityPull,
                                    from: joker_sq as i32,
                                    to: sq as i32,
                                    is_queen_leap: false,
                                    promotion: None,
                                });
                            }
                        }
                    }
                }
                if let Some(wk_sq) = self.find_king(Side::White) {
                    let kf = (wk_sq % 8) as i32;
                    let kr = (wk_sq / 8) as i32;
                    for (df, dr) in KING_DELTAS {
                        let nf = kf + df;
                        let nr = kr + dr;
                        if (0..8).contains(&nf) && (0..8).contains(&nr) {
                            let nsq = (nr as usize) * 8 + (nf as usize);
                            if self.board[nsq].is_none() && !added[nsq] {
                                out.push(BossAction {
                                    kind: ActionKind::GravityPull,
                                    from: joker_sq as i32,
                                    to: nsq as i32,
                                    is_queen_leap: false,
                                    promotion: None,
                                });
                            }
                        }
                    }
                }
            }
        }

        if side == Side::White && self.stage == BossStage::AlienPawn && self.mutate_charges > 0 {
            for sq in 0..64 {
                if matches!(
                    self.board[sq],
                    Some(Slot {
                        side: Side::White,
                        kind: PieceKind::AlienPawn,
                        ..
                    })
                ) {
                    out.push(BossAction {
                        kind: ActionKind::InstantMutate,
                        from: -1,
                        to: sq as i32,
                        is_queen_leap: false,
                        promotion: None,
                    });
                }
            }
        }

        if side == Side::White && self.stage == BossStage::AlienPawn && self.hive_march_cd == 0 {
            for sq in 0..56 {
                if matches!(
                    self.board[sq],
                    Some(Slot {
                        side: Side::White,
                        kind: PieceKind::AlienPawn,
                        ..
                    })
                ) && self.board[sq + 8].is_none()
                {
                    out.push(BossAction {
                        kind: ActionKind::HiveMarch,
                        from: -1,
                        to: -1,
                        is_queen_leap: false,
                        promotion: None,
                    });
                    break;
                }
            }
        }

        // Stage 3 Arcane Boss Active Abilities
        if side == Side::White && self.stage == BossStage::ArcaneBoss {
            if self.arcane_energy >= 5 {
                for (sq, cell) in self.board.iter().enumerate() {
                    if let Some(t) = cell {
                        if t.side == Side::Black
                            && t.kind != PieceKind::King
                            && t.frozen_turns == 0
                        {
                            out.push(BossAction {
                                kind: ActionKind::FrostLock,
                                from: -1,
                                to: sq as i32,
                                is_queen_leap: false,
                                promotion: None,
                            });
                        }
                    }
                }
            }
            if self.arcane_energy >= 10 {
                if let Some(ab_sq) = self.find_kind(Side::White, PieceKind::ArcaneBoss) {
                    for center in self.arcane_reach_squares(ab_sq) {
                        if self.has_blast_target(center) {
                            out.push(BossAction {
                                kind: ActionKind::ArcaneBlast,
                                from: ab_sq as i32,
                                to: center as i32,
                                is_queen_leap: false,
                                promotion: None,
                            });
                        }
                    }
                }
            }
            if self.arcane_energy >= 12 && self.arcane_shield_hp == 0 {
                out.push(BossAction {
                    kind: ActionKind::ArcaneShield,
                    from: -1,
                    to: -1,
                    is_queen_leap: false,
                    promotion: None,
                });
            }
        }

        if side == Side::White && self.stage == BossStage::AlienUfo && self.special_cd == 0 {
            if let Some(ufo_sq) = self.find_kind(Side::White, PieceKind::AlienUfo) {
                let mut added = [false; 64];
                for sq in 0..64 {
                    if let Some(t) = self.board[sq] {
                        if t.side == Side::Black && t.kind == PieceKind::Cow {
                            added[sq] = true;
                            out.push(BossAction {
                                kind: ActionKind::WarpSwap,
                                from: ufo_sq as i32,
                                to: sq as i32,
                                is_queen_leap: false,
                                promotion: None,
                            });
                        }
                    }
                }
                if let Some(wk_sq) = self.find_king(Side::White) {
                    let kf = (wk_sq % 8) as i32;
                    let kr = (wk_sq / 8) as i32;
                    for (df, dr) in KING_DELTAS {
                        let nf = kf + df;
                        let nr = kr + dr;
                        if (0..8).contains(&nf) && (0..8).contains(&nr) {
                            let nsq = (nr as usize) * 8 + (nf as usize);
                            if self.board[nsq].is_none() && !added[nsq] {
                                out.push(BossAction {
                                    kind: ActionKind::WarpSwap,
                                    from: ufo_sq as i32,
                                    to: nsq as i32,
                                    is_queen_leap: false,
                                    promotion: None,
                                });
                            }
                        }
                    }
                }
            }
        }

        if side == Side::White
            && self.stage == BossStage::TheWall
            && self.wall_hp > 0
            && self.wall_rank >= 0
        {
            if self.wall_rank < 6 {
                out.push(BossAction {
                    kind: ActionKind::WallAdvance,
                    from: -1,
                    to: -1,
                    is_queen_leap: false,
                    promotion: None,
                });
            }
            if self.wall_rank > 0 {
                out.push(BossAction {
                    kind: ActionKind::WallRetreat,
                    from: -1,
                    to: -1,
                    is_queen_leap: false,
                    promotion: None,
                });
            }
            // Spear Knights only move forward, so a summon onto rank 8 would be a
            // dead piece: summoning needs a front rank of 7 or lower.
            let front_rank = self.wall_rank + 1;
            if front_rank <= 6 {
                for f in 0..8 {
                    let sq = (front_rank as usize) * 8 + f;
                    if self.board[sq].is_none() {
                        out.push(BossAction {
                            kind: ActionKind::SummonSpear,
                            from: -1,
                            to: sq as i32,
                            is_queen_leap: false,
                            promotion: None,
                        });
                    }
                }
            }
        }

        for sq in 0..64 {
            let Some(slot) = self.board[sq] else { continue };
            if slot.side != side || slot.frozen_turns > 0 {
                continue;
            }
            let f = (sq % 8) as i32;
            let r = (sq / 8) as i32;

            match slot.kind {
                PieceKind::Pawn => {
                    if r > 0 {
                        let fwd = ((r - 1) as usize) * 8 + (f as usize);
                        if self.board[fwd].is_none() {
                            if r - 1 == 0 {
                                out.push(BossAction {
                                    kind: ActionKind::Move,
                                    from: sq as i32,
                                    to: fwd as i32,
                                    is_queen_leap: false,
                                    promotion: Some(PieceKind::Queen),
                                });
                            } else {
                                out.push(BossAction::move_sq(sq, fwd));
                                if r == 6 {
                                    let fwd2 = ((r - 2) as usize) * 8 + (f as usize);
                                    if self.board[fwd2].is_none() {
                                        out.push(BossAction::move_sq(sq, fwd2));
                                    }
                                }
                            }
                        }
                        for df in [-1, 1] {
                            let nf = f + df;
                            if (0..8).contains(&nf) {
                                let cap = ((r - 1) as usize) * 8 + (nf as usize);
                                if matches!(self.board[cap], Some(t) if t.side == Side::White) {
                                    out.push(BossAction {
                                        kind: ActionKind::Move,
                                        from: sq as i32,
                                        to: cap as i32,
                                        is_queen_leap: false,
                                        promotion: if r - 1 == 0 {
                                            Some(PieceKind::Queen)
                                        } else {
                                            None
                                        },
                                    });
                                }
                            }
                        }
                    }
                }
                PieceKind::AlienPawn => {
                    if r < 7 {
                        let fwd = ((r + 1) as usize) * 8 + (f as usize);
                        if self.board[fwd].is_none() {
                            out.push(BossAction {
                                kind: ActionKind::Move,
                                from: sq as i32,
                                to: fwd as i32,
                                is_queen_leap: false,
                                promotion: if r + 1 == 7 {
                                    Some(PieceKind::AlienBeast)
                                } else {
                                    None
                                },
                            });
                            if r == 1 {
                                let fwd2 = ((r + 2) as usize) * 8 + (f as usize);
                                if self.board[fwd2].is_none() {
                                    out.push(BossAction::move_sq(sq, fwd2));
                                }
                            }
                        }
                        for df in [-1, 1] {
                            let nf = f + df;
                            if (0..8).contains(&nf) {
                                let cap = ((r + 1) as usize) * 8 + (nf as usize);
                                if matches!(self.board[cap], Some(t) if t.side == Side::Black) {
                                    out.push(BossAction {
                                        kind: ActionKind::Move,
                                        from: sq as i32,
                                        to: cap as i32,
                                        is_queen_leap: false,
                                        promotion: if r + 1 == 7 {
                                            Some(PieceKind::AlienBeast)
                                        } else {
                                            None
                                        },
                                    });
                                }
                            }
                        }
                    }
                }
                PieceKind::Knight => self.push_jumps(sq, side, &KNIGHT_DELTAS, &mut out),
                PieceKind::HexKnight => {
                    self.push_jumps(sq, side, &KNIGHT_DELTAS, &mut out);
                    self.push_jumps(sq, side, &KING_DELTAS, &mut out);
                }
                PieceKind::Cow => self.push_jumps(sq, side, &KING_DELTAS, &mut out),
                PieceKind::King => {
                    self.push_jumps(sq, side, &KING_DELTAS, &mut out);
                    if side == Side::Black && sq == 60 && !self.is_in_check(Side::Black) {
                        if (self.black_castling & 1) != 0
                            && self.board[61].is_none()
                            && self.board[62].is_none()
                            && matches!(
                                self.board[63],
                                Some(Slot {
                                    side: Side::Black,
                                    kind: PieceKind::Rook,
                                    frozen_turns: 0,
                                    ..
                                })
                            )
                            && !self.is_square_attacked(61, Side::White)
                            && !self.is_square_attacked(62, Side::White)
                        {
                            out.push(BossAction::move_sq(60, 62));
                        }
                        if (self.black_castling & 2) != 0
                            && self.board[59].is_none()
                            && self.board[58].is_none()
                            && self.board[57].is_none()
                            && matches!(
                                self.board[56],
                                Some(Slot {
                                    side: Side::Black,
                                    kind: PieceKind::Rook,
                                    frozen_turns: 0,
                                    ..
                                })
                            )
                            && !self.is_square_attacked(59, Side::White)
                            && !self.is_square_attacked(58, Side::White)
                        {
                            out.push(BossAction::move_sq(60, 58));
                        }
                    }
                }
                PieceKind::HexKing => {
                    for &(df, dr) in &KING_DELTAS {
                        for dist in [1, 2] {
                            let nf = f + df * dist;
                            let nr = r + dr * dist;
                            if (0..8).contains(&nf) && (0..8).contains(&nr) {
                                let nsq = (nr as usize) * 8 + (nf as usize);
                                if !matches!(self.board[nsq], Some(t) if t.side == side) {
                                    out.push(BossAction::move_sq(sq, nsq));
                                }
                            }
                        }
                    }
                    if self.queen_leap_cd == 0 {
                        for &(df, dr) in &KING_DELTAS {
                            for dist in 3..=7 {
                                let nf = f + df * dist;
                                let nr = r + dr * dist;
                                if !(0..8).contains(&nf) || !(0..8).contains(&nr) {
                                    break;
                                }
                                let nsq = (nr as usize) * 8 + (nf as usize);
                                if !matches!(self.board[nsq], Some(t) if t.side == side) {
                                    out.push(BossAction {
                                        kind: ActionKind::Move,
                                        from: sq as i32,
                                        to: nsq as i32,
                                        is_queen_leap: true,
                                        promotion: None,
                                    });
                                }
                            }
                        }
                    }
                }
                PieceKind::Bishop => self.push_slides(sq, side, &BISHOP_DIRS, false, &mut out),
                PieceKind::HexBishop => self.push_slides(sq, side, &BISHOP_DIRS, true, &mut out),
                PieceKind::Rook => self.push_slides(sq, side, &ROOK_DIRS, false, &mut out),
                PieceKind::HexRook => self.push_slides(sq, side, &ROOK_DIRS, true, &mut out),
                PieceKind::Queen | PieceKind::AlienBeast => {
                    self.push_slides(sq, side, &KING_DELTAS, false, &mut out)
                }
                PieceKind::HexQueen => self.push_slides(sq, side, &KING_DELTAS, true, &mut out),
                PieceKind::ArcaneBoss => {
                    for dest in self.arcane_reach_squares(sq) {
                        out.push(BossAction::move_sq(sq, dest));
                    }
                }
                PieceKind::AlienUfo => {
                    for dest in self.ufo_reach_squares(sq) {
                        if matches!(
                            self.board[dest],
                            Some(t) if t.side == Side::Black && t.kind.is_tractor_convertible()
                        ) {
                            out.push(BossAction {
                                kind: ActionKind::TractorBeam,
                                from: sq as i32,
                                to: dest as i32,
                                is_queen_leap: false,
                                promotion: None,
                            });
                        } else {
                            out.push(BossAction::move_sq(sq, dest));
                        }
                    }
                }
                PieceKind::WallSegment => {}
                PieceKind::SpearKnight => {
                    for step in [1, 3] {
                        let nr = r + step;
                        if nr < 8 {
                            let nsq = (nr as usize) * 8 + (f as usize);
                            if !matches!(self.board[nsq], Some(t) if t.side == side) {
                                out.push(BossAction {
                                    kind: ActionKind::Move,
                                    from: sq as i32,
                                    to: nsq as i32,
                                    is_queen_leap: false,
                                    promotion: if nr == 7 {
                                        Some(PieceKind::RoyalLancer)
                                    } else {
                                        None
                                    },
                                });
                            }
                        }
                    }
                    if slot.diag_attack && r + 1 < 8 {
                        for df in [-1, 1] {
                            let nf = f + df;
                            if (0..8).contains(&nf) {
                                let nsq = ((r + 1) as usize) * 8 + (nf as usize);
                                if matches!(self.board[nsq], Some(t) if t.side == Side::Black) {
                                    out.push(BossAction {
                                        kind: ActionKind::Move,
                                        from: sq as i32,
                                        to: nsq as i32,
                                        is_queen_leap: false,
                                        promotion: if r + 1 == 7 {
                                            Some(PieceKind::RoyalLancer)
                                        } else {
                                            None
                                        },
                                    });
                                }
                            }
                        }
                    }
                }
                PieceKind::RoyalLancer => {
                    for &(df, dr) in &ROOK_DIRS {
                        for dist in [1, 3] {
                            let nf = f + df * dist;
                            let nr = r + dr * dist;
                            if (0..8).contains(&nf) && (0..8).contains(&nr) {
                                let nsq = (nr as usize) * 8 + (nf as usize);
                                if !matches!(self.board[nsq], Some(t) if t.side == side) {
                                    out.push(BossAction::move_sq(sq, nsq));
                                }
                            }
                        }
                    }
                }
            }
        }
        out
    }

    fn has_blast_target(&self, center: usize) -> bool {
        let cf = (center % 8) as i32;
        let cr = (center / 8) as i32;
        for dr in -1..=1 {
            for df in -1..=1 {
                let nf = cf + df;
                let nr = cr + dr;
                if (0..8).contains(&nf) && (0..8).contains(&nr) {
                    let nsq = (nr as usize) * 8 + (nf as usize);
                    if matches!(self.board[nsq], Some(t) if t.side == Side::Black && t.kind != PieceKind::King)
                    {
                        return true;
                    }
                }
            }
        }
        false
    }

    fn push_jumps(&self, sq: usize, side: Side, deltas: &[(i32, i32)], out: &mut Vec<BossAction>) {
        let f = (sq % 8) as i32;
        let r = (sq / 8) as i32;
        for &(df, dr) in deltas {
            let nf = f + df;
            let nr = r + dr;
            if (0..8).contains(&nf) && (0..8).contains(&nr) {
                let nsq = (nr as usize) * 8 + (nf as usize);
                if !matches!(self.board[nsq], Some(t) if t.side == side) {
                    out.push(BossAction::move_sq(sq, nsq));
                }
            }
        }
    }

    fn push_slides(
        &self,
        sq: usize,
        side: Side,
        dirs: &[(i32, i32)],
        jump_obstacles: bool,
        out: &mut Vec<BossAction>,
    ) {
        let f = (sq % 8) as i32;
        let r = (sq / 8) as i32;
        for &(df, dr) in dirs {
            let mut nf = f + df;
            let mut nr = r + dr;
            while (0..8).contains(&nf) && (0..8).contains(&nr) {
                let nsq = (nr as usize) * 8 + (nf as usize);
                match self.board[nsq] {
                    None => out.push(BossAction::move_sq(sq, nsq)),
                    Some(t) => {
                        if t.side != side {
                            out.push(BossAction::move_sq(sq, nsq));
                        }
                        if !jump_obstacles {
                            break;
                        }
                    }
                }
                nf += df;
                nr += dr;
            }
        }
    }

    pub fn apply_unchecked(&self, action: BossAction) -> Option<(Self, bool, Vec<VisualEvent>)> {
        let mut next = self.clone();
        let mut events = Vec::new();
        let side = self.turn;
        let mut was_capture = false;
        let mut used_queen_leap = false;
        let mut used_hive_march = false;
        let mut used_special = false;

        match action.kind {
            ActionKind::GravityPull => {
                if side != Side::White || self.stage != BossStage::HexKing || self.special_cd != 0 {
                    return None;
                }
                let from_sq = usize::try_from(action.from).ok()?;
                let target_sq = usize::try_from(action.to).ok()?;
                if from_sq >= 64 || target_sq >= 64 {
                    return None;
                }
                let joker = self.board[from_sq]?;
                if joker.side != Side::White || joker.kind != PieceKind::HexKing {
                    return None;
                }
                if let Some(target) = self.board[target_sq] {
                    if target.side != Side::Black || target.kind == PieceKind::King {
                        return None;
                    }
                    let jf = (from_sq % 8) as i32;
                    let jr = (from_sq / 8) as i32;
                    let tf = (target_sq % 8) as i32;
                    let tr = (target_sq / 8) as i32;
                    if (tf - jf).abs().max((tr - jr).abs()) > 4 {
                        return None;
                    }
                    let df = (jf - tf).signum();
                    let dr = (jr - tr).signum();
                    let mut dst_sq = target_sq;
                    for step in 1..=2 {
                        let nf = tf + df * step;
                        let nr = tr + dr * step;
                        if !(0..8).contains(&nf) || !(0..8).contains(&nr) {
                            break;
                        }
                        let cand = (nr as usize) * 8 + (nf as usize);
                        if cand == from_sq || next.board[cand].is_some() {
                            break;
                        }
                        dst_sq = cand;
                    }
                    let mut pulled = target;
                    pulled.frozen_turns = pulled.frozen_turns.max(1);
                    if dst_sq != target_sq {
                        next.board[target_sq] = None;
                        if target_sq == 63 {
                            next.black_castling &= !1;
                        }
                        if target_sq == 56 {
                            next.black_castling &= !2;
                        }
                    }
                    next.board[dst_sq] = Some(pulled);
                    events.push(VisualEvent {
                        event_type: "gravity_pull",
                        squares: vec![from_sq, dst_sq],
                        kind: Some(target.kind),
                    });
                } else {
                    let wk_sq = self.find_king(Side::White)?;
                    let adj = ((target_sq % 8) as i32 - (wk_sq % 8) as i32)
                        .abs()
                        .max(((target_sq / 8) as i32 - (wk_sq / 8) as i32).abs())
                        == 1;
                    if !adj {
                        return None;
                    }
                    next.board[target_sq] = Some(joker);
                    next.board[from_sq] = None;
                    events.push(VisualEvent {
                        event_type: "gravity_pull",
                        squares: vec![from_sq, target_sq],
                        kind: Some(PieceKind::HexKing),
                    });
                }
                next.special_cd = 3;
                used_special = true;
            }
            ActionKind::InstantMutate => {
                if side != Side::White || self.stage != BossStage::AlienPawn || self.mutate_charges == 0 {
                    return None;
                }
                let sq = usize::try_from(action.to).ok()?;
                if sq >= 64 {
                    return None;
                }
                let mut pawn = next.board[sq]?;
                if pawn.side != Side::White || pawn.kind != PieceKind::AlienPawn {
                    return None;
                }
                pawn.kind = PieceKind::AlienBeast;
                next.board[sq] = Some(pawn);
                next.mutate_charges -= 1;
                events.push(VisualEvent {
                    event_type: "alien_evolve",
                    squares: vec![sq],
                    kind: Some(PieceKind::AlienBeast),
                });
            }
            ActionKind::WarpSwap => {
                if side != Side::White || self.stage != BossStage::AlienUfo || self.special_cd != 0 {
                    return None;
                }
                let from_sq = usize::try_from(action.from).ok()?;
                let target_sq = usize::try_from(action.to).ok()?;
                if from_sq >= 64 || target_sq >= 64 {
                    return None;
                }
                let ufo = self.board[from_sq]?;
                if ufo.side != Side::White || ufo.kind != PieceKind::AlienUfo {
                    return None;
                }
                if let Some(target) = self.board[target_sq] {
                    if target.side != Side::Black || target.kind != PieceKind::Cow {
                        return None;
                    }
                    next.board[target_sq] = Some(ufo);
                    next.board[from_sq] = Some(target);
                } else {
                    let wk_sq = self.find_king(Side::White)?;
                    let adj = ((target_sq % 8) as i32 - (wk_sq % 8) as i32)
                        .abs()
                        .max(((target_sq / 8) as i32 - (wk_sq / 8) as i32).abs())
                        == 1;
                    if !adj {
                        return None;
                    }
                    next.board[target_sq] = Some(ufo);
                    next.board[from_sq] = None;
                }
                next.special_cd = 3;
                used_special = true;
                events.push(VisualEvent {
                    event_type: "warp_swap",
                    squares: vec![from_sq, target_sq],
                    kind: Some(PieceKind::AlienUfo),
                });
            }
            ActionKind::HiveMarch => {
                if side != Side::White
                    || self.stage != BossStage::AlienPawn
                    || self.hive_march_cd != 0
                {
                    return None;
                }
                next.hive_march_cd = 3;
                used_hive_march = true;
                let mut moved_squares = Vec::new();
                let mut evolved_squares = Vec::new();
                for rank in (1..=6).rev() {
                    for file in 0..8 {
                        let sq = rank * 8 + file;
                        if !matches!(
                            next.board[sq],
                            Some(Slot {
                                side: Side::White,
                                kind: PieceKind::AlienPawn,
                                ..
                            })
                        ) {
                            continue;
                        }
                        let dst = sq + 8;
                        if next.board[dst].is_some() {
                            continue;
                        }
                        let mut test = next.clone();
                        test.board[sq] = None;
                        let promoted = (dst / 8) == 7;
                        test.board[dst] = Some(Slot::new(
                            Side::White,
                            if promoted {
                                PieceKind::AlienBeast
                            } else {
                                PieceKind::AlienPawn
                            },
                        ));
                        if test.is_in_check(Side::White) {
                            continue;
                        }
                        next.board = test.board;
                        moved_squares.push(dst);
                        if promoted {
                            evolved_squares.push(dst);
                        }
                    }
                }
                if moved_squares.is_empty() {
                    return None;
                }
                events.push(VisualEvent {
                    event_type: "hive_march",
                    squares: moved_squares,
                    kind: None,
                });
                for esq in evolved_squares {
                    events.push(VisualEvent {
                        event_type: "alien_evolve",
                        squares: vec![esq],
                        kind: Some(PieceKind::AlienBeast),
                    });
                }
            }
            ActionKind::FrostLock => {
                if side != Side::White
                    || self.stage != BossStage::ArcaneBoss
                    || self.arcane_energy < 5
                {
                    return None;
                }
                let target_sq = usize::try_from(action.to).ok()?;
                if target_sq >= 64 {
                    return None;
                }
                let mut slot = next.board[target_sq]?;
                if slot.side != Side::Black || slot.kind == PieceKind::King || slot.frozen_turns > 0 {
                    return None;
                }
                next.arcane_energy -= 5;
                slot.frozen_turns = 2;
                next.board[target_sq] = Some(slot);
                let mut frozen_squares = vec![target_sq];
                if next.white_kills >= 3 {
                    let tf = (target_sq % 8) as i32;
                    let tr = (target_sq / 8) as i32;
                    for (df, dr) in KING_DELTAS {
                        let nf = tf + df;
                        let nr = tr + dr;
                        if (0..8).contains(&nf) && (0..8).contains(&nr) {
                            let nsq = (nr as usize) * 8 + (nf as usize);
                            if let Some(mut adj) = next.board[nsq] {
                                if adj.side == Side::Black
                                    && adj.kind != PieceKind::King
                                    && adj.frozen_turns == 0
                                {
                                    adj.frozen_turns = 2;
                                    next.board[nsq] = Some(adj);
                                    frozen_squares.push(nsq);
                                    break;
                                }
                            }
                        }
                    }
                }
                events.push(VisualEvent {
                    event_type: "frost_lock",
                    squares: frozen_squares,
                    kind: Some(slot.kind),
                });
            }
            ActionKind::ArcaneBlast => {
                if side != Side::White
                    || self.stage != BossStage::ArcaneBoss
                    || self.arcane_energy < 10
                {
                    return None;
                }
                let center = usize::try_from(action.to).ok()?;
                if center >= 64 {
                    return None;
                }
                let ab_sq = self.find_kind(Side::White, PieceKind::ArcaneBoss)?;
                if !self.arcane_reach_squares(ab_sq).contains(&center) {
                    return None;
                }
                next.arcane_energy -= 10;
                let cf = (center % 8) as i32;
                let cr = (center / 8) as i32;
                let mut blasted = vec![center];
                let mut gained: u16 = 0;
                let mut destroyed = 0;
                for dr in -1..=1 {
                    for df in -1..=1 {
                        let nf = cf + df;
                        let nr = cr + dr;
                        if (0..8).contains(&nf) && (0..8).contains(&nr) {
                            let nsq = (nr as usize) * 8 + (nf as usize);
                            if let Some(t) = next.board[nsq] {
                                if t.side == Side::Black && t.kind != PieceKind::King {
                                    gained += t.kind.arcane_energy_value() as u16;
                                    next.board[nsq] = None;
                                    if nsq == 63 {
                                        next.black_castling &= !1;
                                    }
                                    if nsq == 56 {
                                        next.black_castling &= !2;
                                    }
                                    blasted.push(nsq);
                                    destroyed += 1;
                                }
                            }
                        }
                    }
                }
                if destroyed == 0 {
                    return None;
                }
                next.white_kills = next.white_kills.saturating_add(destroyed as u8);
                next.arcane_energy = (next.arcane_energy as u16 + gained).min(20) as u8;
                events.push(VisualEvent {
                    event_type: "arcane_blast",
                    squares: blasted,
                    kind: Some(PieceKind::ArcaneBoss),
                });
            }
            ActionKind::ArcaneShield => {
                if side != Side::White
                    || self.stage != BossStage::ArcaneBoss
                    || self.arcane_energy < 12
                    || self.arcane_shield_hp > 0
                {
                    return None;
                }
                let ab_sq = self.find_kind(Side::White, PieceKind::ArcaneBoss)?;
                next.arcane_energy -= 12;
                next.arcane_shield_hp = 1;
                events.push(VisualEvent {
                    event_type: "arcane_shield",
                    squares: vec![ab_sq],
                    kind: Some(PieceKind::ArcaneBoss),
                });
            }
            ActionKind::TractorBeam => {
                if side != Side::White || self.stage != BossStage::AlienUfo {
                    return None;
                }
                let from = usize::try_from(action.from).ok()?;
                let to = usize::try_from(action.to).ok()?;
                if from >= 64 || to >= 64 {
                    return None;
                }
                let ufo = self.board[from]?;
                if ufo.side != Side::White || ufo.kind != PieceKind::AlienUfo {
                    return None;
                }
                let target = self.board[to]?;
                if target.side != Side::Black || !target.kind.is_tractor_convertible() {
                    return None;
                }
                next.board[to] = Some(Slot {
                    side: Side::Black,
                    kind: PieceKind::Cow,
                    frozen_turns: target.frozen_turns,
                    cow_turns: 2,
                    shield_hp: 0,
                    diag_attack: false,
                });
                if to == 63 {
                    next.black_castling &= !1;
                }
                if to == 56 {
                    next.black_castling &= !2;
                }
                events.push(VisualEvent {
                    event_type: "tractor_beam",
                    squares: vec![from, to],
                    kind: Some(PieceKind::Cow),
                });
            }
            ActionKind::WallAdvance => {
                if side != Side::White
                    || self.stage != BossStage::TheWall
                    || next.wall_hp == 0
                    || next.wall_rank < 0
                    || next.wall_rank >= 6
                {
                    return None;
                }
                let next_rank = (next.wall_rank + 1) as usize;
                let mut crushed = Vec::new();
                let mut promoted = Vec::new();
                for f in 0..8 {
                    let start_sq = next_rank * 8 + f;
                    if next.board[start_sq].is_some() {
                        let mut top_r = next_rank;
                        while top_r + 1 <= 7 && next.board[(top_r + 1) * 8 + f].is_some() {
                            top_r += 1;
                        }
                        if top_r == 7 {
                            let edge_slot = next.board[7 * 8 + f]?;
                            if edge_slot.side == Side::White || edge_slot.kind == PieceKind::King {
                                return None;
                            }
                            crushed.push(7 * 8 + f);
                            next.board[7 * 8 + f] = None;
                            if f == 7 {
                                next.black_castling &= !1;
                            }
                            if f == 0 {
                                next.black_castling &= !2;
                            }
                            top_r = 6;
                        }
                        for r in (next_rank..=top_r).rev() {
                            let Some(mut moved) = next.board[r * 8 + f] else {
                                continue;
                            };
                            let dst_rank = r + 1;
                            if moved.side == Side::White
                                && moved.kind == PieceKind::SpearKnight
                                && dst_rank == 7
                            {
                                moved.kind = PieceKind::RoyalLancer;
                                promoted.push(dst_rank * 8 + f);
                            }
                            next.board[dst_rank * 8 + f] = Some(moved);
                            next.board[r * 8 + f] = None;
                        }
                    }
                    if !matches!(
                        next.board[63],
                        Some(Slot {
                            side: Side::Black,
                            kind: PieceKind::Rook,
                            ..
                        })
                    ) {
                        next.black_castling &= !1;
                    }
                    if !matches!(
                        next.board[56],
                        Some(Slot {
                            side: Side::Black,
                            kind: PieceKind::Rook,
                            ..
                        })
                    ) {
                        next.black_castling &= !2;
                    }
                }
                let cur_rank = next.wall_rank as usize;
                for f in 0..8 {
                    next.board[cur_rank * 8 + f] = None;
                    next.board[next_rank * 8 + f] = Some(Slot::new(Side::White, PieceKind::WallSegment));
                }
                next.wall_rank = next_rank as i32;
                events.push(VisualEvent {
                    event_type: "wall_push",
                    squares: (0..8).map(|f| next_rank * 8 + f).collect(),
                    kind: Some(PieceKind::WallSegment),
                });
                if !crushed.is_empty() {
                    events.push(VisualEvent {
                        event_type: "wall_crush",
                        squares: crushed,
                        kind: None,
                    });
                }
                if !promoted.is_empty() {
                    events.push(VisualEvent {
                        event_type: "lancer_promote",
                        squares: promoted,
                        kind: Some(PieceKind::RoyalLancer),
                    });
                }
            }
            ActionKind::WallRetreat => {
                if side != Side::White
                    || self.stage != BossStage::TheWall
                    || next.wall_hp == 0
                    || next.wall_rank <= 0
                {
                    return None;
                }
                let prev_rank = (next.wall_rank - 1) as usize;
                let mut crushed = Vec::new();
                for f in 0..8 {
                    let start_sq = prev_rank * 8 + f;
                    if next.board[start_sq].is_some() {
                        let mut bot_r = prev_rank;
                        while bot_r > 0 && next.board[(bot_r - 1) * 8 + f].is_some() {
                            bot_r -= 1;
                        }
                        if bot_r == 0 {
                            let edge_slot = next.board[f]?;
                            if edge_slot.side == Side::White || edge_slot.kind == PieceKind::King {
                                return None;
                            }
                            crushed.push(f);
                            next.board[f] = None;
                            bot_r = 1;
                        }
                        for r in bot_r..=prev_rank {
                            let Some(mut cur) = next.board[r * 8 + f] else {
                                continue;
                            };
                            if cur.kind.is_royal() {
                                return None;
                            }
                            if r == 1 && cur.side == Side::Black && cur.kind == PieceKind::Pawn {
                                cur.kind = PieceKind::Queen;
                            }
                            next.board[(r - 1) * 8 + f] = Some(cur);
                            next.board[r * 8 + f] = None;
                        }
                    }
                }
                let cur_rank = next.wall_rank as usize;
                for f in 0..8 {
                    next.board[cur_rank * 8 + f] = None;
                    next.board[prev_rank * 8 + f] = Some(Slot::new(Side::White, PieceKind::WallSegment));
                }
                next.wall_rank = prev_rank as i32;
                events.push(VisualEvent {
                    event_type: "wall_push",
                    squares: (0..8).map(|f| prev_rank * 8 + f).collect(),
                    kind: Some(PieceKind::WallSegment),
                });
                if !crushed.is_empty() {
                    events.push(VisualEvent {
                        event_type: "wall_crush",
                        squares: crushed,
                        kind: None,
                    });
                }
            }
            ActionKind::SummonSpear => {
                if side != Side::White
                    || self.stage != BossStage::TheWall
                    || next.wall_hp == 0
                    || next.wall_rank < 0
                    || next.wall_rank >= 6
                {
                    return None;
                }
                let target_sq = usize::try_from(action.to).ok()?;
                let front_rank = (next.wall_rank + 1) as usize;
                if target_sq >= 64 || (target_sq / 8) != front_rank || next.board[target_sq].is_some()
                {
                    return None;
                }
                let t15 = self.turn_number >= 12;
                let spear = Slot {
                    side: Side::White,
                    kind: PieceKind::SpearKnight,
                    frozen_turns: 0,
                    cow_turns: 0,
                    shield_hp: if t15 { 1 } else { 0 },
                    diag_attack: t15,
                };
                next.board[target_sq] = Some(spear);
                let mut spawned = vec![target_sq];
                if self.turn_number >= 8 {
                    let tf = (target_sq % 8) as i32;
                    for offset in 1..8 {
                        let right = tf + offset;
                        if right < 8 && next.board[front_rank * 8 + (right as usize)].is_none() {
                            let s2 = front_rank * 8 + (right as usize);
                            next.board[s2] = Some(spear);
                            spawned.push(s2);
                            break;
                        }
                        let left = tf - offset;
                        if left >= 0 && next.board[front_rank * 8 + (left as usize)].is_none() {
                            let s2 = front_rank * 8 + (left as usize);
                            next.board[s2] = Some(spear);
                            spawned.push(s2);
                            break;
                        }
                    }
                }
                events.push(VisualEvent {
                    event_type: "spear_summon",
                    squares: spawned,
                    kind: Some(PieceKind::SpearKnight),
                });
            }
            ActionKind::Move => {
                let from = usize::try_from(action.from).ok()?;
                let to = usize::try_from(action.to).ok()?;
                if from >= 64 || to >= 64 || from == to {
                    return None;
                }
                let moving = self.board[from]?;
                if moving.side != side
                    || moving.frozen_turns > 0
                    || moving.kind == PieceKind::WallSegment
                {
                    return None;
                }
                let target = self.board[to];
                if matches!(target, Some(t) if t.side == side || t.kind.is_royal()) {
                    return None;
                }

                // Stage 3/5: Wall & Shield bounce-back
                if side == Side::Black
                    && matches!(
                        target,
                        Some(Slot {
                            side: Side::White,
                            kind: PieceKind::WallSegment,
                            ..
                        })
                    )
                    && next.wall_hp > 0
                {
                    next.wall_hp -= 1;
                    if next.wall_hp > 0 {
                        events.push(VisualEvent {
                            event_type: "wall_hit",
                            squares: vec![to, from],
                            kind: Some(PieceKind::WallSegment),
                        });
                    } else {
                        let mut cleared = Vec::new();
                        let wr = next.wall_rank.max(0) as usize;
                        for f in 0..8 {
                            let wsq = wr * 8 + f;
                            if matches!(
                                next.board[wsq],
                                Some(Slot {
                                    kind: PieceKind::WallSegment,
                                    ..
                                })
                            ) {
                                next.board[wsq] = None;
                                cleared.push(wsq);
                            }
                        }
                        next.wall_rank = -1;
                        if moving.kind == PieceKind::King {
                            next.black_castling = 0;
                        }
                        if from == 63 {
                            next.black_castling &= !1;
                        }
                        if from == 56 {
                            next.black_castling &= !2;
                        }
                        next.board[from] = None;
                        let mut placed_kind = action.promotion.unwrap_or(moving.kind);
                        if moving.kind == PieceKind::Pawn && (to / 8) == 0 {
                            placed_kind = PieceKind::Queen;
                        }
                        next.board[to] = Some(Slot::new(side, placed_kind));
                        events.push(VisualEvent {
                            event_type: "wall_collapse",
                            squares: cleared,
                            kind: Some(PieceKind::WallSegment),
                        });
                    }
                } else if side == Side::Black
                    && matches!(
                        target,
                        Some(t)
                            if t.side == Side::White
                                && (t.shield_hp > 0
                                    || (t.kind == PieceKind::ArcaneBoss && next.arcane_shield_hp > 0))
                    )
                {
                    if moving.kind == PieceKind::King && self.is_square_attacked(to, Side::White) {
                        return None;
                    }
                    let mut t = target.unwrap();
                    if t.shield_hp > 0 {
                        t.shield_hp -= 1;
                        next.board[to] = Some(t);
                    } else {
                        next.arcane_shield_hp = 0;
                    }
                    events.push(VisualEvent {
                        event_type: "shield_break",
                        squares: vec![to, from],
                        kind: Some(t.kind),
                    });
                    if next.is_in_check(Side::Black) {
                        if let Some(recoil_sq) = find_shield_recoil_square(&next, to) {
                            next.board[recoil_sq] = next.board[to];
                            next.board[to] = None;
                        } else {
                            if moving.kind == PieceKind::King {
                                next.black_castling = 0;
                            }
                            if from == 63 || to == 63 {
                                next.black_castling &= !1;
                            }
                            if from == 56 || to == 56 {
                                next.black_castling &= !2;
                            }
                            next.board[from] = None;
                            let mut placed_kind = action.promotion.unwrap_or(moving.kind);
                            if moving.kind == PieceKind::Pawn && (to / 8) == 0 {
                                placed_kind = PieceKind::Queen;
                            }
                            let mut placed = Slot::new(side, placed_kind);
                            placed.cow_turns = if placed_kind == PieceKind::Cow {
                                moving.cow_turns
                            } else {
                                0
                            };
                            placed.shield_hp = moving.shield_hp;
                            placed.diag_attack = moving.diag_attack;
                            next.board[to] = Some(placed);
                        }
                    }
                } else {
                    was_capture = target.is_some();

                    if side == Side::Black && moving.kind == PieceKind::King {
                        next.black_castling = 0;
                        if from == 60 && to == 62 {
                            next.board[61] = next.board[63];
                            next.board[63] = None;
                        } else if from == 60 && to == 58 {
                            next.board[59] = next.board[56];
                            next.board[56] = None;
                        }
                    }
                    if from == 63 || to == 63 {
                        next.black_castling &= !1;
                    }
                    if from == 56 || to == 56 {
                        next.black_castling &= !2;
                    }

                    next.board[from] = None;
                    let mut placed_kind = moving.kind;
                    if let Some(promo) = action.promotion {
                        placed_kind = promo;
                    }
                    if side == Side::White && moving.kind == PieceKind::AlienPawn && (to / 8) == 7 {
                        placed_kind = PieceKind::AlienBeast;
                    } else if side == Side::White
                        && moving.kind == PieceKind::SpearKnight
                        && (to / 8) == 7
                    {
                        placed_kind = PieceKind::RoyalLancer;
                        events.push(VisualEvent {
                            event_type: "lancer_promote",
                            squares: vec![to],
                            kind: Some(PieceKind::RoyalLancer),
                        });
                    } else if side == Side::Black && moving.kind == PieceKind::Pawn && (to / 8) == 0 {
                        placed_kind = PieceKind::Queen;
                    }
                    next.board[to] = Some(Slot {
                        side,
                        kind: placed_kind,
                        frozen_turns: 0,
                        cow_turns: if placed_kind == PieceKind::Cow {
                            moving.cow_turns
                        } else {
                            0
                        },
                        shield_hp: moving.shield_hp,
                        diag_attack: moving.diag_attack,
                    });

                    if was_capture {
                        events.push(VisualEvent {
                            event_type: "capture",
                            squares: vec![to],
                            kind: Some(placed_kind),
                        });
                    }

                    if side == Side::White {
                        if action.is_queen_leap {
                            used_queen_leap = true;
                            events.push(VisualEvent {
                                event_type: "queen_leap",
                                squares: vec![from, to],
                                kind: Some(PieceKind::HexKing),
                            });
                        }

                        if self.stage == BossStage::ArcaneBoss && was_capture {
                            next.white_kills = next.white_kills.saturating_add(1);
                            if let Some(victim) = target {
                                let gain = victim.kind.arcane_energy_value();
                                next.arcane_energy = (next.arcane_energy + gain).min(20);
                            }
                        }

                        if self.stage == BossStage::HexKing && was_capture {
                            next.white_kills = next.white_kills.saturating_add(1);
                            if next.white_kills % 2 == 0 {
                                let cycle = ((next.white_kills / 2) - 1) % 4;
                                let ally_kind = match cycle {
                                    0 => PieceKind::HexKnight,
                                    1 => PieceKind::HexBishop,
                                    2 => PieceKind::HexRook,
                                    _ => PieceKind::HexQueen,
                                };
                                // Summons are guards: they appear next to the White
                                // king, not at the capture square in Black's camp
                                // (that fed a forced mate in 2-3 from the start).
                                let origin = next.find_king(Side::White);
                                if let Some(orig_sq) = origin {
                                    if let Some(spawn_sq) = find_nearest_empty(&next.board, orig_sq)
                                    {
                                        next.board[spawn_sq] =
                                            Some(Slot::new(Side::White, ally_kind));
                                        events.push(VisualEvent {
                                            event_type: "hex_summon",
                                            squares: vec![spawn_sq],
                                            kind: Some(ally_kind),
                                        });
                                    }
                                }
                            }
                        }

                        if self.stage == BossStage::HexKing
                            && moving.kind == PieceKind::HexKing
                            && next.white_kills >= 5
                        {
                            let mut nova_frozen = Vec::new();
                            let jf = (to % 8) as i32;
                            let jr = (to / 8) as i32;
                            for (df, dr) in KING_DELTAS {
                                let nf = jf + df;
                                let nr = jr + dr;
                                if (0..8).contains(&nf) && (0..8).contains(&nr) {
                                    let nsq = (nr as usize) * 8 + (nf as usize);
                                    if let Some(mut adj) = next.board[nsq] {
                                        if adj.side == Side::Black && adj.kind != PieceKind::King {
                                            adj.frozen_turns = adj.frozen_turns.max(1);
                                            next.board[nsq] = Some(adj);
                                            nova_frozen.push(nsq);
                                        }
                                    }
                                }
                            }
                            if !nova_frozen.is_empty() {
                                events.push(VisualEvent {
                                    event_type: "frost_lock",
                                    squares: nova_frozen,
                                    kind: Some(PieceKind::HexKing),
                                });
                            }
                        }

                        if self.stage == BossStage::AlienPawn {
                            if was_capture {
                                next.white_kills = next.white_kills.saturating_add(1);
                                if next.white_kills % 3 == 0 {
                                    next.mutate_charges = next.mutate_charges.saturating_add(1);
                                }
                            }
                            if moving.kind == PieceKind::AlienPawn {
                                if placed_kind == PieceKind::AlienBeast {
                                    events.push(VisualEvent {
                                        event_type: "alien_evolve",
                                        squares: vec![to],
                                        kind: Some(PieceKind::AlienBeast),
                                    });
                                }
                                if was_capture {
                                    let spawned = spawn_alien_capture_clones(&mut next.board, to);
                                    if !spawned.is_empty() {
                                        events.push(VisualEvent {
                                            event_type: "alien_double_spawn",
                                            squares: spawned,
                                            kind: Some(PieceKind::AlienPawn),
                                        });
                                    }
                                } else if let Some(csq) = spawn_alien_move_clone(&mut next.board, to)
                                {
                                    events.push(VisualEvent {
                                        event_type: "alien_clone",
                                        squares: vec![csq],
                                        kind: Some(PieceKind::AlienPawn),
                                    });
                                }
                            } else if moving.kind == PieceKind::AlienBeast
                                && next.alien_count() < 14
                                && next.board[from].is_none()
                            {
                                next.board[from] =
                                    Some(Slot::new(Side::White, PieceKind::AlienPawn));
                                events.push(VisualEvent {
                                    event_type: "alien_clone",
                                    squares: vec![from],
                                    kind: Some(PieceKind::AlienPawn),
                                });
                            }
                        }
                    }
                }
            }
        }

        if side == Side::White {
            if used_queen_leap {
                next.queen_leap_cd = if next.white_kills >= 4 { 1 } else { 2 };
            } else if next.queen_leap_cd > 0 {
                next.queen_leap_cd -= 1;
            }
            if !used_hive_march && next.hive_march_cd > 0 {
                next.hive_march_cd -= 1;
            }
            if !used_special && next.special_cd > 0 {
                next.special_cd -= 1;
            }
        }

        // Moving side must not leave its own King in check
        if next.is_in_check(side) {
            return None;
        }

        // End of Black turn status ticks: Frozen countdown & Cow abduction (if UFO alive)
        if side == Side::Black {
            let mut abducted = Vec::new();
            let ufo_alive = next.stage == BossStage::AlienUfo
                && next.find_kind(Side::White, PieceKind::AlienUfo).is_some();

            for sq in 0..64 {
                if let Some(mut slot) = next.board[sq] {
                    if slot.side == Side::Black {
                        if slot.frozen_turns > 0 {
                            slot.frozen_turns -= 1;
                        }
                        if ufo_alive && slot.kind == PieceKind::Cow && slot.cow_turns > 0 {
                            slot.cow_turns -= 1;
                            if slot.cow_turns == 0 {
                                next.board[sq] = None;
                                abducted.push(sq);
                                continue;
                            }
                        }
                        next.board[sq] = Some(slot);
                    }
                }
            }
            if !abducted.is_empty() {
                if next.is_in_check(side) {
                    return None;
                }
                events.push(VisualEvent {
                    event_type: "cow_abduct",
                    squares: abducted,
                    kind: Some(PieceKind::Cow),
                });
            }
        }

        next.turn = side.opp();
        if side == Side::Black {
            next.turn_number = next.turn_number.saturating_add(1);
            if next.stage == BossStage::TheWall
                && next.turn_number >= 4
                && !next.wall_t5_applied
                && next.wall_hp > 0
                && next.wall_rank >= 0
            {
                next.wall_t5_applied = true;
                next.wall_hp = next.wall_hp.saturating_add(2);
                let wr = next.wall_rank as usize;
                events.push(VisualEvent {
                    event_type: "wall_upgrade",
                    squares: (0..8).map(|f| wr * 8 + f).collect(),
                    kind: Some(PieceKind::WallSegment),
                });
            }
        }

        if next.is_in_check(next.turn) {
            if let Some(ksq) = next.find_king(next.turn) {
                events.push(VisualEvent {
                    event_type: "check",
                    squares: vec![ksq],
                    kind: None,
                });
            }
        }

        let h = next.zobrist_hash();
        next.history_hashes.push(h);

        Some((next, was_capture, events))
    }

    pub fn legal_actions_fast(&self) -> Vec<BossAction> {
        if self.outcome != Outcome::Ongoing {
            return Vec::new();
        }
        let pseudo = self.generate_pseudo_actions();
        let mut legal = Vec::with_capacity(pseudo.len());
        for act in pseudo {
            if let Some((next, _, _)) = self.apply_unchecked(act) {
                if self.turn == Side::White && self.turn_number == 1 && next.is_in_check(Side::Black)
                {
                    if !has_any_legal_reply(&next) {
                        continue;
                    }
                }
                legal.push(act);
            }
        }
        legal
    }

    pub fn legal_actions_detailed(&self) -> Vec<LegalActionInfo> {
        let actions = self.legal_actions_fast();
        let mut out = Vec::with_capacity(actions.len());
        for act in actions {
            let is_capture = matches!(act.kind, ActionKind::Move)
                && act.to >= 0
                && self.board[act.to as usize].is_some();
            let mut causes_stalemate = false;
            if self.turn == Side::White {
                if let Some((next, _, _)) = self.apply_unchecked(act) {
                    if !next.is_in_check(Side::Black) && !has_any_legal_reply(&next) {
                        causes_stalemate = true;
                    }
                }
            }
            out.push(LegalActionInfo {
                action: act,
                is_capture,
                causes_stalemate,
            });
        }
        out
    }

    pub fn apply_and_finalize(&self, action: BossAction) -> Option<(Self, Vec<VisualEvent>)> {
        let (mut next, _, mut events) = self.apply_unchecked(action)?;
        if self.turn == Side::White && self.turn_number == 1 && next.is_in_check(Side::Black) {
            if !has_any_legal_reply(&next) {
                return None;
            }
        }
        maybe_trigger_mothership_sacrifice(&mut next, &mut events);
        finalize_outcome(&mut next);
        Some((next, events))
    }
}

fn maybe_trigger_mothership_sacrifice(state: &mut BossState, events: &mut Vec<VisualEvent>) {
    if state.stage != BossStage::AlienUfo
        || state.mothership_used
        || state.turn != Side::White
        || !state.is_in_check(Side::White)
        || has_any_legal_reply(state)
    {
        return;
    }
    let Some(ufo_sq) = state.find_kind(Side::White, PieceKind::AlienUfo) else {
        return;
    };

    state.mothership_used = true;
    state.board[ufo_sq] = None;

    if let Some(old_wk) = state.find_king(Side::White) {
        state.board[old_wk] = None;
        let king_dst = if state.board[12].is_none() && !state.is_square_attacked(12, Side::Black) {
            12
        } else {
            find_nearest_safe_empty_for_king(state, 12).unwrap_or(old_wk)
        };
        state.board[king_dst] = Some(Slot::new(Side::White, PieceKind::King));

        let mut sac_squares = vec![king_dst];
        let mut spawned = 0;
        let candidates = empty_squares_sorted_by_distance(&state.board, king_dst);
        for rsq in candidates {
            if spawned >= 3 {
                break;
            }
            state.board[rsq] = Some(Slot::new(Side::White, PieceKind::Rook));
            // Guard against immediate stalemate or checking Black on White's turn
            let mut black_check_probe = state.clone();
            black_check_probe.turn = Side::Black;
            if !black_check_probe.is_in_check(Side::Black)
                && has_any_legal_reply(&black_check_probe)
            {
                sac_squares.push(rsq);
                spawned += 1;
            } else {
                state.board[rsq] = None;
            }
        }
        events.retain(|e| !(e.event_type == "check" && e.squares.contains(&old_wk)));
        let post_h = state.zobrist_hash();
        if let Some(last) = state.history_hashes.last_mut() {
            *last = post_h;
        } else {
            state.history_hashes.push(post_h);
        }
        events.push(VisualEvent {
            event_type: "mothership_sacrifice",
            squares: sac_squares,
            kind: Some(PieceKind::Rook),
        });
    }
}

fn find_nearest_safe_empty_for_king(state: &BossState, origin: usize) -> Option<usize> {
    for sq in empty_squares_sorted_by_distance(&state.board, origin) {
        if !state.is_square_attacked(sq, Side::Black) {
            return Some(sq);
        }
    }
    None
}

fn empty_squares_sorted_by_distance(board: &[Option<Slot>; 64], origin: usize) -> Vec<usize> {
    let of = (origin % 8) as i32;
    let or = (origin / 8) as i32;
    let mut list: Vec<(i32, i32, usize)> = Vec::new();
    for sq in 0..64 {
        if board[sq].is_some() {
            continue;
        }
        let f = (sq % 8) as i32;
        let r = (sq / 8) as i32;
        let df = (f - of).abs();
        let dr = (r - or).abs();
        list.push((df.max(dr), df * df + dr * dr, sq));
    }
    list.sort();
    list.into_iter().map(|(_, _, sq)| sq).collect()
}

fn has_any_legal_reply(state: &BossState) -> bool {
    let pseudo = state.generate_pseudo_actions();
    for act in pseudo {
        if state.apply_unchecked(act).is_some() {
            return true;
        }
    }
    false
}

fn finalize_outcome(state: &mut BossState) {
    if let Some(&last_h) = state.history_hashes.last() {
        let reps = state.history_hashes.iter().filter(|&&h| h == last_h).count();
        if reps >= 3 {
            state.outcome = Outcome::Draw;
            state.outcome_reason = "repetition".to_string();
            return;
        }
    }

    let has_non_royal = state
        .board
        .iter()
        .flatten()
        .any(|s| !s.kind.is_royal());
    if !has_non_royal {
        state.outcome = Outcome::Draw;
        state.outcome_reason = "insufficient_material".to_string();
        return;
    }

    if !has_any_legal_reply(state) {
        if state.is_in_check(state.turn) {
            state.outcome = if state.turn == Side::Black {
                Outcome::WhiteWin
            } else {
                Outcome::BlackWin
            };
            state.outcome_reason = "checkmate".to_string();
        } else {
            state.outcome = Outcome::Draw;
            state.outcome_reason = "stalemate".to_string();
        }
    }
}

fn find_nearest_empty(board: &[Option<Slot>; 64], origin: usize) -> Option<usize> {
    empty_squares_sorted_by_distance(board, origin).into_iter().next()
}

fn find_shield_recoil_square(base: &BossState, from_sq: usize) -> Option<usize> {
    let piece = base.board[from_sq]?;
    let of = (from_sq % 8) as i32;
    let or = (from_sq / 8) as i32;
    let mut candidates: Vec<(i32, usize, usize, usize)> = Vec::new();
    for sq in 0..64 {
        if base.board[sq].is_some() {
            continue;
        }
        let f = sq % 8;
        let r = sq / 8;
        let cheb = (f as i32 - of).abs().max((r as i32 - or).abs());
        candidates.push((cheb, r, f, sq));
    }
    candidates.sort();
    for (_, _, _, sq) in candidates {
        let mut probe = base.clone();
        probe.board[sq] = Some(piece);
        probe.board[from_sq] = None;
        if !probe.is_in_check(Side::Black) {
            return Some(sq);
        }
    }
    None
}

fn count_aliens(board: &[Option<Slot>; 64]) -> usize {
    board
        .iter()
        .filter(|c| matches!(c, Some(s) if s.side == Side::White && s.kind.is_alien()))
        .count()
}

fn spawn_alien_move_clone(board: &mut [Option<Slot>; 64], to: usize) -> Option<usize> {
    if count_aliens(board) >= 14 {
        return None;
    }
    let tf = (to % 8) as i32;
    let tr = (to / 8) as i32;
    let candidates: [(i32, i32); 3] = if tr >= 7 {
        [(tf + 1, 6), (tf - 1, 6), (tf, 6)]
    } else {
        [(tf + 1, tr), (tf - 1, tr), (-1, -1)]
    };
    for (nf, nr) in candidates {
        if (0..8).contains(&nf) && (0..8).contains(&nr) {
            let nsq = (nr as usize) * 8 + (nf as usize);
            if board[nsq].is_none() {
                board[nsq] = Some(Slot::new(Side::White, PieceKind::AlienPawn));
                return Some(nsq);
            }
        }
    }
    None
}

fn spawn_alien_capture_clones(board: &mut [Option<Slot>; 64], to: usize) -> Vec<usize> {
    let mut spawned = Vec::new();
    let tf = (to % 8) as i32;
    let tr = (to / 8) as i32;
    let candidates: Vec<(i32, i32)> = if tr >= 7 {
        vec![(tf, 6), (tf + 1, 6), (tf - 1, 6)]
    } else {
        vec![
            (tf + 1, tr),
            (tf - 1, tr),
            (tf, tr - 1),
            (tf + 1, tr - 1),
            (tf - 1, tr - 1),
        ]
    };
    for (nf, nr) in candidates {
        if spawned.len() >= 2 || count_aliens(board) >= 14 {
            break;
        }
        if (0..8).contains(&nf) && (0..8).contains(&nr) {
            let nsq = (nr as usize) * 8 + (nf as usize);
            if board[nsq].is_none() {
                board[nsq] = Some(Slot::new(Side::White, PieceKind::AlienPawn));
                spawned.push(nsq);
            }
        }
    }
    spawned
}

const KING_DELTAS: [(i32, i32); 8] = [
    (-1, -1),
    (0, -1),
    (1, -1),
    (-1, 0),
    (1, 0),
    (-1, 1),
    (0, 1),
    (1, 1),
];
const ROOK_DIRS: [(i32, i32); 4] = [(-1, 0), (1, 0), (0, -1), (0, 1)];
const BISHOP_DIRS: [(i32, i32); 4] = [(-1, -1), (1, -1), (-1, 1), (1, 1)];
const KNIGHT_DELTAS: [(i32, i32); 8] = [
    (-2, -1),
    (-2, 1),
    (-1, -2),
    (-1, 2),
    (1, -2),
    (1, 2),
    (2, -1),
    (2, 1),
];

fn splitmix64(mut x: u64) -> u64 {
    x = x.wrapping_add(0x9E37_79B9_7F4A_7C15);
    x = (x ^ (x >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    x = (x ^ (x >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    x ^ (x >> 31)
}

// ============================================================================
// Alpha-Beta + Quiescence + TT Search for 3 Difficulty Tiers
// ============================================================================

struct SearchCtx {
    difficulty: BossDifficulty,
    start: Instant,
    budget_ms: u64,
    nodes: u64,
    aborted: bool,
    tt: Vec<(u64, i32, u8, u8)>,
}

impl SearchCtx {
    fn new(difficulty: BossDifficulty, budget_ms: u64) -> Self {
        Self {
            difficulty,
            start: Instant::now(),
            budget_ms,
            nodes: 0,
            aborted: false,
            tt: vec![(0, 0, 0, 0); 16384],
        }
    }

    fn check_time(&mut self) {
        self.nodes += 1;
        if (self.nodes & 511) == 0 && self.start.elapsed().as_millis() as u64 >= self.budget_ms {
            self.aborted = true;
        }
    }
}

fn evaluate(state: &BossState, diff: BossDifficulty) -> i32 {
    let mut score: i32 = 0;
    let mut alien_pawns = 0;
    let mut white_king_sq: Option<usize> = None;
    let mut black_king_sq: Option<usize> = None;
    let mut black_positions = Vec::with_capacity(16);

    for (sq, cell) in state.board.iter().enumerate() {
        let Some(slot) = cell else { continue };
        let val = match diff {
            BossDifficulty::Easy => match slot.kind {
                PieceKind::AlienPawn => 100,
                PieceKind::HexKnight => 320,
                PieceKind::HexBishop => 330,
                PieceKind::HexRook => 500,
                PieceKind::HexQueen | PieceKind::AlienBeast | PieceKind::ArcaneBoss | PieceKind::AlienUfo => 900,
                PieceKind::WallSegment => 0,
                PieceKind::SpearKnight => 320,
                PieceKind::RoyalLancer => 600,
                _ => slot.kind.value_cp(),
            },
            BossDifficulty::Medium | BossDifficulty::Hard => slot.kind.value_cp(),
        };
        let shield_val = if diff == BossDifficulty::Easy {
            0
        } else {
            (slot.shield_hp as i32) * 180
        };

        let r = (sq / 8) as i32;
        let f = (sq % 8) as i32;
        let center_bonus = (3 - (f - 3).abs().min((f - 4).abs())) * 6
            + (3 - (r - 3).abs().min((r - 4).abs())) * 6;

        if slot.side == Side::Black {
            let frozen_penalty = if slot.frozen_turns > 0 { val / 3 } else { 0 };
            score += val + shield_val - frozen_penalty
                + if slot.kind != PieceKind::King { center_bonus } else { 0 };
            if slot.kind == PieceKind::King {
                black_king_sq = Some(sq);
            } else {
                black_positions.push((sq, slot));
            }
            if slot.kind == PieceKind::Cow && diff != BossDifficulty::Easy {
                score -= (4 - slot.cow_turns as i32) * 35;
            }
        } else {
            score -= val + shield_val;
            if slot.kind.is_royal() {
                white_king_sq = Some(sq);
            }
            if slot.kind == PieceKind::AlienPawn {
                alien_pawns += 1;
                if diff != BossDifficulty::Easy {
                    score -= r * r * 14;
                }
            }
        }
    }

    // Shared stage awareness scaled by tier so Easy/Medium don't ignore Wall/Shields/Abilities.
    let stage_scale = match diff {
        BossDifficulty::Easy => 35,
        BossDifficulty::Medium => 70,
        BossDifficulty::Hard => 100,
    };
    if state.stage == BossStage::AlienPawn && diff != BossDifficulty::Easy {
        if alien_pawns <= 2 {
            score += ((3 - alien_pawns) * 140 * stage_scale) / 100;
        }
        score -= ((state.alien_count() as i32) * 55 * stage_scale) / 100;
    }
    if state.stage == BossStage::HexKing && state.queen_leap_cd > 0 && diff != BossDifficulty::Easy {
        score += ((state.queen_leap_cd as i32) * 35 * stage_scale) / 100;
    }
    if state.stage == BossStage::ArcaneBoss && diff != BossDifficulty::Easy {
        score -= ((state.arcane_energy as i32) * 28 * stage_scale) / 100;
        if state.arcane_shield_hp > 0 {
            score -= (220 * stage_scale) / 100;
        }
        if state.arcane_energy >= 10 {
            for i in 0..black_positions.len() {
                let (sq1, _) = black_positions[i];
                for &(sq2, _) in black_positions.iter().skip(i + 1) {
                    let df = ((sq1 % 8) as i32 - (sq2 % 8) as i32).abs();
                    let dr = ((sq1 / 8) as i32 - (sq2 / 8) as i32).abs();
                    if df <= 2 && dr <= 2 {
                        score -= (35 * stage_scale) / 100;
                    }
                }
            }
        }
    }
    if state.stage == BossStage::AlienUfo && diff != BossDifficulty::Easy {
        if let Some(ufo_sq) = state.find_kind(Side::White, PieceKind::AlienUfo) {
            for &(bsq, bslot) in &black_positions {
                if bslot.kind.is_tractor_convertible() && state.ufo_reaches_square(ufo_sq, bsq) {
                    score -= (bslot.kind.value_cp() * stage_scale) / 300;
                }
            }
        } else {
            score += (400 * stage_scale) / 100;
        }
    }
    if state.stage == BossStage::TheWall {
        if state.wall_hp > 0 && state.wall_rank >= 0 {
            score -= ((state.wall_hp as i32) * 110 * stage_scale) / 100;
            score -= (state.wall_rank * 65 * stage_scale) / 100;
            if diff != BossDifficulty::Easy {
                for &(bsq, bslot) in &black_positions {
                    let br = (bsq / 8) as i32;
                    if bslot.kind == PieceKind::Knight && br < state.wall_rank {
                        score += (240 * stage_scale) / 100;
                    }
                    if br == 7 && bslot.kind != PieceKind::King {
                        score -= (35 * stage_scale) / 100;
                    }
                }
            }
        } else {
            score += (450 * stage_scale) / 100;
        }
    }

    if diff != BossDifficulty::Easy {
        if let Some(wksq) = white_king_sq {
            let wf = (wksq % 8) as i32;
            let wr = (wksq / 8) as i32;
            let edge_dist = wf.min(7 - wf).min(wr).min(7 - wr);
            score += ((3 - edge_dist) * 20 * stage_scale) / 100;
        }
        if let Some(bksq) = black_king_sq {
            let bf = (bksq % 8) as i32;
            let br = (bksq / 8) as i32;
            score += br * 10;
            if br < 6 {
                score -= (7 - br) * 22;
            }
            for df in -1..=1 {
                let nf = bf + df;
                if (0..8).contains(&nf) && br > 0 {
                    let front_sq = ((br - 1) as usize) * 8 + (nf as usize);
                    if matches!(
                        state.board[front_sq],
                        Some(Slot {
                            side: Side::Black,
                            kind: PieceKind::Pawn,
                            ..
                        })
                    ) {
                        score += 18;
                    }
                }
            }
            for (df, dr) in KING_DELTAS {
                let nf = bf + df;
                let nr = br + dr;
                if (0..8).contains(&nf) && (0..8).contains(&nr) {
                    let nsq = (nr as usize) * 8 + (nf as usize);
                    if state.is_square_attacked(nsq, Side::White) {
                        score -= 22;
                    }
                }
            }
        }
        // Check hanging / undefended Black pieces on BOTH Medium and Hard!
        let hang_div = if diff == BossDifficulty::Hard { 3 } else { 4 };
        for &(sq, slot) in &black_positions {
            if state.is_square_attacked(sq, Side::White) {
                let defended = state.is_square_attacked(sq, Side::Black);
                score -= if defended {
                    slot.kind.value_cp() / (hang_div * 2)
                } else {
                    slot.kind.value_cp() / hang_div
                };
            }
        }
    }

    if state.turn == Side::Black {
        score
    } else {
        -score
    }
}

fn score_action_for_order(state: &BossState, act: BossAction) -> i32 {
    match act.kind {
        ActionKind::HiveMarch => 600,
        ActionKind::ArcaneBlast => 9500,
        ActionKind::TractorBeam => 8500,
        ActionKind::FrostLock => 5200,
        ActionKind::ArcaneShield => 4200,
        ActionKind::WallAdvance => 5400,
        ActionKind::SummonSpear => 5000,
        ActionKind::WallRetreat => 800,
        ActionKind::GravityPull => 6200,
        ActionKind::InstantMutate => 7500,
        ActionKind::WarpSwap => 6000,
        ActionKind::Move => {
            let to = act.to as usize;
            let mut s = 0;
            if let Some(victim) = state.board[to] {
                let attacker_val = state.board[act.from as usize]
                    .map(|p| p.kind.value_cp())
                    .unwrap_or(100);
                s += 10000 + victim.kind.value_cp() * 10 - attacker_val;
            }
            if act.promotion.is_some() {
                s += 5000;
            }
            if act.is_queen_leap {
                s += 400;
            }
            s
        }
    }
}

fn quiescence(state: &BossState, mut alpha: i32, beta: i32, depth: i32, ply: i32, ctx: &mut SearchCtx) -> i32 {
    ctx.check_time();
    if ctx.aborted {
        return 0;
    }
    let legal = state.legal_actions_fast();
    if legal.is_empty() {
        if state.stage == BossStage::AlienUfo
            && !state.mothership_used
            && state.turn == Side::White
            && state.is_in_check(Side::White)
            && state.find_kind(Side::White, PieceKind::AlienUfo).is_some()
        {
            let mut rescued = state.clone();
            let mut dummy = Vec::new();
            maybe_trigger_mothership_sacrifice(&mut rescued, &mut dummy);
            if rescued.mothership_used {
                return evaluate(&rescued, ctx.difficulty);
            }
        }
        return if state.is_in_check(state.turn) {
            -90000 + ply
        } else {
            0
        };
    }
    let stand = evaluate(state, ctx.difficulty);
    if stand >= beta {
        return beta;
    }
    if alpha < stand {
        alpha = stand;
    }
    if depth <= 0 {
        return alpha;
    }

    let mut caps: Vec<BossAction> = legal
        .into_iter()
        .filter(|a| match a.kind {
            ActionKind::Move => a.to >= 0 && state.board[a.to as usize].is_some(),
            ActionKind::ArcaneBlast
            | ActionKind::TractorBeam
            | ActionKind::WallAdvance
            | ActionKind::GravityPull => true,
            _ => false,
        })
        .collect();
    caps.sort_by_key(|&a| -score_action_for_order(state, a));

    for act in caps {
        if let Some((next, _, _)) = state.apply_unchecked(act) {
            let score = -quiescence(&next, -beta, -alpha, depth - 1, ply + 1, ctx);
            if ctx.aborted {
                return 0;
            }
            if score >= beta {
                return beta;
            }
            if score > alpha {
                alpha = score;
            }
        }
    }
    alpha
}

fn tt_to_search(score: i32, ply: i32) -> i32 {
    if score > 80000 {
        score - ply
    } else if score < -80000 {
        score + ply
    } else {
        score
    }
}

fn search_to_tt(score: i32, ply: i32) -> i32 {
    if score > 80000 {
        score + ply
    } else if score < -80000 {
        score - ply
    } else {
        score
    }
}

fn negamax(
    state: &BossState,
    depth: u8,
    mut alpha: i32,
    beta: i32,
    ply: i32,
    ctx: &mut SearchCtx,
) -> i32 {
    ctx.check_time();
    if ctx.aborted {
        return 0;
    }

    let h = state.zobrist_hash();
    if let Some(&last_h) = state.history_hashes.last() {
        if ply > 0 && state.history_hashes.iter().filter(|&&x| x == last_h).count() >= 3 {
            return 0;
        }
    }

    let tt_idx = (h as usize) & (ctx.tt.len() - 1);
    let (th, raw_tscore, tdepth, tflag) = ctx.tt[tt_idx];
    if th == h && tdepth >= depth && ply > 0 {
        let tscore = tt_to_search(raw_tscore, ply);
        if tflag == 0 {
            return tscore;
        }
        if tflag == 1 && tscore >= beta {
            return tscore;
        }
        if tflag == 2 && tscore <= alpha {
            return tscore;
        }
    }

    if depth == 0 {
        return match ctx.difficulty {
            BossDifficulty::Hard => quiescence(state, alpha, beta, 3, ply, ctx),
            BossDifficulty::Medium => quiescence(state, alpha, beta, 2, ply, ctx),
            BossDifficulty::Easy => evaluate(state, ctx.difficulty),
        };
    }

    let mut actions = state.legal_actions_fast();
    if actions.is_empty() {
        if state.stage == BossStage::AlienUfo
            && !state.mothership_used
            && state.turn == Side::White
            && state.is_in_check(Side::White)
            && state.find_kind(Side::White, PieceKind::AlienUfo).is_some()
        {
            let mut rescued = state.clone();
            let mut dummy = Vec::new();
            maybe_trigger_mothership_sacrifice(&mut rescued, &mut dummy);
            if rescued.mothership_used {
                return negamax(&rescued, depth, alpha, beta, ply + 1, ctx);
            }
        }
        return if state.is_in_check(state.turn) {
            -90000 + ply
        } else {
            0
        };
    }

    actions.sort_by_key(|&a| -score_action_for_order(state, a));
    let orig_alpha = alpha;
    let mut best = -1_000_000;

    for act in actions {
        if let Some((next, _, _)) = state.apply_unchecked(act) {
            let score = -negamax(&next, depth - 1, -beta, -alpha, ply + 1, ctx);
            if ctx.aborted {
                return 0;
            }
            if score > best {
                best = score;
            }
            if score > alpha {
                alpha = score;
            }
            if alpha >= beta {
                break;
            }
        }
    }

    let flag = if best <= orig_alpha {
        2
    } else if best >= beta {
        1
    } else {
        0
    };
    ctx.tt[tt_idx] = (h, search_to_tt(best, ply), depth, flag);
    best
}

/// Deterministic per-match random word for the bot: a 32-bit shift-add
/// mixer that mirrors `BossEngineDart.botRng` bit for bit.
pub fn bot_rng(seed: u32, turn_number: u16) -> u32 {
    let mut x: u32 = seed ^ ((turn_number as u32) << 16) ^ 0x9E37_79B9;
    for _ in 0..2 {
        x = x.wrapping_add(x << 10);
        x ^= x >> 6;
        x = x.wrapping_add(x << 3);
        x ^= x >> 11;
        x = x.wrapping_add(x << 15);
    }
    x
}

/// Seeded root choice (mirrors `BossEngineDart.seededRootChoice`):
/// - Easy: when the best move is unique, not a mate, and the runner-up is
///   within 90 cp, a coin flip from `rng` plays the runner-up.
/// - Every tier: exact ties are broken by `rng` instead of move order.
fn seeded_root_choice(
    scored: &[(BossAction, i32)],
    difficulty: BossDifficulty,
    rng: u32,
) -> Option<(BossAction, i32)> {
    let best = scored.iter().map(|&(_, s)| s).max()?;
    let mut target = best;
    let tie_count = scored.iter().filter(|&&(_, s)| s == best).count();
    if difficulty == BossDifficulty::Easy && best < 50000 && tie_count == 1 && (rng & 1) == 0 {
        if let Some(second) = scored.iter().map(|&(_, s)| s).filter(|&s| s < best).max() {
            if best - second <= 90 {
                target = second;
            }
        }
    }
    let cands: Vec<(BossAction, i32)> = scored.iter().copied().filter(|&(_, s)| s == target).collect();
    if cands.is_empty() {
        return None;
    }
    Some(cands[((rng >> 1) as usize) % cands.len()])
}

pub fn pick_best_move(
    state: &BossState,
    difficulty: BossDifficulty,
    budget_ms: u64,
) -> Option<(BossAction, i32, u8, u64)> {
    let start = Instant::now();
    let max_depth: u8 = match difficulty {
        BossDifficulty::Easy => 2,
        BossDifficulty::Medium => 4,
        BossDifficulty::Hard => 6,
    };
    let cap_ms = budget_ms.clamp(25, 450);

    let mut legal = state.legal_actions_fast();
    if legal.is_empty() {
        return None;
    }
    legal.sort_by_key(|&a| -score_action_for_order(state, a));

    let mut best_action = legal[0];
    let mut best_eval = 0;
    let mut reached_depth = 1;
    let mut ctx = SearchCtx::new(difficulty, cap_ms);

    for d in 1..=max_depth {
        let mut iter_best_act = best_action;
        let mut iter_best_score = -1_000_000;
        let mut root_alpha = -1_000_000;
        let mut scored: Vec<(BossAction, i32)> = Vec::with_capacity(legal.len());

        for &act in &legal {
            if let Some((next, _, _)) = state.apply_unchecked(act) {
                let child_beta = if difficulty == BossDifficulty::Easy || root_alpha <= -999_000 {
                    1_000_000
                } else {
                    // Narrow by 1cp so exact ties still enter `scored` for deterministic tie-breaks.
                    (-root_alpha + 1).min(1_000_000)
                };
                let score = -negamax(&next, d - 1, -1_000_000, child_beta, 1, &mut ctx);
                if ctx.aborted {
                    break;
                }
                scored.push((act, score));
                if score > iter_best_score {
                    iter_best_score = score;
                    iter_best_act = act;
                    root_alpha = score;
                }
            }
        }
        if ctx.aborted {
            break;
        }
        if let Some((act, score)) =
            seeded_root_choice(&scored, difficulty, bot_rng(state.seed, state.turn_number))
        {
            iter_best_act = act;
            iter_best_score = score;
        }
        best_action = iter_best_act;
        best_eval = iter_best_score;
        reached_depth = d;
        if difficulty != BossDifficulty::Easy {
            if let Some(pos) = legal.iter().position(|&a| a == best_action) {
                legal.swap(0, pos);
            }
        }
        if start.elapsed().as_millis() as u64 >= (cap_ms * 7) / 10 {
            break;
        }
    }

    let elapsed = start.elapsed().as_millis() as u64;
    let white_cp = if state.turn == Side::White {
        best_eval
    } else {
        -best_eval
    };
    Some((best_action, white_cp, reached_depth, elapsed))
}

// ============================================================================
// Minimal Zero-Dependency JSON Serialization & Parsing
// ============================================================================

fn escape_str(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            _ => out.push(ch),
        }
    }
    out
}

pub fn state_to_json(state: &BossState) -> String {
    let mut out = String::with_capacity(1600);
    out.push('{');
    out.push_str(&format!("\"stage\":\"{}\",", state.stage.as_str()));
    out.push_str(&format!("\"difficulty\":\"{}\",", state.difficulty.as_str()));
    out.push_str(&format!("\"turn\":\"{}\",", state.turn.as_str()));
    out.push_str(&format!("\"turn_number\":{},", state.turn_number));
    out.push_str(&format!("\"white_kills\":{},", state.white_kills));
    out.push_str(&format!("\"queen_leap_cd\":{},", state.queen_leap_cd));
    out.push_str(&format!("\"hive_march_cd\":{},", state.hive_march_cd));
    out.push_str(&format!("\"arcane_energy\":{},", state.arcane_energy));
    out.push_str(&format!("\"arcane_shield_hp\":{},", state.arcane_shield_hp));
    out.push_str(&format!("\"mothership_used\":{},", state.mothership_used));
    out.push_str(&format!("\"wall_rank\":{},", state.wall_rank));
    out.push_str(&format!("\"wall_hp\":{},", state.wall_hp));
    out.push_str(&format!("\"wall_t5_applied\":{},", state.wall_t5_applied));
    out.push_str(&format!("\"special_cd\":{},", state.special_cd));
    out.push_str(&format!("\"mutate_charges\":{},", state.mutate_charges));
    out.push_str(&format!("\"seed\":{},", state.seed));
    out.push_str(&format!("\"black_castling\":{},", state.black_castling));
    out.push_str(&format!("\"outcome\":\"{}\",", state.outcome.as_str()));
    out.push_str(&format!(
        "\"outcome_reason\":\"{}\",",
        escape_str(&state.outcome_reason)
    ));
    out.push_str("\"board\":[");
    let mut first = true;
    for (sq, cell) in state.board.iter().enumerate() {
        if let Some(slot) = cell {
            if !first {
                out.push(',');
            }
            first = false;
            out.push_str(&format!(
                "{{\"sq\":{},\"side\":\"{}\",\"kind\":\"{}\",\"frozen_turns\":{},\"cow_turns\":{},\"shield_hp\":{},\"diag_attack\":{}}}",
                sq,
                slot.side.as_str(),
                slot.kind.as_str(),
                slot.frozen_turns,
                slot.cow_turns,
                slot.shield_hp,
                slot.diag_attack
            ));
        }
    }
    out.push_str("],\"history_hashes\":[");
    for (i, h) in state.history_hashes.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        out.push_str(&format!("\"{:016x}\"", h));
    }
    out.push_str("]}");
    out
}

pub fn legal_actions_to_json(actions: &[LegalActionInfo]) -> String {
    let mut out = String::with_capacity(actions.len() * 88 + 4);
    out.push('[');
    for (i, info) in actions.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        out.push_str(&action_to_json(
            info.action,
            info.is_capture,
            info.causes_stalemate,
        ));
    }
    out.push(']');
    out
}

pub fn action_to_json(act: BossAction, is_capture: bool, causes_stalemate: bool) -> String {
    let promo = act.promotion.map(|p| p.as_str()).unwrap_or("");
    format!(
        "{{\"kind\":\"{}\",\"from\":{},\"to\":{},\"is_queen_leap\":{},\"promotion\":\"{}\",\"is_capture\":{},\"causes_stalemate\":{}}}",
        act.kind.as_str(),
        act.from,
        act.to,
        act.is_queen_leap,
        promo,
        is_capture,
        causes_stalemate
    )
}

pub fn events_to_json(events: &[VisualEvent]) -> String {
    let mut out = String::with_capacity(events.len() * 64 + 4);
    out.push('[');
    for (i, ev) in events.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        out.push_str(&format!("{{\"type\":\"{}\",\"squares\":[", ev.event_type));
        for (j, &sq) in ev.squares.iter().enumerate() {
            if j > 0 {
                out.push(',');
            }
            out.push_str(&sq.to_string());
        }
        let k = ev.kind.map(|p| p.as_str()).unwrap_or("");
        out.push_str(&format!("],\"kind\":\"{}\"}}", k));
    }
    out.push(']');
    out
}

#[derive(Debug, Clone)]
enum JVal {
    Null,
    Bool(bool),
    Num(i64),
    Str(String),
    Arr(Vec<JVal>),
    Obj(Vec<(String, JVal)>),
}

impl JVal {
    fn get(&self, key: &str) -> Option<&JVal> {
        if let JVal::Obj(entries) = self {
            for (k, v) in entries {
                if k == key {
                    return Some(v);
                }
            }
        }
        None
    }
    fn as_str(&self) -> Option<&str> {
        if let JVal::Str(s) = self {
            Some(s.as_str())
        } else {
            None
        }
    }
    fn as_i64(&self) -> Option<i64> {
        if let JVal::Num(n) = self {
            Some(*n)
        } else {
            None
        }
    }
    fn as_bool(&self) -> Option<bool> {
        if let JVal::Bool(b) = self {
            Some(*b)
        } else {
            None
        }
    }
    fn as_arr(&self) -> Option<&[JVal]> {
        if let JVal::Arr(a) = self {
            Some(a.as_slice())
        } else {
            None
        }
    }
}

struct JsonParser<'a> {
    b: &'a [u8],
    i: usize,
}

impl<'a> JsonParser<'a> {
    fn new(s: &'a str) -> Self {
        Self {
            b: s.as_bytes(),
            i: 0,
        }
    }
    fn skip_ws(&mut self) {
        while self.i < self.b.len() && self.b[self.i].is_ascii_whitespace() {
            self.i += 1;
        }
    }
    fn parse(&mut self) -> Option<JVal> {
        self.skip_ws();
        let ch = *self.b.get(self.i)?;
        match ch {
            b'{' => self.parse_obj(),
            b'[' => self.parse_arr(),
            b'"' => Some(JVal::Str(self.parse_str()?)),
            b't' => {
                if self.b[self.i..].starts_with(b"true") {
                    self.i += 4;
                    Some(JVal::Bool(true))
                } else {
                    None
                }
            }
            b'f' => {
                if self.b[self.i..].starts_with(b"false") {
                    self.i += 5;
                    Some(JVal::Bool(false))
                } else {
                    None
                }
            }
            b'n' => {
                if self.b[self.i..].starts_with(b"null") {
                    self.i += 4;
                    Some(JVal::Null)
                } else {
                    None
                }
            }
            b'-' | b'0'..=b'9' => self.parse_num(),
            _ => None,
        }
    }
    fn parse_str(&mut self) -> Option<String> {
        if *self.b.get(self.i)? != b'"' {
            return None;
        }
        self.i += 1;
        let mut out = String::new();
        while self.i < self.b.len() {
            let c = self.b[self.i];
            if c == b'"' {
                self.i += 1;
                return Some(out);
            }
            if c == b'\\' {
                self.i += 1;
                let esc = *self.b.get(self.i)?;
                match esc {
                    b'"' => out.push('"'),
                    b'\\' => out.push('\\'),
                    b'/' => out.push('/'),
                    b'n' => out.push('\n'),
                    b'r' => out.push('\r'),
                    b't' => out.push('\t'),
                    _ => out.push(esc as char),
                }
                self.i += 1;
            } else {
                let start = self.i;
                while self.i < self.b.len() && self.b[self.i] != b'"' && self.b[self.i] != b'\\' {
                    self.i += 1;
                }
                out.push_str(std::str::from_utf8(&self.b[start..self.i]).ok()?);
            }
        }
        None
    }
    fn parse_num(&mut self) -> Option<JVal> {
        let start = self.i;
        if self.b[self.i] == b'-' {
            self.i += 1;
        }
        while self.i < self.b.len() && (self.b[self.i].is_ascii_digit() || self.b[self.i] == b'.') {
            self.i += 1;
        }
        let s = std::str::from_utf8(&self.b[start..self.i]).ok()?;
        let n = s.split('.').next()?.parse::<i64>().ok()?;
        Some(JVal::Num(n))
    }
    fn parse_arr(&mut self) -> Option<JVal> {
        self.i += 1;
        let mut arr = Vec::new();
        loop {
            self.skip_ws();
            if *self.b.get(self.i)? == b']' {
                self.i += 1;
                return Some(JVal::Arr(arr));
            }
            arr.push(self.parse()?);
            self.skip_ws();
            match *self.b.get(self.i)? {
                b',' => self.i += 1,
                b']' => {
                    self.i += 1;
                    return Some(JVal::Arr(arr));
                }
                _ => return None,
            }
        }
    }
    fn parse_obj(&mut self) -> Option<JVal> {
        self.i += 1;
        let mut entries = Vec::new();
        loop {
            self.skip_ws();
            if *self.b.get(self.i)? == b'}' {
                self.i += 1;
                return Some(JVal::Obj(entries));
            }
            let key = self.parse_str()?;
            self.skip_ws();
            if *self.b.get(self.i)? != b':' {
                return None;
            }
            self.i += 1;
            let val = self.parse()?;
            entries.push((key, val));
            self.skip_ws();
            match *self.b.get(self.i)? {
                b',' => self.i += 1,
                b'}' => {
                    self.i += 1;
                    return Some(JVal::Obj(entries));
                }
                _ => return None,
            }
        }
    }
}

fn state_from_val(val: &JVal) -> Option<BossState> {
    let stage = BossStage::from_str(val.get("stage")?.as_str()?)?;
    let difficulty = BossDifficulty::from_str(
        val.get("difficulty")
            .and_then(|v| v.as_str())
            .unwrap_or("easy"),
    );
    let turn = Side::from_str(val.get("turn")?.as_str()?)?;
    let turn_number = val
        .get("turn_number")
        .and_then(|v| v.as_i64())
        .unwrap_or(1)
        .clamp(1, 65000) as u16;
    let white_kills = val
        .get("white_kills")
        .and_then(|v| v.as_i64())
        .unwrap_or(0)
        .clamp(0, 255) as u8;
    let queen_leap_cd = val
        .get("queen_leap_cd")
        .and_then(|v| v.as_i64())
        .unwrap_or(0)
        .clamp(0, 20) as u8;
    let hive_march_cd = val
        .get("hive_march_cd")
        .and_then(|v| v.as_i64())
        .unwrap_or(0)
        .clamp(0, 20) as u8;
    let arcane_energy = val
        .get("arcane_energy")
        .and_then(|v| v.as_i64())
        .unwrap_or(0)
        .clamp(0, 20) as u8;
    let arcane_shield_hp = val
        .get("arcane_shield_hp")
        .and_then(|v| v.as_i64())
        .unwrap_or(0)
        .clamp(0, 1) as u8;
    let mothership_used = val
        .get("mothership_used")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    let wall_rank = val
        .get("wall_rank")
        .and_then(|v| v.as_i64())
        .unwrap_or(-1)
        .clamp(-1, 7) as i32;
    let wall_hp = val
        .get("wall_hp")
        .and_then(|v| v.as_i64())
        .unwrap_or(0)
        .clamp(0, 20) as u8;
    let wall_t5_applied = val
        .get("wall_t5_applied")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    let special_cd = val
        .get("special_cd")
        .and_then(|v| v.as_i64())
        .unwrap_or(0)
        .clamp(0, 20) as u8;
    let mutate_charges = val
        .get("mutate_charges")
        .and_then(|v| v.as_i64())
        .unwrap_or(0)
        .clamp(0, 20) as u8;
    let seed = val
        .get("seed")
        .and_then(|v| v.as_i64())
        .unwrap_or(0)
        .clamp(0, u32::MAX as i64) as u32;
    let black_castling = val
        .get("black_castling")
        .and_then(|v| v.as_i64())
        .unwrap_or(3)
        .clamp(0, 3) as u8;
    let outcome = Outcome::from_str(
        val.get("outcome")
            .and_then(|v| v.as_str())
            .unwrap_or("ongoing"),
    );
    let outcome_reason = val
        .get("outcome_reason")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();

    let mut board = [None; 64];
    for item in val.get("board")?.as_arr()? {
        let sq = item.get("sq")?.as_i64()? as usize;
        if sq >= 64 {
            return None;
        }
        let side = Side::from_str(item.get("side")?.as_str()?)?;
        let kind = PieceKind::from_str(item.get("kind")?.as_str()?)?;
        let frozen_turns = item
            .get("frozen_turns")
            .and_then(|v| v.as_i64())
            .unwrap_or(0)
            .clamp(0, 20) as u8;
        let cow_turns = item
            .get("cow_turns")
            .and_then(|v| v.as_i64())
            .unwrap_or(0)
            .clamp(0, 10) as u8;
        let shield_hp = item
            .get("shield_hp")
            .and_then(|v| v.as_i64())
            .unwrap_or(0)
            .clamp(0, 5) as u8;
        let diag_attack = item
            .get("diag_attack")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        board[sq] = Some(Slot {
            side,
            kind,
            frozen_turns,
            cow_turns,
            shield_hp,
            diag_attack,
        });
    }

    let mut history_hashes = Vec::new();
    if let Some(arr) = val.get("history_hashes").and_then(|v| v.as_arr()) {
        for hval in arr {
            if let Some(hs) = hval.as_str() {
                if let Ok(parsed) = u64::from_str_radix(hs, 16) {
                    history_hashes.push(parsed);
                }
            }
        }
    }

    Some(BossState {
        stage,
        difficulty,
        turn,
        turn_number,
        white_kills,
        queen_leap_cd,
        hive_march_cd,
        arcane_energy,
        arcane_shield_hp,
        mothership_used,
        wall_rank,
        wall_hp,
        wall_t5_applied,
        special_cd,
        mutate_charges,
        seed,
        black_castling,
        outcome,
        outcome_reason,
        board,
        history_hashes,
    })
}

pub fn state_from_json(json: &str) -> Option<BossState> {
    let val = JsonParser::new(json).parse()?;
    state_from_val(&val)
}

fn action_from_val(val: &JVal) -> Option<BossAction> {
    let kind = ActionKind::from_str(val.get("kind").and_then(|v| v.as_str()).unwrap_or("move"));
    let from = val.get("from").and_then(|v| v.as_i64()).unwrap_or(-1) as i32;
    let to = val.get("to").and_then(|v| v.as_i64()).unwrap_or(-1) as i32;
    let is_queen_leap = val
        .get("is_queen_leap")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    let promotion = val
        .get("promotion")
        .and_then(|v| v.as_str())
        .and_then(PieceKind::from_str);
    Some(BossAction {
        kind,
        from,
        to,
        is_queen_leap,
        promotion,
    })
}

pub fn action_from_json(json: &str) -> Option<BossAction> {
    let val = JsonParser::new(json).parse()?;
    action_from_val(&val)
}

pub fn init_stage_json(stage_str: &str, diff_str: &str) -> String {
    let Some(stage) = BossStage::from_str(stage_str) else {
        return "{\"error\":\"unknown_stage\"}".to_string();
    };
    let diff = BossDifficulty::from_str(diff_str);
    let state = BossState::new(stage, diff);
    let legal = state.legal_actions_detailed();
    format!(
        "{{\"state\":{},\"legal_actions\":{}}}",
        state_to_json(&state),
        legal_actions_to_json(&legal)
    )
}

pub fn legal_actions_json(state_json: &str) -> String {
    let Some(state) = state_from_json(state_json) else {
        return "{\"error\":\"invalid_state\"}".to_string();
    };
    let legal = state.legal_actions_detailed();
    format!("{{\"legal_actions\":{}}}", legal_actions_to_json(&legal))
}

pub fn apply_action_json(state_json: &str, action_json: &str) -> String {
    let Some(state) = state_from_json(state_json) else {
        return "{\"error\":\"invalid_state\"}".to_string();
    };
    let Some(action) = action_from_json(action_json) else {
        return "{\"error\":\"invalid_action\"}".to_string();
    };
    let legal = state.legal_actions_fast();
    if !legal.contains(&action) {
        return "{\"error\":\"illegal_action\"}".to_string();
    }
    let Some((next, events)) = state.apply_and_finalize(action) else {
        return "{\"error\":\"apply_failed\"}".to_string();
    };
    let next_legal = next.legal_actions_detailed();
    format!(
        "{{\"state\":{},\"legal_actions\":{},\"events\":{}}}",
        state_to_json(&next),
        legal_actions_to_json(&next_legal),
        events_to_json(&events)
    )
}

pub fn best_move_json(state_json: &str, diff_str: &str, budget_ms: i32) -> String {
    let Some(state) = state_from_json(state_json) else {
        return "{\"error\":\"invalid_state\"}".to_string();
    };
    let diff = BossDifficulty::from_str(diff_str);
    let Some((action, eval_cp, depth, elapsed_ms)) =
        pick_best_move(&state, diff, budget_ms.max(25) as u64)
    else {
        return "{\"error\":\"no_legal_moves\"}".to_string();
    };
    let is_capture = matches!(action.kind, ActionKind::Move) && state.board[action.to as usize].is_some();
    let Some((next, events)) = state.apply_and_finalize(action) else {
        return "{\"error\":\"apply_failed\"}".to_string();
    };
    let next_legal = next.legal_actions_detailed();
    format!(
        "{{\"action\":{},\"state\":{},\"legal_actions\":{},\"events\":{},\"eval_cp\":{},\"depth\":{},\"elapsed_ms\":{}}}",
        action_to_json(action, is_capture, false),
        state_to_json(&next),
        legal_actions_to_json(&next_legal),
        events_to_json(&events),
        eval_cp,
        depth,
        elapsed_ms
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::Path;

    #[test]
    fn test_shared_golden_parity_vectors() {
        let parity_path = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../../shared/boss_battles/parity_vectors.json");
        let raw = std::fs::read_to_string(&parity_path)
            .expect("shared/boss_battles/parity_vectors.json must exist");
        let root = JsonParser::new(&raw)
            .parse()
            .expect("parity_vectors.json must be valid JSON");
        let vectors = root
            .get("vectors")
            .and_then(|v| v.as_arr())
            .expect("vectors array must exist");
        assert!(vectors.len() >= 33, "expected >= 33 parity vectors");

        for vec_val in vectors {
            let id = vec_val
                .get("id")
                .and_then(|v| v.as_str())
                .unwrap_or("<unnamed>");
            let state = state_from_val(vec_val.get("state").expect("state object"))
                .unwrap_or_else(|| panic!("invalid state in vector {id}"));
            let action = action_from_val(vec_val.get("action").expect("action object"))
                .unwrap_or_else(|| panic!("invalid action in vector {id}"));
            let expect_val = vec_val.get("expect").expect("expect object");

            let expected_legal = expect_val
                .get("legal")
                .and_then(|v| v.as_bool())
                .expect("legal bool in expect");
            let is_legal = state.legal_actions_fast().contains(&action);
            assert_eq!(is_legal, expected_legal, "legality mismatch for {id}");
            if !is_legal {
                continue;
            }

            let (next, events) = state
                .apply_and_finalize(action)
                .unwrap_or_else(|| panic!("apply_and_finalize failed for {id}"));

            if let Some(exp_out) = expect_val.get("outcome").and_then(|v| v.as_str()) {
                assert_eq!(next.outcome.as_str(), exp_out, "outcome mismatch for {id}");
            }
            if let Some(v) = expect_val.get("queen_leap_cd").and_then(|v| v.as_i64()) {
                assert_eq!(next.queen_leap_cd as i64, v, "queen_leap_cd for {id}");
            }
            if let Some(v) = expect_val.get("hive_march_cd").and_then(|v| v.as_i64()) {
                assert_eq!(next.hive_march_cd as i64, v, "hive_march_cd for {id}");
            }
            if let Some(v) = expect_val.get("white_kills").and_then(|v| v.as_i64()) {
                assert_eq!(next.white_kills as i64, v, "white_kills for {id}");
            }
            if let Some(v) = expect_val.get("alien_count").and_then(|v| v.as_i64()) {
                assert_eq!(next.alien_count() as i64, v, "alien_count for {id}");
            }
            if let Some(v) = expect_val.get("arcane_energy").and_then(|v| v.as_i64()) {
                assert_eq!(next.arcane_energy as i64, v, "arcane_energy for {id}");
            }
            if let Some(v) = expect_val.get("arcane_shield_hp").and_then(|v| v.as_i64()) {
                assert_eq!(next.arcane_shield_hp as i64, v, "arcane_shield_hp for {id}");
            }
            if let Some(v) = expect_val.get("mothership_used").and_then(|v| v.as_bool()) {
                assert_eq!(next.mothership_used, v, "mothership_used for {id}");
            }
            if let Some(v) = expect_val.get("wall_rank").and_then(|v| v.as_i64()) {
                assert_eq!(next.wall_rank as i64, v, "wall_rank for {id}");
            }
            if let Some(v) = expect_val.get("wall_hp").and_then(|v| v.as_i64()) {
                assert_eq!(next.wall_hp as i64, v, "wall_hp for {id}");
            }
            if let Some(v) = expect_val.get("wall_t5_applied").and_then(|v| v.as_bool()) {
                assert_eq!(next.wall_t5_applied, v, "wall_t5_applied for {id}");
            }
            if let Some(v) = expect_val.get("special_cd").and_then(|v| v.as_i64()) {
                assert_eq!(next.special_cd as i64, v, "special_cd for {id}");
            }
            if let Some(v) = expect_val.get("mutate_charges").and_then(|v| v.as_i64()) {
                assert_eq!(next.mutate_charges as i64, v, "mutate_charges for {id}");
            }
            if let Some(v) = expect_val.get("piece_at_to").and_then(|v| v.as_str()) {
                let actual = next.board[action.to as usize].map(|s| s.kind.as_str());
                assert_eq!(actual, Some(v), "piece_at_to for {id}");
            }
            if let Some(v) = expect_val.get("frozen_at_36").and_then(|v| v.as_i64()) {
                assert_eq!(
                    next.board[36].map(|s| s.frozen_turns as i64),
                    Some(v),
                    "frozen_at_36 for {id}"
                );
            }
            if let Some(v) = expect_val.get("cow_turns_at_59").and_then(|v| v.as_i64()) {
                assert_eq!(
                    next.board[59].map(|s| s.cow_turns as i64),
                    Some(v),
                    "cow_turns_at_59 for {id}"
                );
            }
            if let JVal::Obj(entries) = expect_val {
                for (k, val) in entries {
                    if let Some(sq_str) = k.strip_prefix("piece_at_") {
                        if sq_str != "to" {
                            let sq: usize = sq_str.parse().expect("valid square index");
                            let exp_kind = val.as_str().expect("piece string");
                            let actual = next.board[sq].map(|s| s.kind.as_str());
                            assert_eq!(actual, Some(exp_kind), "{id} {k}");
                        }
                    } else if let Some(sq_str) = k.strip_prefix("empty_at_") {
                        if val.as_bool() == Some(true) {
                            let sq: usize = sq_str.parse().expect("valid square index");
                            assert!(next.board[sq].is_none(), "{id} {k} expected empty");
                        }
                    } else if let Some(sq_str) = k.strip_prefix("shield_at_") {
                        let sq: usize = sq_str.parse().expect("valid square index");
                        let exp_sh = val.as_i64().expect("shield int");
                        assert_eq!(
                            next.board[sq].map(|s| s.shield_hp as i64),
                            Some(exp_sh),
                            "{id} {k}"
                        );
                    } else if let Some(sq_str) = k.strip_prefix("diag_at_") {
                        let sq: usize = sq_str.parse().expect("valid square index");
                        let exp_diag = val.as_bool().expect("diag bool");
                        assert_eq!(
                            next.board[sq].map(|s| s.diag_attack),
                            Some(exp_diag),
                            "{id} {k}"
                        );
                    }
                }
            }
            if let Some(exp_events) = expect_val.get("event_types").and_then(|v| v.as_arr()) {
                for ev in exp_events {
                    let ev_name = ev.as_str().expect("event type string");
                    assert!(
                        events.iter().any(|e| e.event_type == ev_name),
                        "{id} missing event {ev_name}"
                    );
                }
            }
            if let Some(exp_summon) = expect_val.get("summoned_kind").and_then(|v| v.as_str()) {
                let summon = events
                    .iter()
                    .find(|e| e.event_type == "hex_summon")
                    .unwrap_or_else(|| panic!("{id} missing hex_summon event"));
                assert_eq!(
                    summon.kind.map(|k| k.as_str()),
                    Some(exp_summon),
                    "summoned_kind for {id}"
                );
            }
        }
    }

    #[test]
    fn test_bot_rng_and_seeded_root_choice_shared_vectors() {
        let parity_path = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../../shared/boss_battles/parity_vectors.json");
        let raw = std::fs::read_to_string(&parity_path)
            .expect("shared/boss_battles/parity_vectors.json must exist");
        let root = JsonParser::new(&raw)
            .parse()
            .expect("parity_vectors.json must be valid JSON");

        let rng_vectors = root
            .get("bot_rng_vectors")
            .and_then(|v| v.as_arr())
            .expect("bot_rng_vectors array must exist");
        assert!(!rng_vectors.is_empty(), "expected bot_rng_vectors");
        for v in rng_vectors {
            let seed = v.get("seed").and_then(|x| x.as_i64()).expect("seed") as u32;
            let turn = v
                .get("turn_number")
                .and_then(|x| x.as_i64())
                .expect("turn_number") as u16;
            let expected = v.get("value").and_then(|x| x.as_i64()).expect("value") as u32;
            assert_eq!(bot_rng(seed, turn), expected, "bot_rng({seed}, {turn})");
        }

        let choice_vectors = root
            .get("root_choice_vectors")
            .and_then(|v| v.as_arr())
            .expect("root_choice_vectors array must exist");
        assert!(!choice_vectors.is_empty(), "expected root_choice_vectors");
        for v in choice_vectors {
            let diff = BossDifficulty::from_str(
                v.get("difficulty")
                    .and_then(|x| x.as_str())
                    .expect("difficulty"),
            );
            let rng = v.get("rng").and_then(|x| x.as_i64()).expect("rng") as u32;
            let scored: Vec<(BossAction, i32)> = v
                .get("scores")
                .and_then(|x| x.as_arr())
                .expect("scores")
                .iter()
                .enumerate()
                .map(|(i, sc)| {
                    (
                        BossAction::move_sq(i, i + 8),
                        sc.as_i64().expect("score") as i32,
                    )
                })
                .collect();
            let expected = v
                .get("expect_index")
                .and_then(|x| x.as_i64())
                .expect("expect_index");
            let (act, _) =
                seeded_root_choice(&scored, diff, rng).expect("non-empty scored list");
            assert_eq!(act.from as i64, expected, "root choice {diff:?} rng={rng}");
        }

        // The per-match seed survives the JSON round trip used by the FFI.
        let mut seeded = BossState::new(BossStage::HexKing, BossDifficulty::Easy);
        seeded.seed = 2_147_483_647;
        let back = state_from_json(&state_to_json(&seeded)).expect("state round trip");
        assert_eq!(back.seed, 2_147_483_647);
        assert!(seeded_root_choice(&[], BossDifficulty::Hard, 7).is_none());
    }

    #[test]
    fn test_all_stages_ffi_json_and_ai_autoplay_budget() {
        let stages = [
            BossStage::HexKing,
            BossStage::AlienPawn,
            BossStage::ArcaneBoss,
            BossStage::AlienUfo,
            BossStage::TheWall,
        ];
        let diffs = [
            BossDifficulty::Easy,
            BossDifficulty::Medium,
            BossDifficulty::Hard,
        ];

        for stage in stages {
            for diff in diffs {
                let init_raw = init_stage_json(stage.as_str(), diff.as_str());
                assert!(!init_raw.contains("\"error\""), "init_stage error: {init_raw}");

                let mut st = BossState::new(stage, diff);
                for _round in 0..2 {
                    if st.outcome != Outcome::Ongoing {
                        break;
                    }
                    let white_moves = st.legal_actions_fast();
                    assert!(!white_moves.is_empty(), "no white moves for {stage:?}/{diff:?}");
                    let (after_white, _) = st
                        .apply_and_finalize(white_moves[0])
                        .expect("apply white move");
                    st = after_white;
                    if st.outcome != Outcome::Ongoing {
                        break;
                    }
                    let (bot_act, _eval, _depth, elapsed_ms) =
                        pick_best_move(&st, diff, 160)
                            .expect("bot must find legal reply");
                    assert!(
                        elapsed_ms <= 250,
                        "{stage:?}/{diff:?} exceeded 250ms budget ({elapsed_ms}ms)"
                    );
                    assert!(
                        st.legal_actions_fast().contains(&bot_act),
                        "bot picked illegal action"
                    );
                    let (after_black, _) = st
                        .apply_and_finalize(bot_act)
                        .expect("apply black move");
                    st = after_black;
                }
            }
        }

        // JSON FFI round-trip check on Stage 5 (The Wall)
        let wall_init = BossState::new(BossStage::TheWall, BossDifficulty::Hard);
        let wall_act = wall_init.legal_actions_fast()[0];
        let applied = apply_action_json(
            &state_to_json(&wall_init),
            &action_to_json(wall_act, false, false),
        );
        assert!(!applied.contains("\"error\""), "apply_action_json failed: {applied}");
        let (after_white, _) = wall_init.apply_and_finalize(wall_act).unwrap();
        let best = best_move_json(&state_to_json(&after_white), "hard", 160);
        assert!(!best.contains("\"error\""), "best_move_json failed: {best}");
    }
}
