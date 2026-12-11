enum BossStageId {
  hexKing('hex_king'),
  alienPawn('alien_pawn'),
  arcaneBoss('arcane_boss'),
  alienUfo('alien_ufo'),
  theWall('the_wall');

  const BossStageId(this.wire);
  final String wire;

  static BossStageId fromWire(String raw) => BossStageId.values.firstWhere(
        (e) => e.wire == raw.trim(),
        orElse: () => BossStageId.hexKing,
      );
}

enum BossDifficulty {
  easy('easy'),
  medium('medium'),
  hard('hard');

  const BossDifficulty(this.wire);
  final String wire;

  static BossDifficulty fromWire(String raw) => BossDifficulty.values.firstWhere(
        (e) => e.wire == raw.trim(),
        orElse: () => BossDifficulty.easy,
      );
}

enum BossSide {
  white('w'),
  black('b');

  const BossSide(this.wire);
  final String wire;

  BossSide get opp => this == BossSide.white ? BossSide.black : BossSide.white;

  static BossSide fromWire(String raw) =>
      (raw == 'b' || raw == 'black') ? BossSide.black : BossSide.white;
}

enum BossPieceKind {
  pawn('pawn'),
  knight('knight'),
  bishop('bishop'),
  rook('rook'),
  queen('queen'),
  king('king'),
  hexKing('hex_king'),
  hexKnight('hex_knight'),
  hexBishop('hex_bishop'),
  hexRook('hex_rook'),
  hexQueen('hex_queen'),
  alienPawn('alien_pawn'),
  alienBeast('alien_beast'),
  arcaneBoss('arcane_boss'),
  alienUfo('alien_ufo'),
  cow('cow'),
  wallSegment('wall_segment'),
  spearKnight('spear_knight'),
  royalLancer('royal_lancer');

  const BossPieceKind(this.wire);
  final String wire;

  bool get isRoyal => this == BossPieceKind.king;
  bool get isAlien =>
      this == BossPieceKind.alienPawn || this == BossPieceKind.alienBeast;
  bool get isTractorConvertible =>
      this == BossPieceKind.knight ||
      this == BossPieceKind.bishop ||
      this == BossPieceKind.rook ||
      this == BossPieceKind.queen;
  bool get isCustomBossArt =>
      this == BossPieceKind.hexKing ||
      this == BossPieceKind.hexKnight ||
      this == BossPieceKind.hexBishop ||
      this == BossPieceKind.hexRook ||
      this == BossPieceKind.hexQueen ||
      this == BossPieceKind.alienPawn ||
      this == BossPieceKind.alienBeast ||
      this == BossPieceKind.arcaneBoss ||
      this == BossPieceKind.alienUfo ||
      this == BossPieceKind.cow ||
      this == BossPieceKind.wallSegment ||
      this == BossPieceKind.spearKnight ||
      this == BossPieceKind.royalLancer;

  int get arcaneEnergyValue => switch (this) {
        BossPieceKind.pawn || BossPieceKind.cow => 1,
        BossPieceKind.knight || BossPieceKind.bishop => 3,
        BossPieceKind.rook => 5,
        BossPieceKind.queen => 9,
        _ => 0,
      };

  int get valueCp => switch (this) {
        BossPieceKind.pawn => 100,
        BossPieceKind.cow => 160,
        BossPieceKind.knight => 320,
        BossPieceKind.bishop => 335,
        BossPieceKind.rook => 500,
        BossPieceKind.queen => 900,
        BossPieceKind.king => 20000,
        BossPieceKind.hexKing => 1350,
        BossPieceKind.hexKnight => 460,
        BossPieceKind.hexBishop => 550,
        BossPieceKind.hexRook => 720,
        BossPieceKind.hexQueen => 1250,
        BossPieceKind.alienPawn => 260,
        BossPieceKind.alienBeast => 1150,
        BossPieceKind.arcaneBoss => 1350,
        BossPieceKind.alienUfo => 1500,
        BossPieceKind.wallSegment => 0,
        BossPieceKind.spearKnight => 420,
        BossPieceKind.royalLancer => 760,
      };

