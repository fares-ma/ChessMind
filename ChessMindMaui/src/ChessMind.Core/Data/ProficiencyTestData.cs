namespace ChessMind.Core.Data;

public sealed record ProficiencyQuestion(
    string Id,
    int Order,
    int DifficultyElo,
    string TitleAr,
    string TitleEn,
    string PromptAr,
    string PromptEn,
    string Fen,
    string[] AcceptedBestUcis,
    string ConceptHintAr,
    string ConceptHintEn,
    string ExplanationAr,
    string ExplanationEn);

/// <summary>
/// 5-step calibrated placement test modeled after Lotus Chess's ProficiencyTest
/// to determine an immediate skill rating for players without a linked Chess.com/Lichess account.
/// </summary>
public static class ProficiencyTestData
{
    public static IReadOnlyList<ProficiencyQuestion> Questions { get; } =
    [
        new(
            Id: "prof_1_backrank",
            Order: 1,
            DifficultyElo: 650,
            TitleAr: "الاختبار 1/5 • كش مات الصف الأخير",
            TitleEn: "Test 1/5 • Back-Rank Checkmate",
            PromptAr: "الأبيض يلعب — اعثر على نقلة الحسم الفوري!",
            PromptEn: "White to move — find the immediate winning move!",
            Fen: "6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1",
            AcceptedBestUcis: ["a1a8"],
            ConceptHintAr: "ابحث عن كش على الصف الثامن بينما الملك محبوس ببيادقه.",
            ConceptHintEn: "Look for a check along the 8th rank while the king is boxed in by pawns.",
            ExplanationAr: "ممتاز! Ra8# كش مات الصف الأخير لأن بيادق الأسود تمنع الملك من الهروب.",
            ExplanationEn: "Sharp! Ra8# delivers an immediate back-rank checkmate."
        ),
        new(
            Id: "prof_2_fork",
            Order: 2,
            DifficultyElo: 880,
            TitleAr: "الاختبار 2/5 • شوكة الحصان المزدوجة",
            TitleEn: "Test 2/5 • Royal Knight Fork",
            PromptAr: "الأبيض يلعب — هاجم قطعتين ثمينتين بنقلة واحدة!",
            PromptEn: "White to move — attack two valuable targets in one move!",
            Fen: "r3k3/8/8/3N4/8/8/8/4K3 w - - 0 1",
            AcceptedBestUcis: ["d5c7"],
            ConceptHintAr: "مربع c7 يضرب الملك والرخ معاً بنفس القفزة.",
            ConceptHintEn: "The c7 square attacks both the King and the Rook at once.",
            ExplanationAr: "صحيح! Nc7+ شوكة ملكية مزدوجة تكسب الرخ في النقلة التالية.",
            ExplanationEn: "Correct! Nc7+ forks the King and the Rook cleanly."
        ),
        new(
            Id: "prof_3_hanging_capture",
            Order: 3,
            DifficultyElo: 1120,
            TitleAr: "الاختبار 3/5 • استغلال القطعة المعلقة",
            TitleEn: "Test 3/5 • Winning an Undefended Piece",
            PromptAr: "الأبيض يلعب — التقط الأفضلية الحاسمة بهجوم مزدوج على g4/d5!",
            PromptEn: "White to move — spot the double attack to win material cleanly!",
            Fen: "4k3/8/8/3b4/6r1/8/3Q4/4K3 w - - 0 1",
            AcceptedBestUcis: ["d2e2", "d2d5"],
            ConceptHintAr: "الفيل على d5 معلق والرخ على g4 أيضاً غير محمي — فكّر كيف تربط بينهما!",
            ConceptHintEn: "The Bishop on d5 is completely undefended and the Rook on g4 can also be pressured!",
            ExplanationAr: "رائع! الفيل على d5 أو الهجوم المزدوج عبر Qe2+ يمنحك قطعة كاملة مجاناً.",
            ExplanationEn: "Well spotted! Either capturing the undefended d5 Bishop or skewering via Qe2+ wins a full piece."
        ),
        new(
            Id: "prof_4_pin_tactic",
            Order: 4,
            DifficultyElo: 1380,
            TitleAr: "الاختبار 4/5 • استثمار التثبيت القاتل",
            TitleEn: "Test 4/5 • Exploiting an Absolute Pin",
            PromptAr: "الأبيض يلعب — ضاعف الضغط على القطعة المثبتة أمام الملك!",
            PromptEn: "White to move — pile pressure onto the pinned piece in front of the King!",
            Fen: "4k3/4n3/8/8/1B6/8/4R3/4K3 w - - 0 1",
            AcceptedBestUcis: ["b4e7", "e2e7"],
            ConceptHintAr: "الحصان على e7 مثبت بالرخ — يمكنك أخذه أو كسب تفوق حاسم.",
            ConceptHintEn: "The Knight on e7 is pinned by the Rook — strike immediately.",
            ExplanationAr: "ممتاز! Bxe7 يستثمر التثبيت مباشرة ويكسب قطعة صافية.",
            ExplanationEn: "Clean calculation! Bxe7 wins the pinned Knight immediately."
        ),
        new(
            Id: "prof_5_endgame_promote",
            Order: 5,
            DifficultyElo: 1620,
            TitleAr: "الاختبار 5/5 • تقنية المربعات المفتاحية في النهاية",
            TitleEn: "Test 5/5 • Endgame Key-Square Technique",
            PromptAr: "الأبيض يلعب — حذارِ من فخ التعادل (Stalemate)! حرّك الملك أولاً لضمان الترقية:",
            PromptEn: "White to move — avoid the stalemate trap and lead with your King to force promotion!",
            Fen: "4k3/8/4K3/4P3/8/8/8/8 w - - 0 1",
            AcceptedBestUcis: ["e6d6", "e6f6"],
            ConceptHintAr: "دفع البيدق مباشرة e6 قد ينتهي بتعادل! وجّه الملك جانب البيدق (d6 أو f6) للسيطرة على مربعات الترقية.",
            ConceptHintEn: "Pushing e6 immediately walks into a draw! Step your King to d6 or f6 to outflank the Black King.",
            ExplanationAr: "احترافي! Kd6 أو Kf6 يسيطر على مربعي الترقية d7/f7 ويجبر البيدق على الوصول لوزير.",
            ExplanationEn: "Masterful! Stepping to d6 or f6 controls the promotion corridor and forces a winning Queen."
        )
    ];

    public static int EstimateEloFromScore(int correctCount)
    {
        int clamped = Math.Clamp(correctCount, 0, Questions.Count);
        return clamped switch
        {
            0 => 550,
            1 => 750,
            2 => 950,
            3 => 1180,
            4 => 1420,
            _ => 1650
        };
    }
}
