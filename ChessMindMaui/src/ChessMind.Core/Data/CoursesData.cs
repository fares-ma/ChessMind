using ChessMind.Core.Chess;

namespace ChessMind.Core.Data;

public enum CourseTrack
{
    Foundations,
    Tactics,
    StrategyEndgames
}

public sealed record CourseLessonStep(
    string Fen,
    string ExplanationAr,
    string ExplanationEn,
    IReadOnlyList<string> ExpectedMovesUci,
    IReadOnlyList<string> HighlightSquares,
    IReadOnlyList<string> Arrows)
{
    public bool IsInteractive => ExpectedMovesUci.Count > 0;
    public string Explanation(bool isArabic) => isArabic ? ExplanationAr : ExplanationEn;
}

public sealed record CourseLesson(
    string Id,
    string ChapterId,
    string TitleAr,
    string TitleEn,
    int XpReward,
    IReadOnlyList<CourseLessonStep> Steps)
{
    public string Title(bool isArabic) => isArabic ? TitleAr : TitleEn;
}

public sealed record CourseChapter(
    string Id,
    int Order,
    CourseTrack Track,
    string TitleAr,
    string TitleEn,
    string SubtitleAr,
    string SubtitleEn,
    bool IsCheckpoint,
    IReadOnlyList<CourseLesson> Lessons)
{
    public string Title(bool isArabic) => isArabic ? TitleAr : TitleEn;
    public string Subtitle(bool isArabic) => isArabic ? SubtitleAr : SubtitleEn;
}