  static BossPieceKind? fromWire(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final v in BossPieceKind.values) {
      if (v.wire == raw.trim()) return v;
    }
    return null;
  }
}

class BossSlot {
  const BossSlot({
    required this.side,
    required this.kind,
    this.frozenTurns = 0,
    this.cowTurns = 0,
    this.shieldHp = 0,
    this.diagAttack = false,
  });

  final BossSide side;
  final BossPieceKind kind;
  final int frozenTurns;
  final int cowTurns;
  final int shieldHp;
  final bool diagAttack;

  bool get isFrozen => frozenTurns > 0;

  BossSlot copyWith({
    BossSide? side,
    BossPieceKind? kind,
    int? frozenTurns,
    int? cowTurns,
    int? shieldHp,
    bool? diagAttack,
  }) =>
      BossSlot(
        side: side ?? this.side,
        kind: kind ?? this.kind,
        frozenTurns: frozenTurns ?? this.frozenTurns,
        cowTurns: cowTurns ?? this.cowTurns,
        shieldHp: shieldHp ?? this.shieldHp,
        diagAttack: diagAttack ?? this.diagAttack,
      );

  factory BossSlot.fromJson(Map<String, dynamic> json) => BossSlot(
        side: BossSide.fromWire(json['side'] as String? ?? 'w'),
        kind: BossPieceKind.fromWire(json['kind'] as String?) ??
            BossPieceKind.pawn,
        frozenTurns: (json['frozen_turns'] as num?)?.toInt() ?? 0,
        cowTurns: (json['cow_turns'] as num?)?.toInt() ?? 0,
        shieldHp: (json['shield_hp'] as num?)?.toInt() ?? 0,
        diagAttack: json['diag_attack'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'side': side.wire,
        'kind': kind.wire,
        'frozen_turns': frozenTurns,
        'cow_turns': cowTurns,
        'shield_hp': shieldHp,
        'diag_attack': diagAttack,
      };
}

enum BossOutcome {
  ongoing('ongoing'),
  whiteWin('white_win'),
  blackWin('black_win'),
  draw('draw');

  const BossOutcome(this.wire);
  final String wire;

  static BossOutcome fromWire(String raw) => BossOutcome.values.firstWhere(
        (e) => e.wire == raw.trim(),
        orElse: () => BossOutcome.ongoing,
      );
}

enum BossActionKind {
  move('move'),
  hiveMarch('hive_march'),
  frostLock('frost_lock'),
  arcaneBlast('arcane_blast'),
  arcaneShield('arcane_shield'),
  tractorBeam('tractor_beam'),
  wallAdvance('wall_advance'),
  wallRetreat('wall_retreat'),
  summonSpear('summon_spear'),
  gravityPull('gravity_pull'),
  instantMutate('instant_mutate'),
  warpSwap('warp_swap');

  const BossActionKind(this.wire);
  final String wire;

  static BossActionKind fromWire(String raw) =>
      BossActionKind.values.firstWhere(
        (e) => e.wire == raw.trim(),
        orElse: () => BossActionKind.move,
      );
}

class BossAction {
  const BossAction({
    this.kind = BossActionKind.move,
    this.from = -1,
    this.to = -1,
    this.isQueenLeap = false,
    this.promotion,
  });

  const BossAction.hiveMarch()
      : kind = BossActionKind.hiveMarch,
        from = -1,
        to = -1,
        isQueenLeap = false,
        promotion = null;

  const BossAction.frostLock(int targetSq)
      : kind = BossActionKind.frostLock,
        from = -1,
        to = targetSq,
        isQueenLeap = false,
        promotion = null;

  const BossAction.arcaneBlast(int fromSq, int centerSq)
      : kind = BossActionKind.arcaneBlast,
        from = fromSq,
        to = centerSq,
        isQueenLeap = false,
        promotion = null;

  const BossAction.arcaneShield()
      : kind = BossActionKind.arcaneShield,
        from = -1,
        to = -1,
        isQueenLeap = false,
        promotion = null;

