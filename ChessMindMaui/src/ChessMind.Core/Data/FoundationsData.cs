using ChessMind.Core.Chess;

namespace ChessMind.Core.Data;

public sealed record FoundationLesson(
    string Id,
    int Order,
    string BadgeAr,
    string BadgeEn,
    string TitleAr,
    string TitleEn,
    string DescriptionAr,
    string DescriptionEn,
    string InitialFen,
    Side PlayerSide,
    IReadOnlyList<OpeningStep> Steps)
{
    public string Badge(bool isArabic) => isArabic ? BadgeAr : BadgeEn;
    public string Title(bool isArabic) => isArabic ? TitleAr : TitleEn;
    public string Description(bool isArabic) => isArabic ? DescriptionAr : DescriptionEn;
}

public static class FoundationsData
{
    public static IReadOnlyList<FoundationLesson> All { get; } =
    [
        new(
            Id: "fnd_center_dev",
            Order: 1,
            BadgeAr: "القواعد والمبادئ",
            BadgeEn: "Principles",
            TitleAr: "السيطرة على المركز ونشر القطع",
            TitleEn: "Control the Center & Develop Pieces",
            DescriptionAr: "تعلّم احتلال المربعات المركزية ثم تطوير الحصان والفيل والتبييت السريع لحماية الملك.",
            DescriptionEn: "Claim central squares first, develop knights before bishops, and castle your king safely.",
            InitialFen: ChessPosition.InitialFen,
            PlayerSide: Side.White,
            Steps:
            [
                new("e2e4", "الخطوة الأولى: ضع بيدقاً في المركز لفتح طريق الفيل والوزير.", "First: place a pawn in the center to open lines for your bishop and queen."),
                new("e7e5", "الخصم يقاتل على المركز بالمثل.", "Black fights for central space symmetrically."),
                new("g1f3", "انشر الحصان نحو المركز مع مهاجمة بيدق e5.", "Develop the knight toward the center while attacking e5."),
                new("b8c6", "الأسود يدافع عن بيدق المركز.", "Black defends the central pawn."),
                new("f1c4", "ضع الفيل على وتر نشط يصوّب نحو f7.", "Place your bishop on an active diagonal eyeing f7."),
                new("f8c5", "الأسود يكمل انتشاره.", "Black develops the dark-squared bishop."),
                new("e1g1", "بيّت مبكراً لحماية ملكك وإدخال الرخ في اللعب!", "Castle early to tuck your king away and activate your rook!")
            ]),

        new(
            Id: "fnd_back_rank",
            Order: 2,
            BadgeAr: "كش مات أساسي",
            BadgeEn: "Checkmate",
            TitleAr: "كش مات الصف الخلفي والتضحية بالرخ",
            TitleEn: "Back-Rank Deflection & Mate",
            DescriptionAr: "استغل عدم وجود متنفس للملك المحاصر خلف بيادقه لتنفيذ كش مات بالرخين.",
            DescriptionEn: "Overload the defender and punish an unventilated king trapped behind its own pawns.",
            InitialFen: "2r3k1/5ppp/8/8/8/8/4R3/4R1K1 w - - 0 1",
            PlayerSide: Side.White,
            Steps:
            [
                new("e2e8", "اضرب الصف الخلفي بالبطارية! الرخ في e1 يدعم e8.", "Infiltrate the back rank with your doubled battery!"),
                new("c8e8", "الخصم مجبر على أخذ الرخ الأول.", "Black must capture the first rook."),
                new("e1e8", "كش مات الصف الخلفي الكلاسيكية!", "Recapture on e8 — classic back-rank checkmate!")
            ]),

        new(
            Id: "fnd_pin_tactic",
            Order: 3,
            BadgeAr: "تكتيك الربط",
            BadgeEn: "Checks & Pins",
            TitleAr: "استغلال التثبيت المطلق (Pin)",
            TitleEn: "Winning a Pinned Piece",
            DescriptionAr: "القطعة المثبتة أمام الملك لا تستطيع الحركة — زد الضغط عليها بقطع إضافية.",
            DescriptionEn: "A piece pinned to its king cannot flee — pile up attackers to win it cleanly.",
            InitialFen: "4k3/3n1ppp/8/1B6/8/8/4RPPP/6K1 w - - 0 1",
            PlayerSide: Side.White,
            Steps:
            [
                new("e2d2", "لا تتعجل! اضغط بالرخ على الحصان المثبت أمام الملك.", "Pile up pressure! Attack the pinned knight again with your rook."),
                new("f7f6", "الأسود يحاول فتح مخرج لملكه.", "Black creates luft because the knight is paralyzed."),
                new("d2d7", "نكسب الحصان مجاناً لوجود التثبيت!", "Capture the helpless pinned knight cleanly!")
            ]),

        new(
            Id: "fnd_fork_royal",
            Order: 4,
            BadgeAr: "الشوكة",
            BadgeEn: "Knight Forks",
            TitleAr: "الشوكة الملكية بالحصان",
            TitleEn: "The Royal Knight Fork",
            DescriptionAr: "اقفز بالحصان لمهاجمة الملك والوزير معاً في نقلة واحدة.",
            DescriptionEn: "Jump your knight onto a square that attacks both enemy king and queen simultaneously.",
            InitialFen: "3qk3/8/8/4N3/8/8/6PP/6K1 w - - 0 1",
            PlayerSide: Side.White,
            Steps:
            [
                new("e5f7", "شوكة ملكية! الحصان يهدد الملك والوزير معاً.", "Royal fork! Attack the king on e8 and queen on d8 together."),
                new("e8e7", "الملك مجبر على التحرك.", "The king must step out of check."),
                new("f7d8", "الوزير يسقط بدون أي تعويض!", "Collect the enemy queen for free!")
            ]),

        new(
            Id: "fnd_promotion_race",
            Order: 5,
            BadgeAr: "مبادئ النهايات",
            BadgeEn: "Endgame Rule",
            TitleAr: "قوة البيدق السالك والترقية",
            TitleEn: "Passed Pawns & Promotion",
            DescriptionAr: "ادفع البيدق السالك بمساعدة الملك وحوّله إلى وزير لحسم النهاية.",
            DescriptionEn: "Escort your passed pawn up the board and promote it to a queen.",
            InitialFen: "8/3P4/3K4/8/8/8/6k1/8 w - - 0 1",
            PlayerSide: Side.White,
            Steps:
            [
                new("d7d8q", "الترقية المباشرة إلى وزير! تذكر دائماً: بيدق على الصف السابع يساوي قطعة كاملة تقريباً.", "Promote straight to a Queen! A 7th-rank passed pawn decides endgames.")
            ]),

        new(
            Id: "fnd_convert_win",
            Order: 6,
            BadgeAr: "حسم الأفضلية",
            BadgeEn: "Converting Edge",
            TitleAr: "تبسيط الموقف عند التفوق المادي",
            TitleEn: "Trade Pieces When Ahead",
            DescriptionAr: "عندما تتفوق برُخ أو قطعة، بادل القطع المتكافئة لتحويل التفوق إلى نهاية محسومة بسهولة.",
            DescriptionEn: "When ahead in material, trade the opponent's last active rook to reach an effortlessly winning endgame.",
            InitialFen: "3r2k1/5pp1/7p/8/3R4/8/3R1PPP/6K1 w - - 0 1",
            PlayerSide: Side.White,
            Steps:
            [
                new("d4d8", "نبادل زوجاً من الرخاخ فيتحول الموقف إلى رخ كامل تفوقاً مع سيطرة مطلقة!", "Trade down a pair of rooks cleanly — leaving an overwhelming extra rook!"),
                new("g8h7", "الملك يخرج من الكش بعد ضياع رخه.", "Black's king steps out of check after losing the defending rook."),
                new("d2d7", "نسيطر على الصف السابع لحسم البيادق والفوز بسهولة.", "Seize the 7th rank to mop up the remaining pawns effortlessly!")
            ]),

        new(
            Id: "fnd_notation_mastery",
            Order: 7,
            BadgeAr: "لغة الشطرنج",
            BadgeEn: "Notation",
            TitleAr: "قراءة الرموز الجبرية والمربعات الحيوية",
            TitleEn: "Mastering Chess Notation & Center Squares",
            DescriptionAr: "العمود يُرمز له بحرف (a–h) والصف برقم (1–8)، والرمز Nc3 يعني: حصان إلى مربع c3.",
            DescriptionEn: "Files run a–h, ranks run 1–8. 'Nc3' means Knight jumps to c3, protecting d5 & e4.",
            InitialFen: "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2",
            PlayerSide: Side.White,
            Steps:
            [
                new("b1c3", "أحسنت! Nc3 ينشر الحصان نحو مربع الوسط المراقَب ويستعد للضغط على d5.", "Great! Nc3 develops your knight cleanly toward d5 and supports the e4 pawn."),
                new("g8f6", "الأسود ينشر حصانه الآخر لمهاجمة بيدق e4.", "Black develops their knight to pressure e4."),
                new("g1f3", "والآن Nf3 — ينشر الحصان الثاني ويدافع بنشاط عن e4.", "Now Nf3! Develops your second knight and defends e4 naturally.")
            ]),

        new(
            Id: "fnd_eval_bar_sense",
            Order: 8,
            BadgeAr: "شريط التقييم",
            BadgeEn: "Eval Sense",
            TitleAr: "كيف تقرأ شريط التقييم وتستغل الخطأ",
            TitleEn: "Reading the Eval Bar & Seizing Mistakes",
            DescriptionAr: "كل بيدق يعادل +1.0 في التقييم. عندما يخطئ الخصم يقفز الشريط لصالحك — اقتنص الفرصة فوراً!",
            DescriptionEn: "Each pawn equals ~+1.0 on the eval bar. When an opponent slips, spot the concrete tactic that proves your advantage.",
            InitialFen: "r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3",
            PlayerSide: Side.Black,
            Steps:
            [
                new("g8f6", "تطوير سليم على مربع f6 (متوازن حول 0.0).", "Natural development to f6 keeping evaluation completely balanced around 0.0."),
                new("d2d3", "نقلة هادئة تدعم الوسط وتفتح للفيل.", "Quiet supportive move defending e4 and opening the c1 bishop."),
                new("f8c5", "الآن Bc5 ينشر الفيل مقابل فيل c4 — معركة متكافئة بالكامل.", "Now Bc5 activates your bishop symmetrically against c4 — balanced battle!")
            ]),

        new(
            Id: "fnd_hanging_pieces",
            Order: 9,
            BadgeAr: "رؤية التهديد",
            BadgeEn: "Hanging Pieces",
            TitleAr: "صيد القطع المعلقة غير المحمية",
            TitleEn: "Spotting Undefended Pieces",
            DescriptionAr: "قبل كل نقلة تفحص القطع غير المحمية على الرقعة — ستحسم نصف مبارياتك بهذه القاعدة البسيطة.",
            DescriptionEn: "Scan for loose, undefended enemy pieces before every move — half of club games swing on simple captures.",
            InitialFen: "r1bq1rk1/ppp2ppp/2n5/3np3/2B5/2N2N2/PPPP1PPP/R1BQ1RK1 w - - 0 7",
            PlayerSide: Side.White,
            Steps:
            [
                new("c3d5", "الحصان في d5 لم يكن محمياً بالقدر الكافي — نربح أفضلية فورية!", "Capture cleanly on d5 to seize the initiative!"),
                new("c8e6", "الأسود يطوّر فيله ويعزّز الوسط.", "Black develops the light bishop."),
                new("d2d3", "نثبّت وسطنا ونحمي الفيل مع تفوق مريح.", "Solidify the center and prepare smooth piece play.")
            ]),

        new(
            Id: "fnd_pawn_structure",
            Order: 10,
            BadgeAr: "هيكل البيادق",
            BadgeEn: "Pawn Chains",
            TitleAr: "ضرب قاعدة سلسلة البيادق",
            TitleEn: "Undermining the Pawn Chain Base",
            DescriptionAr: "لا تهاجم رأس السلسلة القوي؛ اضرب قاعدتها الخلفية لتنهار السلسلة كلها!",
            DescriptionEn: "Never bash against the defended tip of a pawn chain — undermine its base instead.",
            InitialFen: "rnbqkbnr/pp3ppp/4p3/2ppP3/3P4/2P5/PP3PPP/RNBQKBNR b KQkq - 0 4",
            PlayerSide: Side.Black,
            Steps:
            [
                new("b8c6", "نكثف الضغط على بيدق d4 (قاعدة سلسلة الأبيض e5-d4).", "Pile pressure onto d4, the base of White's e5-d4 chain!"),
                new("g1f3", "الأبيض يحاول تدعيم الوسط.", "White defends d4."),
                new("d8b6", "ضغط ثلاثي مباشر على d4 وعلى b2!", "Attack d4 three times while eyeing b2!")
            ]),

        new(
            Id: "fnd_rook_open_files",
            Order: 11,
            BadgeAr: "نشاط القطع",
            BadgeEn: "Open Files",
            TitleAr: "الرخاخ تعشق الأعمدة المفتوحة",
            TitleEn: "Seize Open Files with Rooks",
            DescriptionAr: "ضع رخك على العمود المفتوح أولاً لتتسلل للصف السابع وتفرض سيطرتك.",
            DescriptionEn: "Place rooks on open files early so you can invade the 7th rank first.",
            InitialFen: "3r2k1/pp3ppp/8/8/8/8/PP3PPP/R4RK1 w - - 0 18",
            PlayerSide: Side.White,
            Steps:
            [
                new("a1d1", "نحتل العمود المفتوح الوحيد فوراً لمنازعة الخصم!", "Contest the open d-file immediately with your inactive rook!"),
                new("d8d1", "الأسود يبادل الرخاخ.", "Black exchanges a pair."),
                new("f1d1", "الآن امتلكنا العمود d بالكامل مع تهديد Rd8#!", "Now we own the d-file completely with back-rank threats!")
            ]),

        new(
            Id: "fnd_converting_advantage",
            Order: 12,
            BadgeAr: "اللعب الكامل",
            BadgeEn: "Conversion",
            TitleAr: "تكتيك الإبعاد لحسم المباراة",
            TitleEn: "Deflection to Seal the Victory",
            DescriptionAr: "عندما تكون متقدماً أو تهاجم ملكاً مكشوفاً، ابحث عن نقلة تبعد آخر مدافع وتفتح الباب للكش مات.",
            DescriptionEn: "Spot the deflection shot that pulls the last defender away from checkmate.",
            InitialFen: "3r2k1/5ppp/8/8/8/1Q6/5PPP/4R1K1 w - - 0 28",
            PlayerSide: Side.White,
            Steps:
            [
                new("b3b8", "تهديد مباشر على الصف الثامن يشتت انتباه الرخ المدافعة.", "Challenge the 8th rank to pull the defending rook off e8!"),
                new("d8b8", "الرخ يضطر لمغادرة حماية e8.", "Black's rook leaves e8 undefended."),
                new("e1e8", "كش مات فوري في الصف الخلفي!", "Clean back-rank checkmate!")
            ])
    ];
}
