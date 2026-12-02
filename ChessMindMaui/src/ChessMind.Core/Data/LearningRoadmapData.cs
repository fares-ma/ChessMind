namespace ChessMind.Core.Data;

public sealed record LearningStage(
    string Id,
    int Order,
    string TargetEloBand,
    string TitleAr,
    string TitleEn,
    string SubtitleAr,
    string SubtitleEn,
    string GoalsAr,
    string GoalsEn,
    string ActionKey);

/// <summary>
/// Structured 6-stage Zero-to-Mastery chess curriculum matching Fares Chess's guided coaching flow.
/// </summary>
public static class LearningRoadmapData
{
    public static IReadOnlyList<LearningStage> Stages { get; } =
    [
        new(
            Id: "roadmap_1_basics",
            Order: 1,
            TargetEloBand: "0 – 700 Elo",
            TitleAr: "المرحلة 1 • مبادئ البداية والسيطرة",
            TitleEn: "Stage 1 • Opening Principles & Control",
            SubtitleAr: "أسس اللعب السليم: الوسط، نشر القطع الخفيفة، وحماية الملك.",
            SubtitleEn: "Golden rules: control the center, develop knights/bishops, and castle early.",
            GoalsAr: "• أتقن 4 دروس من الأساسيات • لا تخرج بالوزير مبكراً دون داعٍ",
            GoalsEn: "• Complete 4 Foundation lessons • Castle before move 10 cleanly",
            ActionKey: "foundations"),
        new(
            Id: "roadmap_2_safety",
            Order: 2,
            TargetEloBand: "700 – 950 Elo",
            TitleAr: "المرحلة 2 • القضاء على القطع المعلّقة",
            TitleEn: "Stage 2 • Zero Hanging Pieces",
            SubtitleAr: "اكسب مبارياتك لمجرد أنك تتأكد من حماية كل قطعة قبل تركها.",
            SubtitleEn: "Win consistently simply by verifying piece safety and spotting undefended targets.",
            GoalsAr: "• راجع بطاقات أخطائي • افحص كشّات الخصم وأخذياته كل نقلة",
            GoalsEn: "• Drill My Mistakes Flashcards • Check checks & captures on every ply",
            ActionKey: "flashcards"),
        new(
            Id: "roadmap_3_tactics",
            Order: 3,
            TargetEloBand: "950 – 1250 Elo",
            TitleAr: "المرحلة 3 • الشوكة والتثبيت والكش المزدوج",
            TitleEn: "Stage 3 • Forks, Pins & Tactical Strikes",
            SubtitleAr: "الوعي التكتيكي الذي يكسب لك بيدقاً أو قطعة في وسط الدور.",
            SubtitleEn: "Sharp tactical vision to spot decisive forks, pins, and skewers reliably.",
            GoalsAr: "• حل 25 لغزاً تكتيكياً • تدرب ضد البوت متوسط المستوى",
            GoalsEn: "• Solve 25 tactical puzzles • Challenge Club-tier AI bots",
            ActionKey: "puzzles"),
        new(
            Id: "roadmap_4_openings",
            Order: 4,
            TargetEloBand: "1250 – 1550 Elo",
            TitleAr: "المرحلة 4 • ذخيرة افتتاحية واضحة",
            TitleEn: "Stage 4 • Focused Opening Repertoire",
            SubtitleAr: "افهم أفكار افتتاحياتك للأبيض والأسود بدل الحفظ الأعمى.",
            SubtitleEn: "Understand middlegame pawn plans for White & Black lines with Playout practice.",
            GoalsAr: "• أتقن 10 تفريعات بالتكرار المتباعد • طبّق في جلسة Playout",
            GoalsEn: "• Master 10 opening lines via SRS • Test in Coach Playout mode",
            ActionKey: "openings"),
        new(
            Id: "roadmap_5_review",
            Order: 5,
            TargetEloBand: "1550 – 1850 Elo",
            TitleAr: "المرحلة 5 • تحليل المباريات ومعالجة نقاط الضعف",
            TitleEn: "Stage 5 • Deep Game Review & Refutation",
            SubtitleAr: "حوّل كل خسارة إلى درس عملي عبر «اعرض السبب» وسحابة Lichess.",
            SubtitleEn: "Turn losses into permanent intuition via Show Why refutations and Lichess Explorer.",
            GoalsAr: "• حلل مبارياتك الأخيرة • حوّل أخطاءك إلى بطاقات متقنة",
            GoalsEn: "• Review recent games • Promote mistake flashcards to Mastered",
            ActionKey: "games"),
        new(
            Id: "roadmap_6_endgames",
            Order: 6,
            TargetEloBand: "1850+ Elo",
            TitleAr: "المرحلة 6 • تقنيات النهايات والحسم",
            TitleEn: "Stage 6 • Endgame Conversion & Mastery",
            SubtitleAr: "تنشط الملك، المقابلة، نهايات الأرخاخ، وتحويل أفضلية بيدق لفوز.",
            SubtitleEn: "King activation, opposition, Lucena/Philidor rooks, and clean technique.",
            GoalsAr: "• أتقن 10+ تدريبات نهايات حاسمة",
            GoalsEn: "• Master 10+ essential endgame techniques",
            ActionKey: "endgames"),
    ];
}
