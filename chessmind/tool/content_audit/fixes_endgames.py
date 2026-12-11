"""Engine-backed goal fixes (round 2, owner decision: "the app never says
anything it isn't sure of").

* ENDGAME_REWRITES: our own endgames_60 drills whose goal contradicted
  Stockfish 19 (20 s, depth 40-85; evidence in docs/CONTENT_AUDIT.md).
  The goal now follows the engine and the texts say only what the engine
  confirms. The two Vancura drills had illegal-to-hold positions (lost for
  the defender); they get a textbook Vancura position the engine verifies as
  a draw where the hinted move is the one that holds.
* PROMOTE_KEYS / HOLD_KEYS: Lotus playouts (course playable exercises and
  their endgames_lotus copies) whose material-based goal was wrong. They are
  written to lib/features/courses/lesson_playout_goals.dart
  (kVerifiedPlayoutGoals) by apply_fixes.py.
"""

HOLD_EN = "Hold the position for 20 moves without losing material; any draw counts."
HOLD_AR = "اصمد 20 نقلة دون خسارة مادة؛ وأي تعادل يُحتسب نجاحًا."
PROMOTE_EN = "Promote a pawn (within 40 moves) without losing your pawns."
PROMOTE_AR = "رقِّ أحد بيادقك (خلال 40 نقلة) دون أن تخسر بيادقك."

