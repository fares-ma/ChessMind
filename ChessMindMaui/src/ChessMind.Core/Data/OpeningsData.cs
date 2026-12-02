using ChessMind.Core.Chess;

namespace ChessMind.Core.Data;

public sealed record OpeningStep(
    string Uci,
    string ExplanationAr,
    string ExplanationEn)
{
    public string Explanation(bool isArabic) => isArabic ? ExplanationAr : ExplanationEn;
}

public sealed record OpeningLine(
    string Id,
    string NameAr,
    string NameEn,
    IReadOnlyList<OpeningStep> Steps,
    bool IsCrushingLine = false)
{
    public string Name(bool isArabic) => isArabic ? NameAr : NameEn;
}

public sealed record OpeningCourse(
    string Id,
    Side PlayerSide,
    int Difficulty,
    string Eco,
    string NameAr,
    string NameEn,
    string TaglineAr,
    string TaglineEn,
    IReadOnlyList<OpeningLine> Lines)
{
    public string Name(bool isArabic) => isArabic ? NameAr : NameEn;
    public string Tagline(bool isArabic) => isArabic ? TaglineAr : TaglineEn;
}

public static class OpeningsData
{
    public static IReadOnlyList<OpeningCourse> All { get; } =
    [
        // ==================== WHITE REPERTOIRE (5) ====================
        new(
            "italian_white",
            Side.White,
            1,
            "C50",
            "الافتتاح الإيطالي (Italian Game)",
            "Italian Game",
            "ضغط سريع على أضعف مربع f7 مع انتشار طبيعي وفعّال ضد البشر",
            "Rapid pressure on f7 with natural piece development and lethal attacks",
            [
                new("italian_giuoco", "اللعبة الهادئة (Giuoco Piano)", "Giuoco Piano Mainline",
                [
                    new("e2e4", "نحتل المركز مباشرة ونفتح الطريق للفيل والوزير.", "Claim the center immediately and open lines for bishop and queen."),
                    new("e7e5", "الخصم يقابلنا في المركز لحماية نفس المساحة.", "Black challenges the center symmetrically."),
                    new("g1f3", "تهديد مباشر لبيدق e5 مع تهيئة التبييت.", "Develop with tempo attacking the e5 pawn."),
                    new("b8c6", "الأسود يدافع عن بيدقه بالحصان.", "Black defends e5 naturally."),
                    new("f1c4", "الفيل يصوّب نحو مربع f7 الضعيف منذ النقلة الثالثة!", "Aim the bishop straight at Black's vulnerable f7 pawn!"),
                    new("f8c5", "الأسود ينشر فيله بنشاط نحو الوسط.", "Black develops actively toward the center."),
                    new("c2c3", "نمهّد لدفع d4 بقوة لإنشاء مركز بيادق قوي.", "Prepare a strong d4 push to build a dominant pawn center."),
                    new("g8f6", "الأسود يهاجم بيدق e4.", "Black counterattacks e4."),
                    new("d2d4", "نضرب الوسط فوراً مع كسب تمبو على الفيل الأسود.", "Strike in the center immediately with tempo on the c5 bishop.")
                ]),
                new("italian_fried_liver", "هجوم الكبد المقلي (Fried Liver)", "Two Knights & Fried Liver Attack",
                [
                    new("e2e4", "السيطرة على المركز وفتح الأوتار.", "Control the center and open diagonals."),
                    new("e7e5", "رد كلاسيكي من الأسود.", "Classical reply."),
                    new("g1f3", "نشر الحصان والضغط على e5.", "Develop the knight attacking e5."),
                    new("b8c6", "دفاع طبيعي.", "Natural defense."),
                    new("f1c4", "التركيز على نقطة الضعف f7.", "Target the weak f7 square."),
                    new("g8f6", "دفاع الحصانين: يترك f7 معرضاً للقفزة!", "Two Knights Defense: allows Ng5!"),
                    new("f3g5", "هجوم شرس مزدوج بالحصان والفيل على f7 — يربك أغلب اللاعبين!", "Aggressive double attack on f7 — scores hugely against club players!"),
                    new("d7d5", "الرد الإجباري لقطع وتر الفيل.", "The main defensive counter-strike in the center."),
                    new("e4d5", "نكسب البيدق ونبقي الضغط مستمراً.", "Capture the pawn and keep attacking initiative."),
                    new("f6d5", "خطأ شائع! يسمح بتضحية الحصان على f7.", "Common human mistake allowing the Nxf7 sacrifice!"),
                    new("g5f7", "تضحية الكبد المقلي! تجبر الملك على الخروج للوسط.", "Fried Liver sacrifice! Drags the black king into the open.")
                ], IsCrushingLine: true),
                new("italian_legal_trap", "فخ ليغال القاتل (Legal Trap)", "Crushing Legal Mate Trap",
                [
                    new("e2e4", "نفتح المركز.", "Open center."),
                    new("e7e5", "رد الأسود.", "Black replies."),
                    new("g1f3", "تطوير الحصان.", "Develop knight."),
                    new("d7d6", "دفاع فيليدور.", "Philidor Defense."),
                    new("f1c4", "فيل نشط على f7.", "Active bishop on f7."),
                    new("c8g4", "تثبيت مستعجل للحصان.", "Hasty pin on the knight."),
                    new("b1c3", "نتجاهل التثبيت بذكاء ونطوّر قطعة أخرى.", "Develop calmly ignoring the pin."),
                    new("g7g6", "خطأ كارثي يضعف المربعات ويعطي فخ ليغال!", "A blunder walking right into Legal's Mate trap!"),
                    new("f3e5", "تضحية الوزير المذهلة! لو التقط الوزير Bxd1، يأتي Bxf7+ ثم Nd5# مات!", "Flashy queen sacrifice! If Bxd1 then Bxf7+ Ke7 Nd5#!"),
                ], IsCrushingLine: true)
            ]),

        new(
            "london_white",
            Side.White,
            1,
            "D02",
            "نظام لندن (London System)",
            "London System",
            "نظام عملي صلب يناسبك ضد أي رد للأسود دون حفظ تفرعات معقدة",
            "Rock-solid practical system usable against almost any Black setup",
            [
                new("london_main", "الهيكل الهرمي الذهبي", "Golden Pyramid Setup",
                [
                    new("d2d4", "افتتاح هادئ يسيطر على مربعات الوسط الداكنة.", "Control central dark squares with a safe start."),
                    new("d7d5", "الأسود يثبت وجوده في الوسط.", "Black stakes a claim in the center."),
                    new("c1f4", "فيل لندن المميز يخرج قبل إغلاق السلسلة بالبيدق e3.", "Develop the dark-squared bishop before playing e3."),
                    new("g8f6", "الأسود يمنع e4 ويطور حصانه.", "Black develops and contests e4."),
                    new("e2e3", "تشكيل السلسلة المتينة لحماية d4.", "Build the rock-solid d4-e3 chain."),
                    new("e7e6", "الأسود يفتح لفيله الأسود.", "Black prepares bishop development."),
                    new("g1f3", "دعم مربع e5 ونقطة الارتكاز القادمة.", "Control e5 and prepare kingside castling."),
                    new("c7c5", "الأسود يحاول تقويض بيدق d4.", "Black challenges the d4 pawn."),
                    new("c2c3", "المثلث الهرمي الشهير (c3-d4-e3): لا ينكسر بسهولة!", "Complete the London pyramid (c3-d4-e3) — nearly unbreakable!")
                ]),
                new("london_jobava", "فخ جوبافا لندن (Nb5)", "Jobava London Fork Threat",
                [
                    new("d2d4", "السيطرة على d4 و e5.", "Claim central space."),
                    new("d7d5", "توازن في الوسط.", "Black mirrors."),
                    new("b1c3", "انتشار غير متوقع يهدد e4.", "Flexible knight jump eyeing e4."),
                    new("g8f6", "الأسود يمنع e4.", "Black stops e4."),
                    new("c1f4", "الضغط المبكر على جناح الوزير.", "Eyeing the c7 weakness."),
                    new("e7e6", "إغلاق نسبي على الفيل.", "Solid setup."),
                    new("c3b5", "قفزة مزعجة تهدد Nxc7+ وشوكة الملك والرخ!", "Practical human trap threatening Nxc7+ forking king and rook!")
                ], IsCrushingLine: true),
                new("london_cheap_trap", "فخ المثلث القاتل ضد ...Qb6", "Crushing Counter vs Early ...Qb6",
                [
                    new("d2d4", "البداية بالوزير.", "Queen's pawn."),
                    new("d7d5", "رد مباشر.", "Direct reply."),
                    new("c1f4", "فيل لندن.", "London bishop."),
                    new("c7c5", "ضغط مبكر على الوسط.", "Early challenge on d4."),
                    new("e2e3", "تدعيم d4.", "Fortify d4."),
                    new("d8b6", "هجوم متسرع على b2 في لندن!", "Greedy attack on b2!"),
                    new("b1c3", "نضحي ببيدق b2 مقابل هجوم ساحق بعد Nb5!", "Gambit b2 to unleash Nb5 and Rb1 winning fast!"),
                ], IsCrushingLine: true)
            ]),

        new(
            "queens_gambit_white",
            Side.White,
            2,
            "D30",
            "جامبيت الوزير (Queen's Gambit)",
            "Queen's Gambit",
            "كلاسيكية بطولات العالم للسيطرة المطلقة على الوسط",
            "Championship classic for lasting central space and smooth development",
            [
                new("qg_declined", "الجامبيت المرفوض (QGD)", "Queen's Gambit Declined",
                [
                    new("d2d4", "افتتاح استراتيجي قوي.", "Strong strategic start."),
                    new("d7d5", "الأسود يغلق التقدم.", "Black fights for d5."),
                    new("c2c4", "تضحية بيدق مؤقتة لسحب بيدق d5 عن الوسط!", "Offer the flank pawn to deflect Black's central d5 pawn."),
                    new("e7e6", "الأسود يرفض التضحية ويتمسك بالوسط.", "Black declines and fortifies d5."),
                    new("b1c3", "مضاعفة الضغط على d5 والتحضير لـ e4.", "Increase pressure on d5."),
                    new("g8f6", "دفاع إضافي على d5.", "Black adds protection to d5."),
                    new("c1g5", "تثبيت الحصان المدافع عن الوسط.", "Pin the f6 knight defending d5!")
                ]),
                new("qg_accepted", "معاقبة قبول الجامبيت (QGA)", "Punishing Queen's Gambit Accepted",
                [
                    new("d2d4", "السيطرة المركزية.", "Central control."),
                    new("d7d5", "رد مباشر.", "Direct reply."),
                    new("c2c4", "عرض الجامبيت.", "Offer the gambit."),
                    new("d5c4", "الأسود يقبل البيدق.", "Black captures."),
                    new("e2e4", "نسيطر على الوسط بالكامل ونفتح للفيل لاستعادة البيدق فوراً!", "Seize the full center and unleash the bishop to win c4 back!")
                ]),
                new("qg_b5_trap", "فخ طمع البيدق b5 القاتل", "Crushing QGA Greed Trap (...b5?)",
                [
                    new("d2d4", "الوسط.", "Center."),
                    new("d7d5", "رد الأسود.", "Black replies."),
                    new("c2c4", "جامبيت الوزير.", "Queen's Gambit."),
                    new("d5c4", "قبول الجامبيت.", "Accept pawn."),
                    new("e2e3", "تمهيد استعادة البيدق.", "Prepare Bxc4."),
                    new("b7b5", "محاولة طمّاعة للاحتفاظ بالبيدق!", "Greedy defense trying to cling to c4!"),
                    new("a2a4", "نهدم دعم b5 مباشرة!", "Undermine the pawn chain immediately!"),
                    new("c7c6", "محاولة تثبيت b5.", "Trying to hold b5."),
                    new("a4b5", "نفتح الوتر a4-e8!", "Open the lethal a4-e8 diagonal!"),
                    new("c6b5", "الوقوع الكامل في الفخ!", "Falling straight into the trap!"),
                    new("d1f3", "نضربة ساحقة! الرخ على a8 تسقط بلا مقابل!", "Crushing! The a8 rook has nowhere to run!")
                ], IsCrushingLine: true)
            ]),

        new(
            "ruy_lopez_white",
            Side.White,
            2,
            "C65",
            "افتتاح روي لوبيز (Ruy Lopez)",
            "Ruy Lopez (Spanish)",
            "أقوى اختبار استراتيجي في الشطرنج ضد 1...e5",
            "The ultimate strategic test against 1...e5 with long-term pressure",
            [
                new("rl_morphy", "دفاع مورفي الكلاسيكي", "Morphy Defense Mainline",
                [
                    new("e2e4", "احتلال المركز.", "Occupy the center."),
                    new("e7e5", "التناظر المركزي.", "Symmetric reply."),
                    new("g1f3", "مهاجمة e5.", "Attack e5."),
                    new("b8c6", "حماية e5.", "Defend e5."),
                    new("f1b5", "الضغط غير المباشر على بيدق e5 عبر الحصان المدافع!", "Pressurize e5 indirectly by targeting its defender on c6."),
                    new("a7a6", "طرد الفيل وطلب تحديد نواياه.", "Question the bishop immediately."),
                    new("b5a4", "الحفاظ على الضغط القطري القوي.", "Maintain the dangerous diagonal pin."),
                    new("g8f6", "مهاجمة بيدق e4.", "Counterattack e4."),
                    new("e1g1", "تبييت سريع وتجهيز Re1 لحماية e4 ودفع d4.", "Castle quickly; e4 is tactically defended by Re1 traps!")
                ]),
                new("rl_exchange", "تفرع التبادل والضغط في النهاية", "Exchange Variation Trap",
                [
                    new("e2e4", "سيطرة على الوسط.", "Central claim."),
                    new("e7e5", "رد مباشر.", "Symmetric."),
                    new("g1f3", "تهديد e5.", "Develop."),
                    new("b8c6", "دفاع.", "Defend."),
                    new("f1b5", "روي لوبيز.", "Spanish bishop."),
                    new("a7a6", "سؤال الفيل.", "Kick bishop."),
                    new("b5c6", "إتلاف هيكل بيادق الأسود لصالح نهاية رابحة.", "Double Black's c-pawns for a favorable endgame."),
                    new("d7c6", "إعادة الالتقاط لفتح للفيل.", "Recapture toward the center."),
                    new("e1g1", "تأمين الملك؛ لو أخذ الأسود Nxe4 تخسر بعد Qe2 أو d4!", "Castle safely — Nxe4 walks into Re1 tactics.")
                ], IsCrushingLine: true)
            ]),

        new(
            "scotch_white",
            Side.White,
            1,
            "C45",
            "الافتتاح الاسكتلندي (Scotch Game)",
            "Scotch Game",
            "لعب مفتوح وهجومي من النقلة الثالثة يفاجئ خصومك",
            "Open, aggressive play from move 3 that seizes space fast",
            [
                new("scotch_main", "التفرع الكلاسيكي المفتوح", "Classical Scotch Open",
                [
                    new("e2e4", "افتتاح مفتوح.", "Open game."),
                    new("e7e5", "رد متناظر.", "Symmetric."),
                    new("g1f3", "مهاجمة e5.", "Attack e5."),
                    new("b8c6", "حماية e5.", "Defend."),
                    new("d2d4", "تفجير الوسط فوراً في النقلة الثالثة!", "Blast open the center immediately on move 3!"),
                    new("e5d4", "الأسود مجبر على التبادل لتفادي خسارة مساحة كبيرة.", "Black almost has to capture."),
                    new("f3d4", "حصان نشط جداً في قلب الرقعة.", "Centralize the knight actively."),
                    new("f8c5", "الأسود يضغط على الحصان.", "Black pressures the d4 knight."),
                    new("c1e3", "تدعيم الحصان ونشر قطعة جديدة بتمبو.", "Reinforce d4 and develop seamlessly.")
                ]),
                new("scotch_gambit", "جامبيت اسكتلندي هجومي (Bc4)", "Scotch Gambit Pressure",
                [
                    new("e2e4", "وسط.", "Center."),
                    new("e7e5", "رد.", "Reply."),
                    new("g1f3", "انتشار.", "Develop."),
                    new("b8c6", "دفاع.", "Defend."),
                    new("d2d4", "تحدي المركز.", "Challenge center."),
                    new("e5d4", "قبول.", "Capture."),
                    new("f1c4", "بدل استعادة البيدق نطور الفيل ونهدد f7 بسرعة!", "Skip recapturing to unleash a rapid attack against f7!")
                ], IsCrushingLine: true)
            ]),

        new(
            "vienna_white",
            Side.White,
            2,
            "C29",
            "جامبيت فيينا الهجومي (Vienna Gambit)",
            "Vienna Gambit",
            "سلاح ساحق باللون الأبيض يدمّر دفاع 1...e5 بهجوم f4 المبكر",
            "Explosive weapon against 1...e5 with an early f4 kingside battering ram",
            [
                new("vienna_main", "هجوم فيينا بالبيدق f4", "Vienna Gambit f4 Attack",
                [
                    new("e2e4", "السيطرة المركزية.", "Claim the center."),
                    new("e7e5", "رد الأسود.", "Black replies symmetrically."),
                    new("b1c3", "حماية e4 والتحضير لـ f4!", "Control d5 and prepare an explosive f4 push!"),
                    new("g8f6", "الأسود يطوّر حصانه.", "Black attacks e4."),
                    new("f2f4", "جامبيت فيينا! نضرب bيدق e5 فوراً.", "The Vienna Gambit: attack Black's center immediately!"),
                    new("d7d5", "أفضل رد مضاد من الأسود.", "Black's principled central strike."),
                    new("f4e5", "نفتح العمود f ونطرد الحصان بتمبو!", "Open the f-file and kick the knight immediately!"),
                    new("f6e4", "الحصان يقفز للمركز.", "Knight leaps forward."),
                    new("g1f3", "انتشار سريع قبل اللعب على الجناح.", "Develop smoothly and prepare d3/Qe2.")
                ]),
                new("vienna_crush", "معاقبة قبول الجامبيت (2...exf4?)", "Crushing 3...exf4 Mistakes",
                [
                    new("e2e4", "الوسط.", "Center."),
                    new("e7e5", "رد.", "Reply."),
                    new("b1c3", "فيينا.", "Vienna."),
                    new("g8f6", "حصان.", "Knight."),
                    new("f2f4", "جامبيت.", "Gambit."),
                    new("e5f4", "خطأ شائع! قبول البيدق بالحصان على f6 يعطي الأبيض هجوماً قاتلاً.", "Mistake allowing the f6 knight to be chased off!"),
                    new("e4e5", "نطارد الحصان خارج الوسط بميزة ساحقة!", "Chase the knight out of the board with e5!"),
                    new("f6g8", "الحصان يُجبر على التراجع لمربعه الأول!", "Forced all the way back to g8!"),
                    new("g1f3", "نتفوق بانتشار كبير وهجوم سهل على الملك.", "Massive lead in development and center control!")
                ], IsCrushingLine: true)
            ]),

        // ==================== BLACK REPERTOIRE (5) ====================
        new(
            "sicilian_black",
            Side.Black,
            2,
            "B90",
            "الدفاع الصقلي (Sicilian Defense)",
            "Sicilian Defense",
            "أشرس رد هجومي بالأسود للبحث عن الفوز ضد 1. e4",
            "The sharpest fighting defense against 1. e4 — play for the win",
            [
                new("sicilian_najdorf", "الصقلي المفتوح (ناجدورف)", "Open Sicilian Setup",
                [
                    new("e2e4", "الأبيض يفتح بالبيدق الملكي.", "White opens with e4."),
                    new("c7c5", "نكسر التناظر فوراً ونقاتل على مربع d4!", "Break symmetry immediately and fight for d4!"),
                    new("g1f3", "الأبيض يستعد لدفع d4.", "White prepares d4."),
                    new("d7d6", "تحضير ناغدورف ومنع قفزات e5.", "Control e5 and prepare flexible development."),
                    new("d2d4", "الأبيض يفتح الوسط.", "White opens the center."),
                    new("c5d4", "نستبدل بيدق الجناح ببيدق الوسط للأبيض!", "Trade a flank c-pawn for White's central d-pawn!"),
                    new("f3d4", "الحصان يستعيد.", "White recaptures."),
                    new("g8f6", "هجوم مباشر على بيدق e4.", "Attack e4 immediately."),
                    new("b1c3", "الأبيض يدافع.", "White defends e4."),
                    new("a7a6", "نقلة ناغدورف السحرية! تمنع Bb5 وتجهز b5.", "The signature Najdorf move: stops Bb5/Nb5 and prepares b5!")
                ]),
                new("sicilian_bowdler", "معاقبة هجوم بودلر (Bc4)", "Crushing the Bowdler Attack (Bc4)",
                [
                    new("e2e4", "افتتاح e4.", "King's pawn."),
                    new("c7c5", "الصقلي.", "Sicilian."),
                    new("f1c4", "نقلة شائعة عند الهواة لكنها ضعيفة في الصقلي!", "Popular club move that hits a wall against ...e6!"),
                    new("e7e6", "نغلق وتر الفيل تماماً ونحضر لـ d5 بتمبو.", "Shut down the c4 bishop and prepare d5 with tempo!"),
                    new("b1c3", "الأبيض ينشر الحصان.", "White develops."),
                    new("a7a6", "تأمين b5 ومنع أي قفزة.", "Prepare queenside expansion."),
                    new("g1f3", "انتشار طبيعي.", "Natural move."),
                    new("d7d5", "نضرب الوسط ونطرد الفيل مع أفضلية مريحة!", "Strike the center with tempo on the c4 bishop!")
                ], IsCrushingLine: true),
                new("sicilian_siberian_trap", "الفخ السيبيري في جامبيت سميث مورا", "Siberian Trap Counter-Crush",
                [
                    new("e2e4", "الأبيض يلعب e4.", "White plays e4."),
                    new("c7c5", "الصقلي.", "Sicilian."),
                    new("d2d4", "جامبيت سميث مورا.", "Smith-Morra."),
                    new("c5d4", "نقبل البيدق.", "Capture."),
                    new("c2c3", "الأبيض يعرض بيدقاً آخر.", "White offers another pawn."),
                    new("d4c3", "نقبل بحساب دقيق.", "Accept carefully."),
                    new("b1c3", "الأبيض يطور.", "White recaptures."),
                    new("b8c6", "ننتشر بالحصان نحو d4 و e5.", "Control key central squares."),
                    new("g1f3", "انتشار.", "Develop."),
                    new("e7e6", "نفتح الطريق للوزير والفيل.", "Prepare ...Qc7."),
                    new("f1c4", "فيل نشط.", "Active bishop."),
                    new("g8f6", "نكمل الانتشار مع مصيدة جميلة لوزير الأبيض إن تسرّع بـ Qe2!", "Solid play eyeing quick development and ...Ng4 traps!")
                ], IsCrushingLine: true)
            ]),

        new(
            "caro_kann_black",
            Side.Black,
            1,
            "B12",
            "دفاع كارو-كان (Caro-Kann)",
            "Caro-Kann Defense",
            "دفاع حديدي يمنحك هيكلاً ممتازاً مع خروج الفيل الأبيض المربع مبكراً",
            "Rock-solid structure that frees your light-squared bishop early",
            [
                new("ck_advance", "كسر التفرع المتقدم (3...Bf5)", "Caro-Kann Advance (3...Bf5)",
                [
                    new("e2e4", "الأبيض يبدأ بالبيدق.", "White opens e4."),
                    new("c7c6", "نجهز d5 مع دعم بيدقي متين.", "Prepare d5 supported by a pawn."),
                    new("d2d4", "الأبيض يسيطر على المركز.", "White claims the center."),
                    new("d7d5", "تحدي فوري لبيدق e4.", "Challenge e4 immediately."),
                    new("e4e5", "الأبيض يغلق الوسط ويكسب مساحة.", "White pushes past to claim space."),
                    new("c8f5", "نخرج الفيل خارج السلسلة قبل لعب e6 — أفضلية كارو-كان الكبرى!", "Develop the bishop OUTSIDE the pawn chain before ...e6!"),
                    new("g1f3", "انتشار طبيعي.", "Development."),
                    new("e7e6", "سلسلة صلبة مع تحضير c5 لضرب قاعدة الوسط.", "Solidify d5 and prepare ...c5 to undermine White's chain.")
                ]),
                new("ck_classical", "التفرع الكلاسيكي (Bf5)", "Caro-Kann Classical",
                [
                    new("e2e4", "e4.", "e4."),
                    new("c7c6", "تحضير d5.", "Prep d5."),
                    new("d2d4", "المركز.", "Center."),
                    new("d7d5", "هجوم.", "Strike."),
                    new("b1c3", "حماية e4.", "Defend."),
                    new("d5e4", "تبادل نظيف يفتح طريق الفيل.", "Clean capture freeing the c8 bishop."),
                    new("c3e4", "استعادة بالحصان.", "Recapture."),
                    new("c8f5", "نطرد الحصان بتمبو وننشر الفيل بنشاط!", "Develop with tempo against the e4 knight!")
                ]),
                new("ck_smother_trap", "فخ المات المخنوق بالكارو-كان (4...Nd7 -> ...Nd3#)", "Crushing Caro-Kann Smothered Mate Trap",
                [
                    new("e2e4", "الأبيض يفتح.", "White opens."),
                    new("c7c6", "كارو-كان.", "Caro-Kann."),
                    new("d2d4", "المركز.", "Center."),
                    new("d7d5", "التحدي.", "Challenge."),
                    new("b1c3", "حماية.", "Defend."),
                    new("d5e4", "تبادل.", "Exchange."),
                    new("c3e4", "حصان في المركز.", "Knight on e4."),
                    new("b8d7", "نحضر ...Ngf6 بدون تسرّع!", "Prepare ...Ngf6 flexibly!"),
                    new("d1e2", "فخ خطير لو لعبها الأبيض لكنه يعمل بالعكس إن لعبنا ...Ngf6!", "Watch carefully: Black has ...Ngf6 threatening ...Nxe4!"),
                    new("g8f6", "ننشر الحصان مع ضغط على الوسط!", "Solid development challenging e4!"),
                    new("e4d6", "كش مخنوق شهير يقع فيه اللاعب غير الحذر — تعلّمه لتتجنبه وتستثمره!", "Famous smothered mate motif to recognize instantly!")
                ], IsCrushingLine: true)
            ]),

        new(
            "french_black",
            Side.Black,
            2,
            "C02",
            "الدفاع الفرنسي (French Defense)",
            "French Defense",
            "هجوم مضاد منهجي على قاعدة سلسلة بيادق الأبيض",
            "Counterattack White's pawn chain systematically via ...c5",
            [
                new("french_advance", "تدمير السلسلة في التفرع المتقدم", "French Advance Counterattack",
                [
                    new("e2e4", "بداية الأبيض.", "White plays e4."),
                    new("e7e6", "تجهيز d5 مع إبقاء الموقف مغلقاً وصلباً.", "Prepare d5 solidly."),
                    new("d2d4", "المركز الكامل.", "Full center."),
                    new("d7d5", "الضغط على e4.", "Challenge e4."),
                    new("e4e5", "التقدم وإغلاق الوسط.", "Advance variation."),
                    new("c7c5", "الضربة الذهبية في الفرنسي! نهاجم قاعدة السلسلة d4 فوراً.", "The golden French break: attack the base d4 immediately!"),
                    new("c2c3", "الأبيض يدعم d4.", "White reinforces d4."),
                    new("b8c6", "نزيد الضغط على d4.", "Pile more pressure onto d4."),
                    new("g1f3", "الأبيض يحمي d4.", "White defends d4."),
                    new("d8b6", "ضغط ثلاثي على d4 وبيدق b2!", "Triple pressure on d4 while eyeing b2!")
                ]),
                new("french_exchange", "معادلة الموقف في تفرع التبادل", "French Exchange Equalization",
                [
                    new("e2e4", "e4.", "e4."),
                    new("e7e6", "e6.", "e6."),
                    new("d2d4", "d4.", "d4."),
                    new("d7d5", "d5.", "d5."),
                    new("e4d5", "الأبيض يفتح العمود e.", "Exchange variation."),
                    new("e6d5", "نفتح لفيل c8 فوراً ونتساوى بسهولة.", "Free the c8 bishop and equalize comfortably."),
                    new("g1f3", "انتشار.", "Develop."),
                    new("f8d6", "فيل نشط يضغط على جناح الملك.", "Active diagonal pointing at the kingside.")
                ]),
                new("french_trap_qa5", "فخ اصطياد البيدق d4 في الفرنسي", "Crushing ...Qb6 & ...Nh6 Queen/Center Squeeze",
                [
                    new("e2e4", "e4.", "e4."),
                    new("e7e6", "فرنسي.", "French."),
                    new("d2d4", "d4.", "d4."),
                    new("d7d5", "d5.", "d5."),
                    new("e4e5", "المتقدم.", "Advance."),
                    new("c7c5", "الضغط على d4.", "Attack d4."),
                    new("c2c3", "دفاع.", "Defend."),
                    new("b8c6", "زيادة الضغط.", "More pressure."),
                    new("g1f3", "دفاع إضافي.", "Extra defense."),
                    new("c5d4", "نكسر الدعم ثم نطرد الحصان أو نضغط بفيل b4!", "Open lines before jumping into d4/b4!")
                ], IsCrushingLine: true)
            ]),

        new(
            "kid_black",
            Side.Black,
            2,
            "E60",
            "دفاع الملك الهندي (King's Indian)",
            "King's Indian Defense",
            "ترك الأبيض يبني مركزاً ثم تفجيره بهجوم كاسح على جناح الملك",
            "Let White build a big center, then shatter it with a fierce kingside attack",
            [
                new("kid_classical", "الهيكل الهندي والهجوم بـ e5", "Classical KID with ...e5",
                [
                    new("d2d4", "افتتاح الوزير.", "Queen's pawn."),
                    new("g8f6", "نمنع e4 المباشر بمرونة عالية.", "Flexible knight development stopping immediate e4."),
                    new("c2c4", "الأبيض يتوسع.", "White expands."),
                    new("g7g6", "نفتح وتراً طويلاً لفيل g7 الوحشي!", "Prepare the fianchetto for our monster g7 bishop!"),
                    new("b1c3", "انتشار.", "Develop."),
                    new("f8g7", "تثبيت الفيل على الوتر الطويل a1-h8.", "Lock the dragon bishop onto the long diagonal."),
                    new("e2e4", "الأبيض يحتل الوسط.", "White takes the center."),
                    new("d7d6", "منع e5 والتحضير لـ e5 من جانبنا.", "Prevent e5 and prepare our own ...e5 break."),
                    new("g1f3", "انتشار.", "Develop."),
                    new("e8g8", "نؤمّن الملك أولاً قبل تفجير الوسط.", "Castle to safety before launching the counterattack."),
                    new("f1e2", "تجهيز التبييت.", "Prepare castling."),
                    new("e7e5", "نضرب الوسط مباشرة ونفتح المجال لهجوم جناح الملك!", "Strike the center and trigger dynamic play!")
                ])
            ]),

        new(
            "scandi_black",
            Side.Black,
            1,
            "B01",
            "الدفاع الاسكندنافي (Scandinavian)",
            "Scandinavian Defense",
            "مفاجأة فورية من النقلة الأولى تجبر لاعب e4 على الخروج من تحضيراته",
            "Immediate move-1 surprise forcing e4 players out of their comfort zone",
            [
                new("scandi_qa5", "التفرع الرئيسي بالوزير (3...Qa5)", "Classical 3...Qa5 Line",
                [
                    new("e2e4", "الأبيض يلعب e4.", "White plays e4."),
                    new("d7d5", "تحدي فوري لبيدق e4 من النقلة الأولى!", "Challenge e4 on move 1!"),
                    new("e4d5", "الأبيض يأخذ.", "White captures."),
                    new("d8d5", "استعادة فورية بالوزير.", "Recapture cleanly with the queen."),
                    new("b1c3", "الأبيض يطرد الوزير.", "White attacks the queen."),
                    new("d5a5", "الوزير يبتعد بضغط على العمود a ويثبّت الحصان لاحقاً!", "Safe square keeping active pressure along the a5-e1 diagonal."),
                    new("d2d4", "الأبيض يسيطر على الوسط.", "White takes center."),
                    new("c7c6", "توفير خانة هروب للوزير (c7) مع هيكل كارو-كان متين!", "Give the queen the c7 retreat and build a rock-solid chain!")
                ]),
                new("scandi_nf6", "اسكندنافي الحصان المرن (2...Nf6)", "Modern Scandinavian (2...Nf6)",
                [
                    new("e2e4", "e4.", "e4."),
                    new("d7d5", "الاسكندنافي.", "Scandinavian."),
                    new("e4d5", "تبادل.", "Capture."),
                    new("g8f6", "نؤجل استعادة البيدق للحصان لتفادي مطاردة الوزير.", "Recapture with a piece so the queen isn't chased!"),
                    new("d2d4", "الأبيض يطور.", "White plays d4."),
                    new("f6d5", "حصان قوي في المركز بدون خسارة وقت.", "Centralized knight with smooth piece play.")
                ])
            ]),

        new(
            "petrov_stafford_black",
            Side.Black,
            2,
            "C42",
            "دفاع بتروف وجامبيت ستافورد (Petrov & Stafford)",
            "Petrov & Stafford Traps",
            "دفاع صلب في الوسط مع أشرس فخاخ الخطف السريع في الشطرنج الحديث",
            "Solid counterattack with explosive Stafford Gambit tactical traps",
            [
                new("petrov_classical", "بتروف الكلاسيكي المتين", "Classical Petrov Equality",
                [
                    new("e2e4", "الأبيض يفتح.", "White opens."),
                    new("e7e5", "رد متناظر.", "Symmetric."),
                    new("g1f3", "تهديد e5.", "Attack e5."),
                    new("g8f6", "هجوم مضاد مباشر على e4!", "Counterattack e4 immediately!"),
                    new("f3e5", "الأبيض يأخذ.", "White captures."),
                    new("d7d6", "نطرد الحصان أولاً — القاعدة الذهبية قبل أخذ e4!", "Kick the knight first — never play ...Nxe4 right away!"),
                    new("e5f3", "الحصان يرجع.", "Knight retreats."),
                    new("f6e4", "نستعيد البيدق بوضعية مريحة جداً.", "Clean recapture with an active knight!")
                ]),
                new("stafford_gambit_trap", "فخ جامبيت ستافورد القاتل (Nc6)", "Crushing Stafford Gambit Trap",
                [
                    new("e2e4", "e4.", "e4."),
                    new("e7e5", "e5.", "e5."),
                    new("g1f3", "انتشار.", "Develop."),
                    new("g8f6", "بتروف.", "Petrov."),
                    new("f3e5", "أخذ.", "Capture."),
                    new("b8c6", "جامبيت ستافورد! نضحي ببيدق لفتح كل الأوتار نحو الملك!", "The Stafford Gambit: sacrifice a pawn for lethal piece activity!"),
                    new("e5c6", "الأبيض يقبل التضحية.", "White captures."),
                    new("d7c6", "نفتح للفيلين والوزير دفعة واحدة!", "Both bishops and queen burst open!"),
                    new("d2d3", "دفاع طبيعي شائع.", "Common human defense."),
                    new("f8c5", "الضغط مباشر على f2 وبقوة مضاعفة!", "Target f2 immediately alongside ...Ng4 threats!")
                ], IsCrushingLine: true)
            ])
    ];
}