  const BossAction.tractorBeam(int fromSq, int targetSq)
      : kind = BossActionKind.tractorBeam,
        from = fromSq,
        to = targetSq,
        isQueenLeap = false,
        promotion = null;

  const BossAction.wallAdvance()
      : kind = BossActionKind.wallAdvance,
        from = -1,
        to = -1,
        isQueenLeap = false,
        promotion = null;

  const BossAction.wallRetreat()
      : kind = BossActionKind.wallRetreat,
        from = -1,
        to = -1,
        isQueenLeap = false,
        promotion = null;

  const BossAction.summonSpear(int targetSq)
      : kind = BossActionKind.summonSpear,
        from = -1,
        to = targetSq,
        isQueenLeap = false,
        promotion = null;

  const BossAction.gravityPull(int fromSq, int targetSq)
      : kind = BossActionKind.gravityPull,
        from = fromSq,
        to = targetSq,
        isQueenLeap = false,
        promotion = null;

  const BossAction.instantMutate(int targetSq)
      : kind = BossActionKind.instantMutate,
        from = -1,
        to = targetSq,
        isQueenLeap = false,
        promotion = null;

  const BossAction.warpSwap(int fromSq, int targetSq)
      : kind = BossActionKind.warpSwap,
        from = fromSq,
        to = targetSq,
        isQueenLeap = false,
        promotion = null;

  final BossActionKind kind;
  final int from;
  final int to;
  final bool isQueenLeap;
  final BossPieceKind? promotion;

  bool get isHiveMarch => kind == BossActionKind.hiveMarch;

  factory BossAction.fromJson(Map<String, dynamic> json) {
    final kind = BossActionKind.fromWire(json['kind'] as String? ?? 'move');
    return BossAction(
      kind: kind,
      from: (json['from'] as num?)?.toInt() ?? -1,
      to: (json['to'] as num?)?.toInt() ?? -1,
      isQueenLeap: json['is_queen_leap'] as bool? ?? false,
      promotion: BossPieceKind.fromWire(json['promotion'] as String?),
    );
  }

  Map<String, dynamic> toJson() => {
        'kind': kind.wire,
        'from': from,
        'to': to,
        'is_queen_leap': isQueenLeap,
        'promotion': promotion?.wire ?? '',
      };

  @override
  bool operator ==(Object other) =>
      other is BossAction &&
      other.kind == kind &&
      other.from == from &&
      other.to == to &&
      other.isQueenLeap == isQueenLeap &&
      other.promotion == promotion;

  @override
  int get hashCode =>
      Object.hash(kind, from, to, isQueenLeap, promotion);
}

class BossLegalAction {
  const BossLegalAction({
    required this.action,
    this.isCapture = false,
    this.causesStalemate = false,
  });

  final BossAction action;
  final bool isCapture;
  final bool causesStalemate;

  factory BossLegalAction.fromJson(Map<String, dynamic> json) => BossLegalAction(
        action: BossAction.fromJson(json),
        isCapture: json['is_capture'] as bool? ?? false,
        causesStalemate: json['causes_stalemate'] as bool? ?? false,
      );
}

class BossVisualEvent {
  const BossVisualEvent({
    required this.type,
    this.squares = const [],
    this.kind,
  });

  final String type;
  final List<int> squares;
  final BossPieceKind? kind;

  factory BossVisualEvent.fromJson(Map<String, dynamic> json) => BossVisualEvent(
        type: json['type'] as String? ?? '',
        squares: (json['squares'] as List<dynamic>? ?? const [])
            .map((e) => (e as num).toInt())
            .toList(growable: false),
        kind: BossPieceKind.fromWire(json['kind'] as String?),
      );
}

class BossState {
  const BossState({
    required this.stage,
    required this.difficulty,
    required this.turn,
    required this.turnNumber,
    required this.whiteKills,
    required this.queenLeapCd,
    required this.hiveMarchCd,
    this.arcaneEnergy = 0,
    this.arcaneShieldHp = 0,
    this.mothershipUsed = false,
    this.wallRank = -1,
    this.wallHp = 0,
    this.wallT5Applied = false,
    this.specialCd = 0,
    this.mutateCharges = 0,
    this.seed = 0,
    required this.blackCastling,
    required this.outcome,
    required this.outcomeReason,
    required this.board,
    required this.historyHashes,
  });