ENDGAME_REWRITES: dict[str, dict] = {
    # ---- "win" drills that are draws with best play -> draw goal --------
    "pawn_breakthrough": dict(
        target_outcome="draw",
        title_en="Pawn Breakthrough? (3 vs 3)", title_ar="اختراق البيادق؟ (3 ضد 3)",
        description_en="Black's king is close enough to stop the breakthrough, so Stockfish rates this a draw. Hold it without losing your pawns.",
        description_ar="ملك الأسود قريب بما يكفي لإيقاف الاختراق، لذلك يقيّم المحرك الوضعية تعادلًا. حافظ على التعادل دون أن تخسر بيادقك.",
        hint_en="The g6 breakthrough only wins when Black's king is far away. Here bring your king up (Kd4 or Ke4).",
        hint_ar="اختراق g6 لا يفوز إلا إذا كان ملك الأسود بعيدًا. هنا قرّب ملكك (Kd4 أو Ke4).",
        why="0.00 at depth 73; g6 also only draws."),
    "pawn_outside_passer": dict(
        target_outcome="draw",
        description_en="Black's king defends in time, so Stockfish rates this a draw. Keep your king active and do not lose a pawn.",
        description_ar="ملك الأسود يدافع في الوقت المناسب، لذلك يقيّم المحرك الوضعية تعادلًا. أبقِ ملكك نشطًا ولا تخسر أي بيدق.",
        hint_en="Kc4 and Kb5 keep the pressure, but Black's king holds the queenside.",
        hint_ar="Kc4 ثم Kb5 يحافظان على الضغط، لكن ملك الأسود يصمد على جناح الوزير.",
        why="0.00 at depth 79."),
    "pawn_distant_opposition": dict(
        target_outcome="draw",
        description_en="Black's king is in front of your pawn, so king and pawn against king is a draw here. Keep your pawn and do not lose it.",
        description_ar="ملك الأسود أمام بيدقك، لذلك فإن الملك والبيدق ضد الملك تعادل هنا. احتفظ ببيدقك ولا تخسره.",
        hint_en="Ke2 or Kf2 bring your king up; Black keeps the opposition in front of the pawn.",
        hint_ar="Ke2 أو Kf2 يقرّبان ملكك؛ ويحافظ الأسود على التقابل أمام البيدق.",
        why="0.00 at depth 85 (defending king in front of the pawn)."),
    "rook_back_rank_cutoff": dict(
        target_outcome="draw",
        description_en="Black's rook and king defend well enough, so Stockfish rates this a draw. Hold it without losing your e-pawn.",
        description_ar="رخ الأسود وملكه يدافعان جيدًا، لذلك يقيّم المحرك الوضعية تعادلًا. حافظ على التعادل دون أن تخسر بيدق e.",
        hint_en="Rd7 keeps Black's king on the back rank; keep your king close to the pawn.",
        hint_ar="Rd7 يُبقي ملك الأسود على الصف الأخير؛ أبقِ ملكك قريبًا من البيدق.",
        why="0.00 at depth 80."),
    "queen_vs_bishop_pawn": dict(
        target_outcome="draw",
        description_en="Your king is too far away: the c-pawn on the 7th holds a draw with stalemate tricks. Do not lose: keep checking and never let Black promote.",
        description_ar="ملكك بعيد جدًا: بيدق c في الصف السابع يضمن التعادل بحيل الجمود. لا تخسر: استمر في الكش ولا تسمح للأسود بالترقية.",
        hint_en="Checks like Qb3+ keep Black busy. Taking on c2 when Black's king is on a1 is stalemate.",
        hint_ar="الكشات مثل Qb3+ تُشغل الأسود. أخذ البيدق على c2 وملك الأسود على a1 جمود.",
        why="0.00 at depth 85."),
    "pawn_triangulation_classic": dict(
        target_outcome="draw",
        description_en="Black defends the d5 pawn in time, so Stockfish rates this a draw. Hold it without losing your pawn.",
        description_ar="يدافع الأسود عن بيدق d5 في الوقت المناسب، لذلك يقيّم المحرك الوضعية تعادلًا. حافظ على التعادل دون أن تخسر بيدقك.",
        hint_en="cxd5 is the simplest; afterwards keep your king next to the pawn.",
        hint_ar="cxd5 هو الأبسط؛ وبعدها أبقِ ملكك بجانب البيدق.",
        why="0.00 at depth 85."),
    "pawn_shouldering": dict(
        target_outcome="draw",
        title_en="King and a-Pawn vs King", title_ar="الملك وبيدق a ضد الملك",
        description_en="An a-pawn cannot promote once Black's king reaches the corner, so this is a draw. Keep your pawn and do not lose.",
        description_ar="لا يمكن ترقية بيدق a إذا وصل ملك الأسود إلى الزاوية، لذلك الوضعية تعادل. احتفظ ببيدقك ولا تخسر.",
        hint_en="Kc4 and Kb4 keep the pawn protected; Black's king heads for a8.",
        hint_ar="Kc4 ثم Kb4 يحميان البيدق؛ وملك الأسود يتجه إلى a8.",
        why="0.00 at depth 75 (rook pawn, defending king reaches the corner)."),
    "pawn_double_breakthrough": dict(
        target_outcome="draw",
        title_en="Queenside 3 vs 3 Breakthrough?", title_ar="اختراق 3 ضد 3 على جناح الوزير؟",
        description_en="Black's king on e8 is close enough to stop b6, so Stockfish rates this a draw. Hold it without losing pawns.",
        description_ar="ملك الأسود على e8 قريب بما يكفي لإيقاف b6، لذلك يقيّم المحرك الوضعية تعادلًا. حافظ على التعادل دون أن تخسر بيادقك.",
        hint_en="b6 only wins when Black's king is far away. Here bring your king forward (Kd4 or Ke4).",
        hint_ar="b6 لا يفوز إلا إذا كان ملك الأسود بعيدًا. هنا قدّم ملكك (Kd4 أو Ke4).",
        why="0.00 at depth 78."),
    "rook_active_seventh": dict(
        target_outcome="draw",
        description_en="Material is equal and Stockfish rates this a draw. Keep your rook active and do not lose pawns.",
        description_ar="المادة متساوية ويقيّم المحرك الوضعية تعادلًا. أبقِ رخك نشطًا ولا تخسر بيادقك.",
        hint_en="Re2+ or Ra2 activate your rook.",
        hint_ar="Re2+ أو Ra2 ينشّطان رخك.",
        why="0.00 at depth 42."),
    "rook_king_cut_three_files": dict(
        target_outcome="draw",
        title_en="Pawn on e7 vs Rook", title_ar="بيدق على e7 ضد الرخ",
        description_en="Black's rook can always win your e7 pawn, so Stockfish rates this a draw. Do not lose: keep your rook safe.",
        description_ar="يستطيع رخ الأسود دائمًا كسب بيدقك على e7، لذلك يقيّم المحرك الوضعية تعادلًا. لا تخسر: أبقِ رخك في أمان.",
        hint_en="Re1 protects the pawn for now; Rg8+ Kxe7 is also a draw.",
        hint_ar="Re1 يحمي البيدق مؤقتًا؛ و‏Rg8+ ثم Kxe7 تعادل أيضًا.",
        why="0.00 at depth 72."),
    "minor_opposite_bishops_win": dict(
        target_outcome="draw",
        title_en="Opposite Bishops: One Pawn Is Not Enough", title_ar="فيلان مختلفا اللون: بيدق واحد لا يكفي",
        description_en="With opposite-colored bishops and one pawn, Black can give the bishop for the pawn, so this is a draw. Hold it without losing your bishop.",
        description_ar="مع فيلين مختلفي اللون وبيدق واحد، يستطيع الأسود التضحية بفيله مقابل البيدق، لذلك الوضعية تعادل. حافظ على التعادل دون أن تخسر فيلك.",
        hint_en="Keep your pawn and bishop safe; Bg6+ and Kd6 are fine.",
        hint_ar="أبقِ بيدقك وفيلك في أمان؛ Bg6+ و‏Kd6 نقلتان جيدتان.",
        why="0.00 at depth 78."),
    "queen_check_switch_passers": dict(
        target_outcome="draw",
        title_en="Queen and g-Pawn vs Queen", title_ar="وزير وبيدق g ضد وزير",
        description_en="Black's queen can keep checking, so Stockfish rates this a draw. Keep your g-pawn and do not lose your queen.",
        description_ar="يستطيع وزير الأسود الاستمرار في الكش، لذلك يقيّم المحرك الوضعية تعادلًا. احتفظ ببيدق g ولا تخسر وزيرك.",
        hint_en="Qf6 guards the pawn; hide your king from the checks (Kf1 or Kh1).",
        hint_ar="Qf6 يحمي البيدق؛ أبعد ملكك عن الكشات (Kf1 أو Kh1).",
        why="0.00 at depth 85."),
    "end_pawn_breakthrough_edge": dict(
        target_outcome="draw",
        title_en="Flank 3 vs 3 Breakthrough?", title_ar="اختراق 3 ضد 3 على الجناح؟",
        description_en="Black's king stands right in front of the pawns, so g6 does not win: Stockfish rates this a draw. Hold it.",
        description_ar="ملك الأسود يقف أمام البيادق مباشرة، لذلك لا تفوز g6: يقيّم المحرك الوضعية تعادلًا. حافظ على التعادل.",
        hint_en="Bring your king toward the center (Kf4); the breakthrough needs Black's king far away.",
        hint_ar="قرّب ملكك من الوسط (Kf4)؛ فالاختراق يحتاج أن يكون ملك الأسود بعيدًا.",
        why="0.00 at depth 79."),
    "end_rook_7th_activity": dict(
        target_outcome="draw",
        description_en="Despite your active rook, Stockfish rates this a draw. Keep the pressure without losing pawns.",
        description_ar="رغم نشاط رخك، يقيّم المحرك الوضعية تعادلًا. حافظ على الضغط دون أن تخسر بيادقك.",
        hint_en="Rb7 or g4 keep your pieces active; watch out for checks.",
        hint_ar="Rb7 أو g4 يُبقيان قطعك نشطة؛ وانتبه للكشات.",
        why="0.00 at depth 63."),
    # ---- "draw" drills that are wins -> win goal ------------------------
    "rook_pawn_race_finish": dict(
        target_outcome="win",
        title_en="Pawn Race vs Rook: Promote First", title_ar="سباق البيدق ضد الرخ: رقِّ أولًا",
        description_en="Stockfish shows that you (Black) win: promote the e-pawn and use the new queen to finish the game.",
        description_ar="يبيّن المحرك أنك (الأسود) تفوز: رقِّ بيدق e واستخدم الوزير الجديد لإنهاء المباراة.",
        hint_en="e1=Q+ wins; promoting to another piece does not.",
        hint_ar="e1=Q+ يفوز؛ أما الترقية إلى قطعة أخرى فلا.",
        why="#9 for Black at depth 102."),
    "minor_bishop_outpost_race": dict(
        target_outcome="win",
        title_en="Bishop vs Pawns: Convert the Extra Piece", title_ar="الفيل ضد البيادق: حوّل القطعة الزائدة إلى فوز",
        description_en="You are a bishop up and Stockfish rates this winning: use your king and bishop to win Black's pawns.",
        description_ar="أنت متقدم بفيل ويقيّم المحرك الوضعية فوزًا: استخدم ملكك وفيلك لكسب بيادق الأسود.",
        hint_en="Kf4 together with Bc2 or Bd3 attacks the black pawns.",
        hint_ar="Kf4 مع Bc2 أو Bd3 يهاجمان بيادق الأسود.",
        why="+6.98 at depth 35."),
    # ---- Vancura: the stored positions were lost for the defender -------
    "rook_vancura": dict(
        fen="R7/6k1/P7/8/8/1K6/8/5r2 b - - 0 1",
        hint_en="Play Rf6! to attack a6 from the side (a check first also holds); Ra1? or Re1? lose.",
        hint_ar="العب Rf6! لمهاجمة a6 من الجانب (والكش أولًا يصمد أيضًا)؛ أما Ra1 أو Re1 فتخسران.",
        why="Old FEN -7.18 for the defender. New FEN: Rf6 -0.01 / Rf3+ -0.01 (draw), Ra1/Re1 -4.28."),
    "rook_vancura_draw": dict(
        fen="R7/6k1/P7/8/8/1r6/2K5/8 b - - 0 1",
        description_en="Attack the a-pawn from the side to hold the draw.",
        description_ar="هاجم بيدق a من الجانب لتحافظ على التعادل.",
        hint_en="Rb6! attacks a6 from the 6th rank and holds; Ra3? or Rg3? lose.",
        hint_ar="Rb6! يهاجم a6 من الصف السادس ويصمد؛ أما Ra3 أو Rg3 فتخسران.",
        why="Old FEN -9.90 for the defender. New FEN: Rb6 0.00, Rh3 0.00, Ra3 -3.94, Rg3 -4.06."),
}

