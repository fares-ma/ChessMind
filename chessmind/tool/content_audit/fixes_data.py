"""Reviewed data patches (checks 1-5). Every entry names the location, the
value it replaces and the engine evidence. Applied by apply_fixes.py.

Course locations use the audit ids: <chapter>/<section>/<lesson>#<snippet>
prefixed by the asset name.
"""

COURSE_PATCHES: list[dict] = [
    dict(loc="courses_14ch:endgame_7/rook_with_a_single_passed_pawn/drawing_with_the_passive_defense#48",
         op="rename_arrow", old="e1f1", new="d1f1",
         why="Arrow started on an empty square (e1). The sibling arrows are the rook moves along the "
             "first rank; Stockfish 19: Rf1 0.00 (holds) like Ra1/Rc1/Re1/Kh1, while Kf1 loses (-5.66)."),
    dict(loc="courses_14ch:endgame_7/rook_against_pawns/pawn_races_with_rooks#29",
         op="remove_arrow", move="d7e8", color="green",
         why="Ke8 was accepted as a key move but throws the win away: Stockfish 19 (4 s) Ke8 0.00 "
             "(…Rh1! and the rook reaches the 8th rank), while Ke7 +9.64 and Ke6 +8.82 keep winning."),
    dict(loc="courses_14ch:endgame_1/mating_with_king_and_queen/mating_patterns#13",
         op="set", key="fen", old="8/8/8/8/8/3K1Q2/8/4k3 w - - 0 0", new="8/8/8/8/8/3K1Q2/8/4k3 b - - 0 0",
         why="The text says 'this position is a draw by stalemate', but the FEN had White to move "
             "(not stalemate). With Black to move it is stalemate (python-chess is_stalemate=True)."),
    dict(loc="courses_14ch:beginner_4/material/value_of_material_exercise#3",
         op="set", key="comment", old="Black is up a queen.",
         new="Black's queen and pawn (10) against your rook and two pawns (7): Black is 3 points up.",
         why="Resolution of the '-3' material quiz claimed Black is a whole queen up; the board is "
             "Q+P (10) vs R+2P (7) = -3."),
    dict(loc="courses_14ch:beginner_4/material/value_of_material_exercise#3",
         op="set", key="comment_ar", old="الأسود متقدم بوزير.",
         new="وزير الأسود وبيدقه (10) مقابل رخك وبيدقيك (7): الأسود متقدّم بثلاث نقاط.",
         why="Arabic of the same corrected sentence."),
    # ---- round 2 (owner decision) ------------------------------------
    dict(loc="courses_14ch:beginner_8/tactical_motives_4/counting_attackers_and_defenders_exercise#35",
         op="quiz_index", old=1, new=0,
         why="'Is e4 a good option?' was marked Yes. Stockfish 19 (8 s): e4 -2.99 (1.e4 e5! and the "
             "Bf4 has no good square; Be3 d4 forks), best Nf3 -0.51."),
    dict(loc="courses_14ch:beginner_8/tactical_motives_4/counting_attackers_and_defenders_exercise#36",
         op="set", key="comment", old="You have 4 defenders against only 2 attackers.",
         new="Counting looks fine: 4 defenders against only 2 attackers. But e4 fails tactically: ...e5! "
             "attacks your bishop on f4 and it has no good square (after Be3, ...d4 forks bishop and knight).",
         why="Resolution now explains why the answer is No (engine line 1.e4 e5)."),
    dict(loc="courses_14ch:beginner_8/tactical_motives_4/counting_attackers_and_defenders_exercise#36",
         op="set", key="comment_ar", old="لديك 4 مدافعين مقابل مهاجمين فقط.",
         new="العدّ يبدو جيدًا: 4 مدافعين مقابل مهاجمَين فقط. لكن e4 تفشل تكتيكيًا: ‎...e5!‎ يهاجم فيلك على f4 "
             "ولا يجد مربعًا جيدًا (بعد Be3 تأتي ‎...d4‎ بشوكة على الفيل والحصان).",
         why="Arabic of the same explanation."),
    dict(loc="courses_14ch:endgame_5/pushing_connected_pawns_with_a_piece/knight_vs_bishop#46",
         op="set", key="comment", old="Now you can push.",
         new="Careful: pushing g6 right now only draws after ...Kg7!. The winning move is Kh6 first, then push. "
             "Here is what happens after g6 if Black reacts badly.",
         why="Stockfish 19 (15 s): g6 0.00 (12...Kg7 13.Kg5 Bxg6 14.Nxg6 Kxf7), Kh6 #12."),
    dict(loc="courses_14ch:endgame_5/pushing_connected_pawns_with_a_piece/knight_vs_bishop#46",
         op="set", key="comment_ar", old="الآن يمكنك الدفع.",
         new="انتبه: دفع g6 الآن يؤدي إلى التعادل فقط بعد ‎...Kg7!‎. النقلة الفائزة هي Kh6 أولًا ثم الدفع. "
             "وهذا ما يحدث بعد g6 إذا أخطأ الأسود في الرد.",
         why="Arabic of the same correction."),
    dict(loc="courses_14ch:endgame_5/pushing_connected_pawns_with_a_piece/knight_vs_bishop#46",
         op="set", key="arrows", old={"g5g6": "green"}, new={"g5g6": "yellow", "h5h6": "green"},
         why="Green arrow now marks the winning Kh6; g6 stays visible (yellow) as the move the line follows."),
]

ENDGAME_PATCHES: list[dict] = []