public static class CoursesData
{
    public static IReadOnlyList<CourseChapter> Chapters { get; } =
    [
        new(
            Id: "ch_1",
            Order: 1,
            Track: CourseTrack.Foundations,
            TitleAr: "حركة القطع والأسر",
            TitleEn: "Piece Movement & Captures",
            SubtitleAr: "أتقن حركة كل قطعة شطرنج وكيفية أسر قطع الخصم.",
            SubtitleEn: "Master how every chess piece moves and captures opponent pieces.",
            IsCheckpoint: false,
            Lessons: [
                new(
                    Id: "ch1_l1",
                    ChapterId: "ch_1",
                    TitleAr: "الرخ والفيل",
                    TitleEn: "The Rook & Bishop",
                    XpReward: 20,
                    Steps: [
                        new("4k3/8/8/4n3/8/8/8/4R1K1 w - - 0 1", "يتحرّك الرخ أفقياً أو عمودياً لأي عدد من المربعات المفتوحة. التقط الحصان الأسود على e5!", "The Rook slides vertically or horizontally across open squares. Capture the black knight on e5!", ["e1e5"], ["e1", "e5"], []),
                        new("6k1/5p2/4r3/8/8/1B6/8/6K1 w - - 0 1", "يتحرّك الفيل قطرياً على نفس لون مربعاته دائماً. التقط الرخ على e6!", "The Bishop glides diagonally, always staying on the same square color. Capture the rook on e6!", ["b3e6"], ["b3", "e6"], []),
                    ]),
                new(
                    Id: "ch1_l2",
                    ChapterId: "ch_1",
                    TitleAr: "الوزير والحصان",
                    TitleEn: "The Queen & Knight",
                    XpReward: 20,
                    Steps: [
                        new("6k1/8/8/2q5/8/4Q3/8/6K1 w - - 0 1", "الوزير أقوى قطعة في الشطرنج؛ يجمع بين حركة الرخ والفيل. التقط الوزير الأسود على c5!", "The Queen is the most powerful piece, combining Rook and Bishop movement. Capture the queen on c5!", ["e3c5"], ["e3", "c5"], []),
                        new("4k3/8/8/8/3q4/3PPP2/4N3/4K3 w - - 0 1", "الحصان هو القطعة الوحيدة التي تقفز فوق القطع الأخرى على شكل حرف L. اقفز فوق بيادقك والتقط الوزير على d4!", "The Knight is the only piece that can jump over other pieces in an L-shape. Leap over your pawns to capture on d4!", ["e2d4"], ["e2", "d4"], []),
                        new("4k3/8/8/3r4/8/2N5/8/4K3 w - - 0 1", "اقفز بالحصان مربعين للأعلى ومربعاً لليمين لالتقاط الرخ على d5.", "Jump two squares up and one square right to capture the rook on d5.", ["c3d5"], ["c3", "d5"], []),
                    ]),
                new(
                    Id: "ch1_l3",
                    ChapterId: "ch_1",
                    TitleAr: "البيادق والملك",
                    TitleEn: "Pawns & The King",
                    XpReward: 20,
                    Steps: [
                        new("4k3/8/8/8/8/8/4P3/4K3 w - - 0 1", "في نقلته الأولى فقط، يستطيع البيدق التقدّم مربعين للأمام. ادفع البيدق إلى e4 للسيطرة على الوسط!", "On its very first move, a pawn may advance two squares forward. Push the pawn to e4 to claim the center!", ["e2e4"], ["e4"], []),
                        new("4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1", "يتحرّك البيدق للأمام لكنه يأسر قطرياً بمربع واحد! التقط البيدق الأسود على d5.", "Pawns move forward, but they capture diagonally by one square! Capture the black pawn on d5.", ["e4d5"], ["e4", "d5"], []),
                        new("6k1/5p2/8/8/8/4n3/4K3/8 w - - 0 1", "يتحرّك الملك مربعاً واحداً في أي اتجاه آمن. التقط الحصان غير المحمي على e3!", "The King moves one square in any safe direction. Capture the undefended knight on e3!", ["e2e3"], ["e2", "e3"], []),
                    ]),
            ]),
        new(
            Id: "ch_2",
            Order: 2,
            Track: CourseTrack.Foundations,
            TitleAr: "الكش والهروب",
            TitleEn: "Checks & Escapes",
            SubtitleAr: "تعلّم كيف تهدد الملك، وكيف تنجو من الكش، والفرق بين المات والتعادل.",
            SubtitleEn: "Learn how to give check, escape danger, and tell checkmate from stalemate.",
            IsCheckpoint: false,
            Lessons: [
                new(
                    Id: "ch2_l1",
                    ChapterId: "ch_2",
                    TitleAr: "إعطاء الكش",
                    TitleEn: "Delivering Check",
                    XpReward: 25,
                    Steps: [
                        new("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", "الكش يعني تهديد ملك الخصم مباشرة. انقل الرخ إلى الصف الثامن لإعطاء كش حاسم!", "A check is a direct attack on the enemy king. Slide your rook to the 8th rank to deliver check!", ["a1a8"], ["a8"], []),
                        new("5k2/4pp2/8/8/8/8/3B4/4K3 w - - 0 1", "هاجم الملك الأسود على وتر h6-f8 بنقلة الفيل إلى h6.", "Attack the black king along the h6-f8 diagonal by moving your bishop to h6.", ["d2h6"], ["h6", "f8"], []),
                    ]),
                new(
                    Id: "ch2_l2",
                    ChapterId: "ch_2",
                    TitleAr: "طرق الهروب الثلاث (أسر - حجب - هروب)",
                    TitleEn: "Three Ways to Escape Check",
                    XpReward: 25,
                    Steps: [
                        new("4k3/8/8/8/4r3/8/2B5/4K3 w - - 0 1", "عندما تتعرض للكش لديك ٣ خيارات: الأسر أو الحجب أو تحريك الملك. التقط الرخ المهاجم بالفيل على e4!", "When in check, you have 3 defenses: Capture, Block, or Move. Capture the attacking rook on e4 with your bishop!", ["c2e4"], ["e4"], []),
                        new("4r2k/8/8/8/2B5/8/3P1P2/3RKB2 w - - 0 1", "الملك محاصر ولا يمكنه الحركة؛ احجب الكش بوضع الفيل في طريق الرخ على e2.", "Your king has no flight squares! Block the check by interposing your bishop on e2.", ["c4e2"], ["e2"], []),
                        new("4k3/8/8/8/8/5n1b/3PPP2/4K3 w - - 0 1", "لا يمكن حجب كش الحصان ولا أسره هنا، والخانة f1 مراقبة بالفيل؛ اهرب بالملك إلى d1.", "A knight check cannot be blocked, and f1 is covered by the bishop. Move your king to safety on d1!", ["e1d1"], ["d1"], []),
                    ]),
                new(
                    Id: "ch2_l3",
                    ChapterId: "ch_2",
                    TitleAr: "كش مات مقابل التعادل (Stalemate)",
                    TitleEn: "Checkmate vs Stalemate",
                    XpReward: 25,
                    Steps: [
                        new("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", "كش مات تعني أن الملك تحت الكش ولا توجد أي نقلة قانونية للنجاة. نفّذ مات الصف الخلفي!", "Checkmate means the king is in check with zero legal escapes. Deliver back-rank checkmate!", ["a1a8"], [], []),
                        new("7k/3p4/6K1/2Q5/8/8/8/8 w - - 0 1", "انتبه! وضع الوزير على f7 يعطي تعادلاً (Stalemate) بلا كش. اختر Qf8# لتحقيق كش مات النظيف!", "Careful! Moving to f7 would cause stalemate. Play Qf8# for a clean checkmate!", ["c5f8"], ["f8"], []),
                    ]),
            ]),
        new(
            Id: "ch_3",
            Order: 3,
            Track: CourseTrack.Foundations,
            TitleAr: "القواعد الخاصة: التبييت والتجاوز والترقية",
            TitleEn: "Special Rules: Castling, En Passant & Promotion",
            SubtitleAr: "أتقن النقلات الخاصة التي تصنع الفارق في كل مباراة.",
            SubtitleEn: "Master the special chess rules that decide real games.",
            IsCheckpoint: false,
            Lessons: [
                new(
                    Id: "ch3_l1",
                    ChapterId: "ch_3",
                    TitleAr: "التبييت القصير والطويل",
                    TitleEn: "Kingside & Queenside Castling",
                    XpReward: 25,
                    Steps: [
                        new("r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 0 1", "التبييت يحمي الملك وينشّط الرخ في نقلة واحدة. بيّت تبييتاً قصيراً بنقل الملك إلى g1!", "Castling protects your king and activates a rook in one move. Castle kingside by moving your king to g1!", ["e1g1"], ["g1"], []),
                        new("r3kbnr/pppqpppp/2n5/3p4/3P4/2N1B3/PPPQPPPP/R3KBNR w KQkq - 0 1", "يمكنك أيضاً التبييت الطويل نحو جناح الوزير لوضع الرخ على العمود d. انقل الملك إلى c1!", "You can also castle queenside to bring your rook straight to the d-file. Move your king to c1!", ["e1c1"], ["c1"], []),
                    ]),
                new(
                    Id: "ch3_l2",
                    ChapterId: "ch_3",
                    TitleAr: "الأخذ بالتجاوز (En Passant)",
                    TitleEn: "En Passant Capture",
                    XpReward: 25,
                    Steps: [
                        new("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1", "قفز بيدق الأسود للتو مربعين من d7 إلى d5 بجانب بيدقك. التقطه بالتجاوز على المربع d6!", "Black just pushed the d-pawn two squares past your pawn. Capture it en passant on d6!", ["e5d6"], ["d6"], []),
                        new("4k3/8/8/8/1Pp5/8/8/4K3 b - b3 0 1", "الآن دورك بالأسود! قفز بيدق الأبيض إلى b4، فالتقطه فوراً بالتجاوز على b3.", "Now it is your turn as Black! White just jumped to b4 — capture en passant on b3 immediately.", ["c4b3"], ["b3"], []),
                    ]),
                new(
                    Id: "ch3_l3",
                    ChapterId: "ch_3",
                    TitleAr: "ترقية البيدق والترقية لحصان",
                    TitleEn: "Pawn Promotion & Underpromotion",
                    XpReward: 25,
                    Steps: [
                        new("6k1/4P1p1/6K1/8/8/8/8/8 w - - 0 1", "عندما يصل البيدق للصف الأخير يترقّى لأي قطعة عدا الملك. رقِّ البيدق إلى وزير لتنفيذ كش مات!", "When a pawn reaches the last rank, it promotes! Promote to a Queen for immediate checkmate.", ["e7e8q"], ["e8"], []),
                        new("8/3P4/2k1q3/8/8/8/8/6K1 w - - 0 1", "أحياناً الترقية لحصان أفضل من الوزير! رقِّ البيدق إلى حصان على d8 لصنع شوكة ملكية على الملك والوزير!", "Sometimes underpromoting to a Knight is strongest! Promote to a Knight on d8 to fork the king and queen!", ["d7d8n"], ["d8", "c6", "e6"], []),
                    ]),
            ]),
        new(
            Id: "ch_4",
            Order: 4,
            Track: CourseTrack.Foundations,
            TitleAr: "نقطة التفتيش ١: إتقان القواعد",
            TitleEn: "Checkpoint 1: Rules Mastery",
            SubtitleAr: "اختبر إتقانك لحركة القطع والكش والقواعد الخاصة.",
            SubtitleEn: "Prove your mastery of piece movement, checks, and special rules.",
            IsCheckpoint: true,
            Lessons: [
                new(
                    Id: "ch4_l1",
                    ChapterId: "ch_4",
                    TitleAr: "اختبار الأسر والكش",
                    TitleEn: "Capture & Check Quiz",
                    XpReward: 60,
                    Steps: [
                        new("4k3/8/3q4/8/2N5/8/8/4K3 w - - 0 1", "الوزير الأسود على d6 دون حماية. التقطه بالحصان!", "The black queen on d6 is undefended. Capture it with your knight!", ["c4d6"], [], []),
                        new("6k1/5ppp/8/8/8/8/4R3/6K1 w - - 0 1", "الصف الخلفي للأسود مفتوح تماماً. نفّذ كش مات في نقلة واحدة!", "Black's back rank is wide open. Deliver checkmate in one move!", ["e2e8"], [], []),
                    ]),
                new(
                    Id: "ch4_l2",
                    ChapterId: "ch_4",
                    TitleAr: "اختبار القواعد الخاصة",
                    TitleEn: "Special Rules Quiz",
                    XpReward: 60,
                    Steps: [
                        new("4k3/8/8/2Pp4/8/8/8/4K3 w - d6 0 1", "نفّذ الأخذ بالتجاوز لإزالة البيدق الأسود الذي تحرك إلى d5.", "Use the en passant rule to capture the pawn that just moved to d5.", ["c5d6"], [], []),
                        new("r1bqk2r/pppp1ppp/2n2n2/2b1p3/4P3/2N2N2/PPPPBPPP/R1BQK2R w KQkq - 0 1", "أكملت انتشار قطعك؛ حصّن ملكك الآن بالتبييت القصير.", "Your pieces are developed — tuck your king into safety with kingside castling.", ["e1g1"], [], []),
                    ]),
                new(
                    Id: "ch4_l3",
                    ChapterId: "ch_4",
                    TitleAr: "اختبار الهروب والترقية",
                    TitleEn: "Escape & Promote",
                    XpReward: 80,
                    Steps: [
                        new("4k3/8/8/8/4B3/3r4/8/3K4 w - - 0 1", "أنت تحت الكش من الرخ الأسود. اختر أفضل رد لربح الرخ فوراً!", "You are in check from the black rook. Find the best response to win the rook immediately!", ["e4d3"], [], []),
                        new("5k2/3P4/5K2/8/8/8/8/8 w - - 0 1", "بيدقك على وشك الترقية؛ اختم نقطة التفتيش الأولى بترقية قاتلة!", "Your pawn is ready to crown — finish Checkpoint 1 with a mating promotion!", ["d7d8q"], [], []),
                    ]),
            ]),
        new(
            Id: "ch_5",
            Order: 5,
            Track: CourseTrack.Tactics,
            TitleAr: "الشوكة والهجوم المزدوج",
            TitleEn: "Forks & Double Attacks",
            SubtitleAr: "هاجم قطعتين في آن واحد لتحقيق مكسب مادي حتمي.",
            SubtitleEn: "Attack two targets at once to win material by force.",
            IsCheckpoint: false,
            Lessons: [
                new(
                    Id: "ch5_l1",
                    ChapterId: "ch_5",
                    TitleAr: "شوكة الحصان الملكية",
                    TitleEn: "The Knight Fork",
                    XpReward: 30,
                    Steps: [
                        new("q3k3/8/8/3N4/8/8/8/4K3 w - - 0 1", "اصنع شوكة ملكية بالحصان تهاجم الملك والوزير معاً ثم التقط الوزير!", "Execute a royal knight fork attacking both the king and queen, then capture the queen!", ["d5c7", "e8d7", "c7a8"], ["c7"], []),
                        new("1r3k2/8/8/2N5/8/8/8/4K3 w - - 0 1", "اقفز بالحصان لمهاجمة الملك والرخ في وقت واحد ثم اربح الرخ.", "Jump with the knight to fork the king and rook simultaneously, then win the rook.", ["c5d7", "f8e7", "d7b8"], ["d7"], []),
                    ]),
                new(
                    Id: "ch5_l2",
                    ChapterId: "ch_5",
                    TitleAr: "شوكة البيدق والوزير",
                    TitleEn: "Pawn & Queen Forks",
                    XpReward: 30,
                    Steps: [
                        new("4k3/8/8/2b1n3/8/3P4/8/4K3 w - - 0 1", "حتى البيدق البسيط يصنع شوكة مدمّرة! ادفع البيدق إلى d4 لمهاجمة الفيل والحصان معاً.", "Even a humble pawn can deliver a crushing fork! Push to d4 to attack both minor pieces.", ["d3d4"], ["d4", "c5", "e5"], []),
                        new("4k3/8/8/8/r7/8/1Q6/4K3 w - - 0 1", "أعطِ كشاً بالوزير على b5 لمهاجمة الملك والرخ البعيد على a4، ثم التقط الرخ!", "Check with your queen on b5 to fork the king and the distant rook on a4, then win the rook!", ["b2b5", "e8d8", "b5a4"], ["b5"], []),
                    ]),
                new(
                    Id: "ch5_l3",
                    ChapterId: "ch_5",
                    TitleAr: "شوكة الفيل والملك",
                    TitleEn: "Bishop & King Forks",
                    XpReward: 30,
                    Steps: [
                        new("4k3/1r3r2/8/8/8/1B6/8/4K3 w - - 0 1", "ضع الفيل على المربع المركزي d5 لصنع شوكة على الرخّين معاً!", "Place your bishop on the central d5 square to fork both black rooks at once!", ["b3d5"], ["d5", "b7", "f7"], []),
                        new("7k/8/8/2n1b3/3K4/8/8/8 w - - 0 1", "في النهايات يصبح الملك قطعة مهاجمة! تقدّم بالملك إلى d5 لصنع شوكة على الحصان والفيل.", "In the endgame, the king becomes an attacker! Step to d5 to fork the knight and bishop.", ["d4d5"], ["d5"], []),
                    ]),
            ]),
        new(
            Id: "ch_6",
            Order: 6,
            Track: CourseTrack.Tactics,
            TitleAr: "التثبيت والسيخ",
            TitleEn: "Pins & Skewers",
            SubtitleAr: "شلّ حركة قطع الخصم أو اخترقها للحصول على القطعة الخلفية.",
            SubtitleEn: "Immobilize enemy defenders with pins or skewer through high-value pieces.",
            IsCheckpoint: false,
            Lessons: [
                new(
                    Id: "ch6_l1",
                    ChapterId: "ch_6",
                    TitleAr: "التثبيت المطلق",
                    TitleEn: "The Absolute Pin",
                    XpReward: 30,
                    Steps: [
                        new("4k3/8/4n3/8/8/8/3R4/4K3 w - - 0 1", "ثبّت الحصان على e6 أمام ملكه باستخدام الرخ ثم التقطه عندما يبتعد الملك.", "Pin the knight on e6 to the black king with your rook, then win it!", ["d2e2", "e8f7", "e2e6"], ["e2", "e6", "e8"], []),
                        new("4k3/8/4n3/8/8/8/8/3R2K1 w - - 0 1", "احتل العمود المفتوح e بالرخ لتثبيت الحصان أمام الملك بشكل كامل.", "Seize the open e-file with your rook to place the knight in an absolute pin.", ["d1e1"], ["e1"], []),
                    ]),
                new(
                    Id: "ch6_l2",
                    ChapterId: "ch_6",
                    TitleAr: "مهاجمة القطعة المثبتة",
                    TitleEn: "Attacking the Pinned Piece",
                    XpReward: 30,
                    Steps: [
                        new("4k3/8/4n3/8/3P4/8/8/4R1K1 w - - 0 1", "الحصان مثبت على العمود e ولا يستطيع الهروب. هاجمه بالبيدق (أقل القطع قيمة)!", "The knight is pinned on the e-file and cannot move. Pressure it with your pawn!", ["d4d5"], ["d5", "e6"], []),
                        new("3k4/8/3r4/8/4P3/8/8/3RK3 w - - 0 1", "الرخ الأسود على d6 مثبت أمام الملك؛ ادفع البيدق إلى e5 لربحه!", "Black's rook on d6 is pinned to the king; push e5 to attack and win it!", ["e4e5"], ["e5", "d6"], []),
                    ]),
                new(
                    Id: "ch6_l3",
                    ChapterId: "ch_6",
                    TitleAr: "السيخ (Skewer)",
                    TitleEn: "The Skewer",
                    XpReward: 30,
                    Steps: [
                        new("8/7q/6k1/8/8/8/4B3/4K3 w - - 0 1", "السيخ عكس التثبيت: هاجم الملك أولاً ليضطر للابتعاد وكشف الوزير خلفه!", "A skewer attacks a high-value piece first so it must move, exposing the piece behind it. Check on d3 and win the queen!", ["e2d3", "g6f6", "d3h7"], ["d3", "h7"], []),
                        new("4k2q/8/8/8/8/8/8/R5K1 w - - 0 1", "أعطِ كشاً بالرخ على الصف الثامن لصنع سيخ على الملك والوزير، ثم التقط الوزير!", "Deliver check on the 8th rank to skewer the king and queen, then capture the queen!", ["a1a8", "e8e7", "a8h8"], ["a8", "h8"], []),
                    ]),
            ]),
        new(
            Id: "ch_7",
            Order: 7,
            Track: CourseTrack.Tactics,
            TitleAr: "الهجوم المكشوف والصف الخلفي",
            TitleEn: "Discovered Attacks & Back Rank",
            SubtitleAr: "افتح خط الهجوم بتحريك قطعة أمامية واستثمر ضعف الصف الأخير.",
            SubtitleEn: "Unleash hidden lines with discovered checks and punish weak back ranks.",
            IsCheckpoint: false,
            Lessons: [
                new(
                    Id: "ch7_l1",
                    ChapterId: "ch_7",
                    TitleAr: "الكش المكشوف والكش المزدوج",
                    TitleEn: "Discovered & Double Check",
                    XpReward: 35,
                    Steps: [
                        new("4k3/8/8/q3N3/8/8/8/4R1K1 w - - 0 1", "انقل الحصان إلى c6 لفتح كش الرخ على الملك ومهاجمة الوزير على a5 في وقت واحد!", "Move your knight to c6 to unleash a discovered check from your rook while attacking the queen on a5!", ["e5c6", "e8f7", "c6a5"], ["c6", "a5"], []),
                        new("r3k3/8/4N3/8/8/8/8/4R1K1 w - - 0 1", "الكش المزدوج يجبر الملك على الحركة دون أي فرصة لحجب الكش! نفّذ Nc7++ ثم التقط الرخ.", "A double check forces the king to move — no block is possible! Play Nc7++ and capture the rook.", ["e6c7", "e8d8", "c7a8"], ["c7", "a8"], []),
                    ]),
                new(
                    Id: "ch7_l2",
                    ChapterId: "ch_7",
                    TitleAr: "إبعاد المدافع عن الصف الخلفي",
                    TitleEn: "Back-Rank Deflection",
                    XpReward: 35,
                    Steps: [
                        new("6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1", "عندما تنحصر البيادق أمام الملك يصبح الصف الخلفي نقطة ضعف قاتلة. نفّذ كش مات!", "When pawns trap the king on the back rank, a rook invasion is fatal. Deliver checkmate!", ["d1d8"], [], []),
                        new("3r2k1/5ppp/8/3q4/8/1Q6/5PPP/4R1K1 w - - 0 1", "الرخ الأسود يحرس الصف الخلفي لكنه مشغول بحماية وزيره؛ التقط الوزير على d5 ثم نفّذ Re8#!", "The black rook defends the back rank and the queen at the same time! Capture on d5, then mate on e8!", ["b3d5", "d8d5", "e1e8"], ["d5", "e8"], []),
                    ]),
                new(
                    Id: "ch7_l3",
                    ChapterId: "ch_7",
                    TitleAr: "فتح منفذ للملك (Luft)",
                    TitleEn: "Creating Luft (Escape Square)",
                    XpReward: 35,
                    Steps: [
                        new("6k1/4Rpp1/7p/8/8/5PN1/1r4PP/6K1 w - - 0 1", "يهدد الأسود بكش مات على b1! افتح منفذاً لملكك بدفع البيدق h3 لتأمين الهروب.", "Black threatens Rb1+ back-rank mate! Create luft for your king by pushing h3.", ["h2h3"], ["h3", "h2"], []),
                        new("6k1/5ppp/8/8/8/8/1Q3PPP/6K1 w - - 0 1", "بالمقابل، عاقب غياب المنفذ عند الخصم بكش مات فوري بالوزير على b8!", "Now punish the opponent's lack of luft with an immediate queen mate on b8!", ["b2b8"], [], []),
                    ]),
            ]),
        new(
            Id: "ch_8",
            Order: 8,
            Track: CourseTrack.Tactics,
            TitleAr: "نقطة التفتيش ٢: التكتيك والانتصار",
            TitleEn: "Checkpoint 2: First Wins & Tactics",
            SubtitleAr: "طبّق الشوكة والتثبيت والكش المكشوف لاجتياز اختبار التكتيك.",
            SubtitleEn: "Combine forks, pins, and discovered attacks to pass Checkpoint 2.",
            IsCheckpoint: true,
            Lessons: [
                new(
                    Id: "ch8_l1",
                    ChapterId: "ch_8",
                    TitleAr: "ماتات تكتيكية",
                    TitleEn: "Tactical Checkmates",
                    XpReward: 70,
                    Steps: [
                        new("5r1k/6pp/8/8/3Q4/2B5/5PPP/6K1 w - - 0 1", "الوزير والفيل يشكلان بطارية قاتلة على الوتر الطويل. نفّذ كش مات على g7!", "Your queen and bishop form a deadly battery on the long diagonal. Mate on g7!", ["d4g7"], [], []),
                        new("4r1k1/3q1ppp/8/1Q6/8/7P/5PP1/4R1K1 w - - 0 1", "استغل تفوّقك على العمود e؛ ضحِّ بالرخ على e8 ثم اختم بالمات بالوزير!", "Exploit your control of the e-file: sacrifice the rook on e8 and finish with your queen!", ["e1e8", "d7e8", "b5e8"], [], []),
                    ]),
                new(
                    Id: "ch8_l2",
                    ChapterId: "ch_8",
                    TitleAr: "تحدي الشوكة والتثبيت",
                    TitleEn: "Forks & Pins Challenge",
                    XpReward: 70,
                    Steps: [
                        new("8/1q3k2/8/8/2N5/8/8/4K3 w - - 0 1", "اعثر على نقلة الحصان التي تهاجم الملك والوزير معاً ثم التقط الوزير.", "Find the knight jump that forks king and queen, then win the queen.", ["c4d6", "f7f6", "d6b7"], [], []),
                        new("4k3/4n3/8/5P2/8/8/4R3/4K3 w - - 0 1", "الحصان مثبت أمام ملكه. هاجمه بالبيدق بدلاً من التبادل المتعجل!", "The knight is pinned to its king. Attack it with your pawn rather than trading prematurely!", ["f5f6"], [], []),
                    ]),
                new(
                    Id: "ch8_l3",
                    ChapterId: "ch_8",
                    TitleAr: "تحدي الهجوم المكشوف",
                    TitleEn: "Discovered Attack Challenge",
                    XpReward: 80,
                    Steps: [
                        new("4k3/8/8/r3B3/8/8/8/4R1K1 w - - 0 1", "أعطِ كشاً مكشوفاً بالفيل يهاجم الرخ الأسود على a5، ثم اربح الرخ!", "Unleash a discovered check with your bishop that simultaneously attacks the rook on a5!", ["e5c7", "e8f7", "c7a5"], [], []),
                        new("7k/8/5N2/8/8/8/6R1/6K1 w - - 0 1", "نسّق بين الحصان والرخ لتنفيذ «المات العربي» الكلاسيكي!", "Coordinate your knight and rook to deliver the classic Arabian Checkmate!", ["g2g8"], [], []),
                    ]),
            ]),
        new(
            Id: "ch_9",
            Order: 9,
            Track: CourseTrack.StrategyEndgames,
            TitleAr: "السيطرة على الوسط والانتشار",
            TitleEn: "Center & Development",
            SubtitleAr: "ابنِ افتتاحاً متيناً بالسيطرة على الوسط وتطوير القطع وأمان الملك.",
            SubtitleEn: "Build a strong opening with central control, fast development, and king safety.",
            IsCheckpoint: false,
            Lessons: [
                new(
                    Id: "ch9_l1",
                    ChapterId: "ch_9",
                    TitleAr: "السيطرة على الوسط",
                    TitleEn: "Controlling the Center",
                    XpReward: 35,
                    Steps: [
                        new("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", "تبدأ الخطة السليمة بالسيطرة على مربعات الوسط (e4, d4, e5, d5). افتح المباراة بنقلة e4!", "A sound opening starts by claiming central space (e4, d4, e5, d5). Open with 1. e4!", ["e2e4"], ["e4", "d5", "f5"], []),
                        new("r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3", "نازع الأسود على الوسط وافتح خطوط فيلتك بدفع البيدق إلى d4!", "Challenge the center immediately and open diagonals for your pieces by pushing d4!", ["d2d4"], ["d4", "e5"], []),
                    ]),
                new(
                    Id: "ch9_l2",
                    ChapterId: "ch_9",
                    TitleAr: "الانتشار السريع للقطع الخفيفة",
                    TitleEn: "Rapid Minor-Piece Development",
                    XpReward: 35,
                    Steps: [
                        new("rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2", "انشر الحصان نحو الوسط مبكراً! العب Nf3 لتهديد البيدق e5 والتمهيد للتبييت.", "Develop knights toward the center early! Play Nf3 to attack e5 and prepare castling.", ["g1f3"], ["f3", "e5"], []),
                        new("r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3", "طوّر الفيل إلى c4 لتصويب النظر نحو نقطة f7 الضعيفة في معسكر الأسود.", "Develop your bishop to c4, eyeing Black's vulnerable f7 square.", ["f1c4"], ["c4", "f7"], []),
                    ]),
                new(
                    Id: "ch9_l3",
                    ChapterId: "ch_9",
                    TitleAr: "أمان الملك وربط الرخاخ",
                    TitleEn: "King Safety & Connecting Rooks",
                    XpReward: 35,
                    Steps: [
                        new("r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/3P1N2/PPP2PPP/RNBQK2R w KQkq - 0 5", "لا تترك ملكك في الوسط طويلاً؛ بيّت تبييتاً قصيراً الآن!", "Never leave your king in the center too long — castle kingside now!", ["e1g1"], ["g1"], []),
                        new("r2q1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 7", "أكمل الانتشار بتثبيت الحصان على f6 بواسطة Bg5؛ هذه النقلة تربط أيضاً بين رخّيك في الصف الأول.", "Complete development by pinning the f6 knight with Bg5 — this also connects your rooks!", ["c1g5"], ["g5", "f6"], []),
                    ]),
            ]),
        new(
            Id: "ch_10",
            Order: 10,
            Track: CourseTrack.StrategyEndgames,
            TitleAr: "نقطة التفتيش ٣: المعاقل والأعمدة المفتوحة",
            TitleEn: "Checkpoint 3: Outposts & Open Files",
            SubtitleAr: "استغل المربعات الضعيفة والأعمدة المفتوحة لبناء تفوّق موضعي حاسم.",
            SubtitleEn: "Dominate outposts, open files, and pawn breaks for positional mastery.",
            IsCheckpoint: true,
            Lessons: [
                new(
                    Id: "ch10_l1",
                    ChapterId: "ch_10",
                    TitleAr: "معاقل الحصان (Outposts)",
                    TitleEn: "Knight Outposts",
                    XpReward: 80,
                    Steps: [
                        new("r2q1rk1/pp1nbppp/3p4/2p1p3/4P3/2N1BP2/PPP1B1PP/R2Q1RK1 w - - 0 1", "ترك الأسود فجوة دائمة على d5 لا يمكن لأي بيدق طردك منها. ازرع حصانك في هذا المعقل القوي!", "Black created a permanent hole on d5 that no pawn can ever attack. Plant your knight on the d5 outpost!", ["c3d5"], ["d5"], []),
                        new("r2q1rk1/pp2bppp/3p1n2/2p1p1B1/4P3/2N2N2/PPP1BPPP/R2Q1RK1 w - - 0 1", "قبل احتلال d5، تخلّص من الحصان الأسود على f6 الذي يراقبه!", "Before occupying d5, eliminate the f6 knight that guards that outpost!", ["g5f6"], ["f6", "d5"], []),
                    ]),
                new(
                    Id: "ch10_l2",
                    ChapterId: "ch_10",
                    TitleAr: "الأعمدة المفتوحة والصف السابع",
                    TitleEn: "Open Files & 7th Rank",
                    XpReward: 80,
                    Steps: [
                        new("r4rk1/pp3ppp/2p5/8/8/2P5/PPQ2PPP/R5K1 w - - 0 1", "العمود d مفتوح تماماً من البيادق. احتلّه فوراً بالرخ على d1!", "The d-file is completely open of pawns. Seize it immediately with Rd1!", ["a1d1"], ["d1"], []),
                        new("r4rk1/pp3ppp/2p5/8/8/2P5/PP3PPP/3R2K1 w - - 0 1", "اقتحم الصف السابع بالرخ إلى d7 لمهاجمة بيادق الأسود وشلّ قطعه!", "Invade the 7th rank with Rd7 to pressure Black's pawns and tie down their pieces!", ["d1d7"], ["d7", "b7", "f7"], []),
                    ]),
                new(
                    Id: "ch10_l3",
                    ChapterId: "ch_10",
                    TitleAr: "كسر البيادق وتنشيط الفيل",
                    TitleEn: "Pawn Breaks & Active Pieces",
                    XpReward: 90,
                    Steps: [
                        new("r1bq1rk1/pp1nbppp/3p4/2p1p3/4P3/2P2N2/PP1PBPPP/R1BQ1RK1 w - - 0 1", "حارب مساحة الوسط بالضربة البيدقية المحضّرة d4!", "Strike at Black's central structure with the prepared d4 pawn break!", ["d2d4"], ["d4"], []),
                        new("r2q1rk1/pp3ppp/2p5/3p4/3P4/1P6/P4PPP/2B1R1K1 w - - 0 1", "الفيل على c1 خامد؛ نشّطه على الوتر المفتوح a3-f8 لمهاجمة الرخ ومنع تنفّس الأسود!", "Your bishop on c1 is passive — activate it on a3 to target the f8 rook along the open diagonal!", ["c1a3"], ["a3", "f8"], []),
                    ]),
            ]),
        new(
            Id: "ch_11",
            Order: 11,
            Track: CourseTrack.StrategyEndgames,
            TitleAr: "أساسيات النهايات",
            TitleEn: "Essential Endgames",
            SubtitleAr: "أتقن تقنيات الملك والبيدق وعزل الملك بالرخ والماتات الأساسية.",
            SubtitleEn: "Learn king opposition, rook cutoffs, and fundamental mating patterns.",
            IsCheckpoint: false,
            Lessons: [
                new(
                    Id: "ch11_l1",
                    ChapterId: "ch_11",
                    TitleAr: "نشاط الملك والتقابل",
                    TitleEn: "King Activity & Opposition",
                    XpReward: 40,
                    Steps: [
                        new("4k3/8/8/3K4/3P4/8/8/8 w - - 0 1", "تقابل الملكين أمام البيدق مفتاح الفوز! ادخل إلى e6 لانتزاع التقابل المباشر.", "Direct opposition in front of your pawn wins the game! Step to e6 to seize the opposition.", ["d5e6"], ["e6", "e8"], []),
                        new("3k4/8/3K4/4P3/8/8/8/8 w - - 0 1", "الملك متمركز أمام البيدق بالفعل؛ ادفع البيدق خطوة بخطوة نحو الترقية!", "Your king already leads the pawn. Advance the pawn steadily toward promotion!", ["e5e6", "d8e8", "e6e7"], ["e7"], []),
                    ]),
                new(
                    Id: "ch11_l2",
                    ChapterId: "ch_11",
                    TitleAr: "عزل الملك بالرخ",
                    TitleEn: "Rook Cutoffs & Positioning",
                    XpReward: 40,
                    Steps: [
                        new("8/8/8/4k3/1P6/8/R7/4K3 w - - 0 1", "لا تتسرع بالكش على e2؛ اعزل الملك الأسود عن بيدقك على عمود d باستخدام Rd2!", "Avoid giving a useless check on e2 — cut off the black king from your pawn with Rd2!", ["a2d2"], ["d2"], []),
                        new("1r2k3/8/8/8/1P6/8/8/3RK3 w - - 0 1", "القاعدة الذهبية في نهايات الرخاخ: ضع رخّك خلف البيدق السالك! العب Rb1.", "Golden rule of rook endgames: place your rook behind the passed pawn! Play Rb1.", ["d1b1"], ["b1", "b4"], []),
                    ]),
                new(
                    Id: "ch11_l3",
                    ChapterId: "ch_11",
                    TitleAr: "الماتات الأساسية بالوزير والرخ",
                    TitleEn: "Queen & Rook Basic Mates",
                    XpReward: 40,
                    Steps: [
                        new("7k/7p/5K2/8/8/8/4Q3/8 w - - 0 1", "الملك الأبيض يساند الوزير من مسافة مثالية؛ نفّذ كش مات بالوزير على الصف الثامن!", "Your king supports the 8th rank cleanly. Deliver checkmate with your queen!", ["e2e8"], [], []),
                        new("4k3/8/4K3/8/8/8/R7/8 w - - 0 1", "حصلت على التقابل مع الملك على الحافة؛ اختم بمات الرخ والملك!", "With direct opposition against a king on the edge, deliver rook checkmate!", ["a2a8"], [], []),
                    ]),
            ]),
        new(
            Id: "ch_12",
            Order: 12,
            Track: CourseTrack.StrategyEndgames,
            TitleAr: "نقطة التفتيش ٤: التخرج والإتقان الكامل",
            TitleEn: "Checkpoint 4: Master Graduation",
            SubtitleAr: "الاختبار الختامي: تقنيات النهايات الدقيقة والتركيبات القاتلة.",
            SubtitleEn: "Final mastery exam: precision endgames and full-board checkmate combinations.",
            IsCheckpoint: true,
            Lessons: [
                new(
                    Id: "ch12_l1",
                    ChapterId: "ch_12",
                    TitleAr: "دقة النهايات (لوسينا والاختراق)",
                    TitleEn: "Endgame Precision",
                    XpReward: 90,
                    Steps: [
                        new("1K1k4/1P6/8/8/8/8/r7/4R3 w - - 0 1", "وضعية لوسينا: أبعد الملك الأسود بكش Rd1+ ثم ارفع رخّك للصف الرابع لبناء الجسر!", "Lucena Position: check the black king away with Rd1+, then lift your rook to the 4th rank to build the bridge!", ["e1d1", "d8e7", "d1d4"], [], []),
                        new("8/5ppp/2k5/5PPP/8/3K4/8/8 w - - 0 1", "نفّذ اختراق البيادق الكلاسيكي بتضحية g6 لفتح طريق الترقية!", "Execute the classic 3-vs-3 pawn breakthrough with g6! to force a passed pawn.", ["g5g6"], [], []),
                    ]),
                new(
                    Id: "ch12_l2",
                    ChapterId: "ch_12",
                    TitleAr: "التركيبات الهجومية الكلاسيكية",
                    TitleEn: "Classic Attacking Combinations",
                    XpReward: 90,
                    Steps: [
                        new("r1bq1rk1/pp1n1ppp/2n1p3/3p4/3P4/2NBPN2/PP3PPP/R1BQ1RK1 w - - 0 1", "تضحية الهدية اليونانية! ضحِّ بالفيل على h7 ثم اقفز بالحصان إلى g5 بكش!", "The Greek Gift Sacrifice! Sacrifice your bishop on h7, then leap with Ng5+!", ["d3h7", "g8h7", "f3g5"], [], []),
                        new("2kr4/p2n1ppp/2p5/8/5B2/2P5/PP2BPPP/R3K2R w - - 0 1", "نفّذ «مات بودن» الخاطف بتقاطع الفيلين عبر وترَي a6-c8 وf4-b8!", "Deliver Boden's Checkmate with criss-crossing bishops along a6-c8 and f4-b8!", ["e2a6"], [], []),
                    ]),
                new(
                    Id: "ch12_l3",
                    ChapterId: "ch_12",
                    TitleAr: "الاختبار النهائي — مات في نقلتين",
                    TitleEn: "Grand Finale — Mate in 2",
                    XpReward: 100,
                    Steps: [
                        new("4rqk1/5p1p/6p1/8/3Q4/8/5PPP/4R1K1 w - - 0 1", "ضحِّ بالرخ على e8 لفتح الوتر الطويل أمام الوزير واختم بالمات في الزاوية h8!", "Sacrifice your rook on e8 to clear the long diagonal and mate with Qh8#!", ["e1e8", "f8e8", "d4h8"], [], []),
                        new("5r1k/6pp/7N/8/8/1Q6/8/6K1 w - - 0 1", "الخطوة الأخيرة للتخرج: نفّذ «المات المختنق» بتضحية الوزير على g8 ثم Nf7#!", "Final step to graduation: deliver the Smothered Mate with Qg8+ followed by Nf7#!", ["b3g8", "f8g8", "h6f7"], [], []),
                    ]),
            ]),
        new(
            Id: "ch_13",
            Order: 13,
            Track: CourseTrack.StrategyEndgames,
            TitleAr: "تقنيات البيادق والنهايات الحرجة",
            TitleEn: "Pawn Endgames & Breakthroughs",
            SubtitleAr: "أتقن قاعدة المربع، البيدق السالك الخارجي، والاختراق التكتيكي في نهايات البيادق.",
            SubtitleEn: "Master the Rule of the Square, outside passed pawns, and decisive breakthroughs.",
            IsCheckpoint: false,
            Lessons: [
                new(
                    Id: "ch13_l1",
                    ChapterId: "ch_13",
                    TitleAr: "قاعدة المربع",
                    TitleEn: "The Rule of the Square",
                    XpReward: 65,
                    Steps: [
                        new("8/p7/8/8/8/6k1/8/5K2 w - - 0 1", "هل يلحق الملك الأبيض ببيدق a7؟ ارسم مربعاً من البيدق حتى الترقية — ادخل المربع فوراً بـ Ke2!", "Can White catch the a7 pawn? Draw the square mentally — step straight inside it with Ke2!", ["f1e2"], ["a7", "e2"], ["f1e2"]),
                    ]),
                new(
                    Id: "ch13_l2",
                    ChapterId: "ch_13",
                    TitleAr: "اختراق البيادق على الجناح",
                    TitleEn: "Flank Pawn Breakthrough",
                    XpReward: 70,
                    Steps: [
                        new("6k1/5ppp/8/5PPP/8/6K1/8/8 w - - 0 1", "3 مقابل 3! ابدأ بـ g6! ولو أخذ الأسود fxg6 فادفع h6 لتمرير بيدق لا يُوقف.", "3 vs 3 breakthrough! Strike with g6! — opening the path for an unstoppable passed pawn.", ["g5g6"], ["g6"], ["g5g6"]),
                    ]),
                new(
                    Id: "ch13_l3",
                    ChapterId: "ch_13",
                    TitleAr: "البيدق السالك البعيد (التشتيت)",
                    TitleEn: "Outside Passed Pawn Decoy",
                    XpReward: 75,
                    Steps: [
                        new("8/5pk1/6p1/P7/6P1/5K2/8/8 w - - 0 1", "البيدق البعيد a5 يشتّت ملك الأسود! ادفع a6 لإجباره على مطاردته وفتح جناح الملك.", "The outside a5 pawn is a decoy! Push a6 to pull Black's king away from the kingside.", ["a5a6"], ["a6"], ["a5a6"]),
                    ]),
            ]),
        new(
            Id: "ch_14",
            Order: 14,
            Track: CourseTrack.StrategyEndgames,
            TitleAr: "الأستاذية الكاملة — نقطة التفتيش الرابعة",
            TitleEn: "Mastery Exam — Checkpoint IV",
            SubtitleAr: "تحدي النهايات الكبرى: وضع فيليدور والدفاع بالرخ، تفوق الفيل ضد الحصان، ومات النهاية الحاسم.",
            SubtitleEn: "Grand Endgame Exam: Philidor defense, Bishop vs Knight dominance, and precision mates.",
            IsCheckpoint: true,
            Lessons: [
                new(
                    Id: "ch14_l1",
                    ChapterId: "ch_14",
                    TitleAr: "دفاع فيليدور في نهايات الرخ",
                    TitleEn: "Philidor Rook Defense",
                    XpReward: 85,
                    Steps: [
                        new("4k3/8/8/4P3/4K3/8/8/2R4r b - - 0 1", "لا تسمح للملك الأبيض بالتقدم نحو الصف السادس! احتل الصف السادس فوراً بـ Rh6 أو أمنع تقدمه.", "Stop White's king from crossing to the 6th rank! Slide your rook to h6 immediately.", ["h1h6"], ["h6"], ["h1h6"]),
                    ]),
                new(
                    Id: "ch14_l2",
                    ChapterId: "ch_14",
                    TitleAr: "سيطرة الفيل في الموقف المفتوح",
                    TitleEn: "Bishop Dominance in Open Ends",
                    XpReward: 85,
                    Steps: [
                        new("6k1/pp3ppp/8/8/4B3/1n6/PP3PPP/6K1 w - - 0 1", "الأجنحة مفتوحة والفيل يتفوّق على الحصان — انتزع بيدق b7 بحسم عبر Bxb7.", "Both flanks have pawns: unleash the long-range bishop with Bxb7!", ["e4b7"], ["b7"], ["e4b7"]),
                    ]),
                new(
                    Id: "ch14_l3",
                    ChapterId: "ch_14",
                    TitleAr: "مات النهاية بالرخ والملك",
                    TitleEn: "King & Rook Box Checkmate",
                    XpReward: 100,
                    Steps: [
                        new("6k1/8/6K1/8/8/8/8/R7 w - - 0 1", "الملكان متقابلان بالفعل (Opposition) على عمود g — وجّه ضربة الصف الثامن Ra8#!", "The kings stand in direct opposition — deliver back-rank mate with Ra8#!", ["a1a8"], ["g6", "g8", "a8"], ["a1a8"]),
                    ]),
            ]),
    ];

    public static IReadOnlyList<CourseLesson> AllLessons { get; } =
        Chapters.SelectMany(c => c.Lessons).ToArray();
}