# Board + side keys (see playoutGoalKey in lesson_playout_logic.dart).
PROMOTE_KEYS = [  # material says "hold", Stockfish says the learner wins
    "8/8/1P2k3/8/8/1p1K4/8/8 w", "8/8/8/2k3P1/8/8/1pK5/8 w", "8/k7/8/8/p2K1P2/8/8/8 w",
    "5k2/8/2p5/2P2pp1/8/5KPP/8/8 w", "8/8/2k5/2p3p1/PpK3P1/1P6/8/8 w", "8/8/7p/2k4P/3p4/P2K4/8/8 w",
    "8/6p1/6p1/6P1/6PP/1kp5/8/1K6 w", "8/8/8/kp4p1/8/1K4PP/8/8 w", "8/6kp/8/p7/P7/1P6/8/4K3 w",
    "8/3ppp2/8/3PPP2/8/kp6/8/K7 w", "8/6pp/5p2/5PPP/8/pk6/8/1K6 w", "8/8/5k2/2p5/1pP5/1P3K2/8/8 w",
    "8/4k3/8/2p3K1/2Pp4/3P4/8/8 w", "8/8/3k3p/1p5P/1P6/4K3/8/8 w", "8/2p5/1p6/1P4k1/6P1/6K1/8/8 w",
    "8/8/8/4p3/1K2P3/7k/8/8 w", "8/8/4k3/2p3p1/2P3P1/3K4/8/8 w", "8/2B5/4k3/p5p1/Pb4P1/5P2/5K2/8 w",
    "8/6b1/pk6/1p6/1P3BP1/PK6/8/8 w", "3k4/8/K7/P4Bp1/3b2P1/8/8/8 w", "8/1k2r3/2p5/1p5P/1P6/2P5/2K2R2/8 w",
    "8/1kp5/1p4rP/8/8/2P5/1PK2R2/8 w", "8/2r3k1/5p2/P5p1/6P1/5P2/1R4K1/8 w", "2k3r1/7R/1KP5/8/8/8/8/8 w",
    "4k2r/6R1/3KP3/8/8/8/8/8 w", "r5k1/1R6/5PK1/8/8/8/8/8 w", "8/1K1k4/1P6/8/8/2R5/8/1r6 w",
    "4K3/4P2k/8/8/8/8/6R1/r7 w", "8/3k4/8/1K6/1P6/7R/8/1r6 w", "5r2/8/8/6P1/5PK1/8/8/5k2 w",
    "8/2PK4/7k/6p1/2r4p/1R6/8/8 w",
]
HOLD_KEYS = [  # material says "promote", Stockfish says 0.00 (depth 70)
    "8/K7/7p/8/5kPP/8/8/8 w",
]
