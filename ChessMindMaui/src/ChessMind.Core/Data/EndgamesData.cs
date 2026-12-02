using System.IO.Compression;
using System.Reflection;
using System.Text.Json;
using ChessMind.Core.Chess;

namespace ChessMind.Core.Data;

public enum EndgameGoal
{
    Win,
    Draw,
}

public sealed record EndgameDrill(
    string Id,
    string Category,
    string Fen,
    Side PlayerSide,
    EndgameGoal Goal,
    int Difficulty,
    string TitleAr,
    string TitleEn,
    string GoalAr,
    string GoalEn,
    string TipAr,
    string TipEn)
{
    public string Title(bool isArabic) => isArabic ? TitleAr : TitleEn;
    public string GoalText(bool isArabic) => isArabic ? GoalAr : GoalEn;
    public string TipText(bool isArabic) => isArabic ? TipAr : TipEn;
}

public static class EndgamesData
{
    public static IReadOnlyList<string> Categories { get; } =
    [
        "basicMates",
        "pawnEndgames",
        "rookEndgames",
        "minorPieces",
        "queenEndgames",
    ];

    private static readonly Lazy<IReadOnlyList<EndgameDrill>> LazyAll = new(LoadEndgames, LazyThreadSafetyMode.ExecutionAndPublication);
    public static IReadOnlyList<EndgameDrill> All => LazyAll.Value;
    public static bool IsLoaded => LazyAll.IsValueCreated;
    public static int FastCount => LazyAll.IsValueCreated ? LazyAll.Value.Count : 60;

    private static IReadOnlyList<EndgameDrill> LoadEndgames()
    {
        try
        {
            Assembly asm = typeof(EndgamesData).Assembly;
            string? resName = asm.GetManifestResourceNames()
                .FirstOrDefault(n => n.EndsWith("endgames_60.json.gz", StringComparison.OrdinalIgnoreCase));
            if (resName is not null)
            {
                using Stream? stream = asm.GetManifestResourceStream(resName);
                if (stream is not null)
                {
                    using var gz = new GZipStream(stream, CompressionMode.Decompress);
                    using var doc = JsonDocument.Parse(gz);
                    if (doc.RootElement.TryGetProperty("items", out var itemsEl) && itemsEl.ValueKind == JsonValueKind.Array)
                    {
                        var list = new List<EndgameDrill>();
                        var seen = new HashSet<string>(StringComparer.Ordinal);
                        foreach (var el in itemsEl.EnumerateArray())
                        {
                            string id = el.GetProperty("id").GetString() ?? "";
                            if (string.IsNullOrWhiteSpace(id) || !seen.Add(id)) continue;
                            string cat = el.GetProperty("category").GetString() ?? "basicMates";
                            string fen = el.GetProperty("fen").GetString() ?? "";
                            Side side = el.GetProperty("player_side").GetString() == "b" ? Side.Black : Side.White;
                            EndgameGoal goal = el.GetProperty("target_outcome").GetString() == "draw" ? EndgameGoal.Draw : EndgameGoal.Win;
                            int diff = el.TryGetProperty("difficulty", out var dEl) && dEl.TryGetInt32(out int d) ? d : 1;
                            string titleAr = el.GetProperty("title_ar").GetString() ?? "";
                            string titleEn = el.GetProperty("title_en").GetString() ?? "";
                            string descAr = el.GetProperty("description_ar").GetString() ?? "";
                            string descEn = el.GetProperty("description_en").GetString() ?? "";
                            string hintAr = el.GetProperty("hint_ar").GetString() ?? "";
                            string hintEn = el.GetProperty("hint_en").GetString() ?? "";
                            list.Add(new EndgameDrill(id, cat, fen, side, goal, diff, titleAr, titleEn, descAr, descEn, hintAr, hintEn));
                        }
                        if (list.Count >= 60)
                            return list;
                    }
                }
            }
        }
        catch { }
        return FallbackAll;
    }