  final BossStageId stage;
  final BossDifficulty difficulty;
  final BossSide turn;
  final int turnNumber;
  final int whiteKills;
  final int queenLeapCd;
  final int hiveMarchCd;
  final int arcaneEnergy;
  final int arcaneShieldHp;
  final bool mothershipUsed;
  final int wallRank;
  final int wallHp;
  final bool wallT5Applied;
  final int specialCd;
  final int mutateCharges;

  /// Per-match random seed for the bot's tie-breaking and Easy noise.
  /// Not part of the rules or the repetition hash; 0 = fixed (tests).
  final int seed;
  final int blackCastling;
  final BossOutcome outcome;
  final String outcomeReason;
  final List<BossSlot?> board; // fixed length 64
  final List<String> historyHashes;

  int get alienCount => board
      .where((s) => s != null && s.side == BossSide.white && s.kind.isAlien)
      .length;

  int get cowCount => board
      .where((s) =>
          s != null && s.side == BossSide.black && s.kind == BossPieceKind.cow)
      .length;

  bool get isUfoAlive => findKind(BossSide.white, BossPieceKind.alienUfo) != null;

  int? findKind(BossSide side, BossPieceKind kind) {
    for (var i = 0; i < 64; i++) {
      final s = board[i];
      if (s != null && s.side == side && s.kind == kind) return i;
    }
    return null;
  }

  int? findKing(BossSide side) {
    for (var i = 0; i < 64; i++) {
      final s = board[i];
      if (s != null && s.side == side && s.kind.isRoyal) return i;
    }
    return null;
  }

  BossPieceKind get nextHexSummonKind {
    final cycle = (whiteKills ~/ 2) % 4;
    return switch (cycle) {
      0 => BossPieceKind.hexKnight,
      1 => BossPieceKind.hexBishop,
      2 => BossPieceKind.hexRook,
      _ => BossPieceKind.hexQueen,
    };
  }

  int get killsUntilNextSummon => 2 - (whiteKills % 2);

  BossState copyWith({
    BossStageId? stage,
    BossDifficulty? difficulty,
    BossSide? turn,
    int? turnNumber,
    int? whiteKills,
    int? queenLeapCd,
    int? hiveMarchCd,
    int? arcaneEnergy,
    int? arcaneShieldHp,
    bool? mothershipUsed,
    int? wallRank,
    int? wallHp,
    bool? wallT5Applied,
    int? specialCd,
    int? mutateCharges,
    int? seed,
    int? blackCastling,
    BossOutcome? outcome,
    String? outcomeReason,
    List<BossSlot?>? board,
    List<String>? historyHashes,
  }) =>
      BossState(
        stage: stage ?? this.stage,
        difficulty: difficulty ?? this.difficulty,
        turn: turn ?? this.turn,
        turnNumber: turnNumber ?? this.turnNumber,
        whiteKills: whiteKills ?? this.whiteKills,
        queenLeapCd: queenLeapCd ?? this.queenLeapCd,
        hiveMarchCd: hiveMarchCd ?? this.hiveMarchCd,
        arcaneEnergy: arcaneEnergy ?? this.arcaneEnergy,
        arcaneShieldHp: arcaneShieldHp ?? this.arcaneShieldHp,
        mothershipUsed: mothershipUsed ?? this.mothershipUsed,
        wallRank: wallRank ?? this.wallRank,
        wallHp: wallHp ?? this.wallHp,
        wallT5Applied: wallT5Applied ?? this.wallT5Applied,
        specialCd: specialCd ?? this.specialCd,
        mutateCharges: mutateCharges ?? this.mutateCharges,
        seed: seed ?? this.seed,
        blackCastling: blackCastling ?? this.blackCastling,
        outcome: outcome ?? this.outcome,
        outcomeReason: outcomeReason ?? this.outcomeReason,
        board: board ?? List<BossSlot?>.from(this.board),
        historyHashes:
            historyHashes ?? List<String>.from(this.historyHashes),
      );