    private static IReadOnlyList<EndgameDrill> FallbackAll { get; } =
    [
        // 1. Basic Checkmates (4)
        new("mate_kq_k", "basicMates", "8/8/8/4k3/8/8/3Q4/4K3 w - - 0 1", Side.White, EndgameGoal.Win, 1,
            "كش مات بالوزير والملك", "King & Queen Checkmate",
            "ادفع الملك الأسود إلى الحافة ونفّذ كش مات دون تعادل.",
            "Drive the black king to the edge and deliver checkmate without stalemate.",
            "احصر الملك بالوزير على مسافة قفزة حصان، ثم اقترب بملكك لتنفيذ المات.",
            "Restrict the king with your queen at a knight's distance, then bring your king in."),
        new("mate_kr_k", "basicMates", "8/8/3k4/8/8/8/2R5/4K3 w - - 0 1", Side.White, EndgameGoal.Win, 1,
            "كش مات بالرخ والملك", "King & Rook Checkmate",
            "اقطع الطريق على الملك بالرخ وحاصره على حافة الرقعة.",
            "Cut off the king with your rook and corner it on the board edge.",
            "استخدم الرخ لبناء سياج، وانتظر نقلة انتظار عند اللزوم لتحقيق التقابل.",
            "Use the rook to cut off ranks/files and wait when needed to gain opposition."),
        new("mate_k2r_k", "basicMates", "8/8/4k3/8/8/8/R7/1R2K3 w - - 0 1", Side.White, EndgameGoal.Win, 1,
            "مات السُّلّم برُخّين", "Ladder Mate (Two Rooks)",
            "ادفع الملك صفاً بعد صف باستخدام الرخّين بالتناوب.",
            "Push the king back rank by rank using alternating rook checks.",
            "اقطع صفاً بالرخ الأول ثم أعطِ كشاً بالرخ الثاني، وابعِدهما إذا اقترب الملك.",
            "Cut off a rank with one rook, check with the other, and swing away if attacked."),
        new("mate_k2b_k", "basicMates", "8/8/8/3k4/8/8/2BB4/4K3 w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "كش مات بالفيلين", "Two Bishops Checkmate",
            "تعاون بالملك والفيلين لدفع الملك الأسود إلى الزاوية.",
            "Coordinate king and bishops to herd the enemy king into a corner.",
            "ضع الفيلين جنباً إلى جنب في الوسط لخلق حاجز قطري لا يُخترق.",
            "Place the bishops side by side in the center to form an impassable diagonal wall."),

        // 2. Pawn Endgames (4)
        new("pawn_opposition_1", "pawnEndgames", "4k3/8/4K3/4P3/8/8/8/8 w - - 0 1", Side.White, EndgameGoal.Win, 1,
            "المربعات المفتاحية والتقابل", "Key Squares & Opposition",
            "رقِّ البيدق إلى وزير وحقّق الفوز.",
            "Promote the pawn to a queen and win the game.",
            "تقدّم بالملك أولاً ولا تدفع البيدق بكش! حافظ على التقابل المباشر.",
            "Lead with your king, avoid pushing with check, and seize direct opposition."),
        new("pawn_breakthrough", "pawnEndgames", "8/5ppp/2k5/5PPP/8/3K4/8/8 w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "اختراق البيادق (3 ضد 3)", "Pawn Breakthrough (3 vs 3)",
            "ضحِّ ببيدق أو اثنين لفتح الطريق أمام ترقية بيدق.",
            "Sacrifice pawns tactically to create an unstoppable passed pawn.",
            "ابدأ بالنقلة المركزية g6! لفتح ثغرة حاسمة في جدار البيادق.",
            "Strike with g6! to shatter the pawn chain and force a promotion."),
        new("pawn_outside_passer", "pawnEndgames", "8/8/1p2k3/p7/P2K4/1P6/8/8 w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "التقاط البيادق بالملك النشيط", "Active King Penetration",
            "تسلّل بملكك لالتهام بيادق الخصم والفوز.",
            "Infiltrate with your active king to win the opponent's pawns.",
            "تجنّب خسارة التقابل وتقدّم نحو مربعات الاختراق c4-b5 أو e5.",
            "Keep the opposition and outflank toward c4/b5 or e5."),
        new("pawn_stalemate_defense", "pawnEndgames", "8/8/8/8/4k3/4p3/8/4K3 w - - 0 1", Side.White, EndgameGoal.Draw, 1,
            "الدفاع وانتزاع التعادل", "Stalemate Defense",
            "امنع الأسود من الفوز وانتزع التعادل بتكنيك التقابل العكسي.",
            "Hold the draw by forcing stalemate or winning the pawn.",
            "تراجع مباشرة إلى e1 عند الضرورة واستعد لاحتلال خانة الترقية.",
            "Step directly in front of the pawn and use stalemate motifs."),

        // 3. Rook Endgames (4)
        new("rook_lucena", "rookEndgames", "1K1k4/1P6/8/8/8/8/r7/4R3 w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "وضعية لوسينا (بناء الجسر)", "Lucena Position (Building the Bridge)",
            "حرّر الملك الأبيض ورقِّ البيدق للفوز.",
            "Free your king from the promotion square and win.",
            "أعطِ كشاً بالرخ لإبعاد الملك الأسود، ثم ضع رخك في الصف الرابع لبناء الجسر.",
            "Check the enemy king away, then lift your rook to the 4th rank to shield checks."),
        new("rook_philidor", "rookEndgames", "8/8/4k3/4p3/8/4K3/r7/5R2 b - - 0 1", Side.Black, EndgameGoal.Draw, 2,
            "دفاع فيليدور (التعادل في الرخاخ)", "Philidor Defense (Draw)",
            "دافع بدقة بالرخ في الصف السادس لمنع تقدم الملك الأبيض.",
            "Hold the draw by keeping your rook on the 3rd/6th rank until the pawn advances.",
            "ثبّت رخك على الصف السادس (a6) لمنع الملك، وعندما يتقدّم البيدق انتقل للكش من الخلف.",
            "Keep your rook on the 3rd rank from white (6th rank); once the pawn pushes, check from behind."),
        new("rook_cutoff", "rookEndgames", "8/5pk1/8/4P3/4K3/8/8/3R1r2 w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "عزل ملك الخصم في نهاية الرخاخ", "Cutting Off the King",
            "ادفع البيدق السالك بالتعاون مع الملك والرخ لتحقيق الفوز.",
            "Push the passed pawn with king support while keeping the enemy king cut off.",
            "الرخ ينشط خلف البيدق السالك، والملك يتقدم للمساندة.",
            "Place your rook behind the passed pawn and advance your king."),
        new("rook_vs_pawn", "rookEndgames", "8/8/8/8/3k4/3p4/8/R3K3 w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "الرخ ضد بيدق متقدم", "Rook vs Advanced Pawn",
            "أوقف البيدق الأسود واقبض عليه لتحقيق الفوز.",
            "Stop the enemy pawn, capture it, and convert the rook advantage.",
            "اقطع طريق الملك بالكش أو قف خلف البيدق واقترب بملكك فوراً.",
            "Check to gain a tempo or attack the pawn while rushing your king in."),

        // 4. Minor Piece Endgames (2)
        new("minor_knight_fork", "minorPieces", "8/8/2k5/8/2N5/4K3/5P2/8 w - - 0 1", Side.White, EndgameGoal.Win, 1,
            "الحصان والبيدق ضد الملك", "Knight & Pawn vs King",
            "رافق البيدق بالملك والحصان حتى الترقية والفوز.",
            "Escort the pawn to promotion with coordinated king and knight maneuvers.",
            "استخدم الحصان لإبعاد الملك عن المربعات الحرجة ولا تتعجل بدفع البيدق.",
            "Control key squares with the knight and advance your king ahead of the pawn."),
        new("minor_opposite_bishops", "minorPieces", "8/8/3k4/3p4/4b3/3B4/3KP3/8 b - - 0 1", Side.Black, EndgameGoal.Draw, 2,
            "فيلان متعاكسا اللون (حصن التعادل)", "Opposite-Colored Bishops Fortress",
            "ابنِ حصناً دفاعياً على المربعات المتاحة وانتزع التعادل.",
            "Set up a blockade on the bishop's color complex to hold the draw.",
            "ضع ملكك وفيلك على ألوان المربعات التي لا يسيطر عليها فيل الخصم.",
            "Blockade on the opposite color squares where the enemy bishop cannot attack."),

        // 5. Queen Endgames (2)
        new("queen_vs_7th_pawn", "queenEndgames", "8/8/2Q5/K7/8/8/3pk3/8 w - - 0 1", Side.White, EndgameGoal.Win, 3,
            "الوزير ضد بيدق على الصف السابع", "Queen vs Pawn on the 7th Rank",
            "أجبر الملك الأسود على الوقوف أمام بيدقه لتقريب ملكك والفوز.",
            "Force the enemy king in front of its pawn to gain tempos for your king.",
            "اقترب بالوزير بسلسلة كشات حتى يضطر الملك للنزول لـ d1 أو e1 ثم قرّب ملكك.",
            "Staircase check the black king onto the promotion square, then step your king closer."),
        new("queen_perpetual", "queenEndgames", "6k1/5ppp/8/8/8/1Q6/5PPP/q4RK1 w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "كش مات الصف الخلفي بالوزير والرخ", "Back-Rank Queen & Rook Coordination",
            "احمِ ملكك واستثمر ضعف الصف الخلفي للأسود.",
            "Exploit Black's back-rank weakness while securing your king.",
            "ابحث عن تهديد مباشر على f7 أو الصف الثامن قبل أن ينظم الخصم دفاعه.",
            "Look for forcing checks on the 8th rank or f7."),

        // 6. Pro Endgame Essentials (+4 drills -> 20 total)
        new("end_square_rule", "pawnEndgames", "8/p7/8/8/8/6k1/8/6K1 w - - 0 1", Side.White, EndgameGoal.Draw, 1,
            "قاعدة المربع (إدراك البيدق الهارب)", "The Rule of the Square",
            "تأكّد من دخول ملكك إلى مربع البيدق الهارب أو استخدام التهديد المضاد لتحقيق التعادل.",
            "Step inside the escaping pawn's square with your king to catch it in time.",
            "حرّك ملكك قطرياً أو أفقياً فوراً داخل مربع البيدق قبل فوات الأوان.",
            "Step your king swiftly toward the b7/a6 square before the pawn runs away."),
        new("end_pawn_breakthrough_edge", "pawnEndgames", "6k1/5ppp/8/5PPP/8/6K1/8/8 w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "تحطيم جدار ثلاثة بيادق على الجناح", "Flank 3 vs 3 Breakthrough",
            "اضغط بـ g6! للتضحية المؤقتة وإجبار أحد بيادقك على الترقية.",
            "Launch g6! to crack open the 3v3 flank pawn formation and promote.",
            "حساب التضحية المزدوجة بالبيدق: إن أخذ f6 أدفع h6، وإن أخذ h6 أدفع f6!",
            "Sacrifice cleanly: if ...fxg6 push h6!, if ...hxg6 push f6!"),
        new("end_passed_pawn_deflection", "rookEndgames", "8/P4pk1/6p1/7p/R7/6K1/r7/8 w - - 0 1", Side.White, EndgameGoal.Win, 3,
            "إبعاد الرخ المدافعة بالبيدق السالك", "Passed Pawn Deflection",
            "استخدم البيدق على الصف السابع لإبعاد رخ الخصم وكسب نهاية فائزة.",
            "Use your a7 passed pawn as a decoy to force passive rook defense and win.",
            "نشّط رخك خلف البيدق أو حرّر الملك لالتهام بيادق الجناح الآخر.",
            "Keep checking/activating pieces while the black rook stays tied to a8."),
        new("end_rook_7th_activity", "rookEndgames", "2r3k1/R4p2/6p1/8/8/6P1/5P1K/8 w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "نشاط الرخ في الصف السابع", "Monster Rook on the 7th Rank",
            "الأسلوب الذهبي: الرخ في الصف السابع يساوي بيدقاً كاملاً من التعويض ويحسم الفوز.",
            "Use your active 7th-rank rook to paralyze the enemy pieces and advance your pawns.",
            "فعّل ملكك نحو الوسط مع إبقاء الضغط المستمر على بيدق f7.",
            "Centralize your king safely while keeping maximum pressure on f7."),
    
        // 7. Expanded Flutter Endgames (+8 drills)
        new("pawn_distant_opposition", "pawnEndgames", "4k3/8/8/8/3P4/8/8/4K3 w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "التقابل البعيد في نهايات البيادق", "Distant Opposition",
            "اكسب التقابل البعيد بالملك وتقدّم لترقية البيدق.", "Seize distant opposition with your king and escort the pawn to promotion.",
            "اترك عدداً فردياً من المربعات بين الملكين (Ke2!) ثم حوّل للتقابل المباشر.", "Leave an odd number of squares between the kings (Ke2!) and convert to direct opposition."),
        new("pawn_rule_of_square", "pawnEndgames", "8/8/k7/p7/5K2/8/8/8 w - - 0 1", Side.White, EndgameGoal.Draw, 1,
            "قاعدة المربع (اللحاق بالبيدق)", "Rule of the Square",
            "ادخل مربع البيدق السالك فوراً وأمسك به لانتزاع التعادل.", "Step inside the passed pawn's square immediately to catch it and draw.",
            "تقدّم نحو عمود e (Ke4 أو Ke3) لتدخل مربع البيدق قبل أن يبتعد.", "Move into the e-file (Ke4 or Ke3) to enter the pawn's square in time."),
        new("rook_vancura", "rookEndgames", "2R5/K5k1/P7/8/8/5r2/8/8 b - - 0 1", Side.Black, EndgameGoal.Draw, 3,
            "دفاع فانكورا (ضد بيدق الرخ)", "Vancura Rook Defense",
            "هاجم البيدق من الجانب واعطِ كشات جانبية لتعادل النهاية.", "Attack the rook pawn laterally and give side checks to hold the draw.",
            "العب Rf6 لمهاجمة a6 من الجانب؛ وإذا تقدّم الملك إلى b7 أعطِ كشات من العمود f.", "Play Rf6 to pressure a6 laterally; whenever the king steps to b7, check from the f-file."),
        new("rook_connected_pawns", "rookEndgames", "4r3/6k1/8/5PP1/6K1/8/8/7R w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "الرخ وبيدقان متصلان", "Rook + Two Connected Pawns",
            "ادفع البيدقين المتصلين بتناغم مع الملك والرخ لتحقيق الفوز.", "Advance the connected pawns in harmony with king and rook to win.",
            "حافظ على البيدقين جنباً إلى جنب، واستخدم الرخ على العمود السابع أو السادس عند اللزوم.", "Keep the pawns advancing side-by-side and activate your rook to shield checks."),
        new("minor_knight_vs_bad_bishop", "minorPieces", "3b1k2/8/3p4/p1pNpKp1/P1P1P1P1/3P4/8/8 w - - 0 1", Side.White, EndgameGoal.Win, 2,
            "الحصان الجيد ضد الفيل السيئ", "Good Knight vs Bad Bishop",
            "اخترق بالملك والحصان عبر المربعات الفاتحة التي لا يحميها الفيل.", "Penetrate with your king and knight on the light squares the bad bishop cannot guard.",
            "كل بيادق الأسود على مربعات داكنة تعيق فيله؛ تسلّل بملكك إلى e6 ثم التهم d6.", "Black's pawns are stuck on dark squares; infiltrate with Ke6 to capture d6."),
        new("minor_wrong_bishop_draw", "minorPieces", "6k1/8/5K2/5B1P/8/8/8/8 b - - 0 1", Side.Black, EndgameGoal.Draw, 1,
            "الفيل وبيدق الرخ المخالف للون", "Bishop + Wrong-Color Rook Pawn Draw",
            "ثبّت ملكك في الزاوية h8 المخالفة للون الفيل وانتزع التعادل.", "Anchor your king in the h8 corner opposite the bishop's color to hold the draw.",
            "خانة الترقية h8 داكنة وفيل الأبيض فاتح؛ ادخل الزاوية h8 ولن يقدر الأبيض على إخراجك.", "The h8 promotion square is dark while White's bishop is light-squared — reach h8 to draw."),
        new("minor_rook_vs_bishop_draw", "minorPieces", "6k1/R7/4bK2/8/8/8/8/8 b - - 0 1", Side.Black, EndgameGoal.Draw, 2,
            "الرخ ضد الفيل (الزاوية الآمنة)", "Rook vs Bishop Draw",
            "توجّه نحو الزاوية الآمنة المخالفة للون فيلك ودافع بدقة للتعادل.", "Head to the safe corner opposite your bishop's color and defend cleanly.",
            "فيلك على المربعات الفاتحة، لذا الزاوية h8 الداكنة هي ملاذك الآمن ضد المات.", "With a light-squared bishop, the dark h8 corner is the safe haven against checkmate."),
        new("queen_vs_rook", "queenEndgames", "4k3/3r4/4K3/2Q5/8/8/8/8 w - - 0 1", Side.White, EndgameGoal.Win, 3,
            "الوزير ضد الرخ (وضعية فيليدور)", "Queen vs Rook (Philidor Position)",
            "ابعد الرخ عن ملكه بالشوكات والكشات المتتالية حتى تربحه أو تنفّذ المات.", "Separate the rook from its king with forcing checks and forks to win.",
            "ابدأ بكش Qc8+ لإجبار الرخ على الرجوع، ثم هاجم بالوزير وملكك معاً.", "Check with Qc8+ to drive the rook back, then coordinate queen forks and mating threats."),
    ];
}