  factory BossState.fromJson(Map<String, dynamic> json) {
    final board = List<BossSlot?>.filled(64, null);
    final rawBoard = json['board'] as List<dynamic>? ?? const [];
    for (final item in rawBoard) {
      if (item is Map<String, dynamic>) {
        final sq = (item['sq'] as num?)?.toInt() ?? -1;
        if (sq >= 0 && sq < 64) {
          board[sq] = BossSlot.fromJson(item);
        }
      }
    }
    return BossState(
      stage: BossStageId.fromWire(json['stage'] as String? ?? 'hex_king'),
      difficulty:
          BossDifficulty.fromWire(json['difficulty'] as String? ?? 'easy'),
      turn: BossSide.fromWire(json['turn'] as String? ?? 'w'),
      turnNumber: (json['turn_number'] as num?)?.toInt() ?? 1,
      whiteKills: (json['white_kills'] as num?)?.toInt() ?? 0,
      queenLeapCd: (json['queen_leap_cd'] as num?)?.toInt() ?? 0,
      hiveMarchCd: (json['hive_march_cd'] as num?)?.toInt() ?? 0,
      arcaneEnergy: (json['arcane_energy'] as num?)?.toInt() ?? 0,
      arcaneShieldHp: (json['arcane_shield_hp'] as num?)?.toInt() ?? 0,
      mothershipUsed: json['mothership_used'] as bool? ?? false,
      wallRank: (json['wall_rank'] as num?)?.toInt() ?? -1,
      wallHp: (json['wall_hp'] as num?)?.toInt() ?? 0,
      wallT5Applied: json['wall_t5_applied'] as bool? ?? false,
      specialCd: (json['special_cd'] as num?)?.toInt() ?? 0,
      mutateCharges: (json['mutate_charges'] as num?)?.toInt() ?? 0,
      seed: (json['seed'] as num?)?.toInt() ?? 0,
      blackCastling: (json['black_castling'] as num?)?.toInt() ?? 3,
      outcome: BossOutcome.fromWire(json['outcome'] as String? ?? 'ongoing'),
      outcomeReason: json['outcome_reason'] as String? ?? '',
      board: board,
      historyHashes: (json['history_hashes'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
    );
  }

  Map<String, dynamic> toJson() {
    final pieces = <Map<String, dynamic>>[];
    for (var i = 0; i < 64; i++) {
      final s = board[i];
      if (s != null) {
        pieces.add({
          'sq': i,
          'side': s.side.wire,
          'kind': s.kind.wire,
          'frozen_turns': s.frozenTurns,
          'cow_turns': s.cowTurns,
          'shield_hp': s.shieldHp,
          'diag_attack': s.diagAttack,
        });
      }
    }
    return {
      'stage': stage.wire,
      'difficulty': difficulty.wire,
      'turn': turn.wire,
      'turn_number': turnNumber,
      'white_kills': whiteKills,
      'queen_leap_cd': queenLeapCd,
      'hive_march_cd': hiveMarchCd,
      'arcane_energy': arcaneEnergy,
      'arcane_shield_hp': arcaneShieldHp,
      'mothership_used': mothershipUsed,
      'wall_rank': wallRank,
      'wall_hp': wallHp,
      'wall_t5_applied': wallT5Applied,
      'special_cd': specialCd,
      'mutate_charges': mutateCharges,
      'seed': seed,
      'black_castling': blackCastling,
      'outcome': outcome.wire,
      'outcome_reason': outcomeReason,
      'board': pieces,
      'history_hashes': historyHashes,
    };
  }
}

class BossStepResult {
  const BossStepResult({
    required this.state,
    required this.legalActions,
    this.events = const [],
    this.chosenAction,
    this.evalCp = 0,
    this.depth = 0,
    this.elapsedMs = 0,
  });

  final BossState state;
  final List<BossLegalAction> legalActions;
  final List<BossVisualEvent> events;
  final BossAction? chosenAction;
  final int evalCp;
  final int depth;
  final int elapsedMs;
}
