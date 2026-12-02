namespace ChessMind.Maui.Localization;

public sealed class AppStrings(bool isArabic)
{
    public bool IsArabic => isArabic;

    public static AppStrings Of(bool isArabic) => new(isArabic);

    // ==================== App & Tabs ====================
    public string AppTitle => isArabic ? "فارس الشطرنج" : "Fares Chess";
    public string NavOpenings => isArabic ? "الافتتاحيات" : "Openings";
    public string NavPuzzles => isArabic ? "الألغاز" : "Puzzles";
    public string NavGames => isArabic ? "المباريات" : "Games";
    public string NavPlay => isArabic ? "العب" : "Play";
    public string NavProfile => isArabic ? "الملف" : "Profile";
    public string NavTrain => NavPuzzles;
    public string NavReview => NavGames;
    public string NavSettings => isArabic ? "الإعدادات" : "Settings";
    public string EngineBadge => isArabic ? "محرك C# المحلي" : "Local C# Engine";

    // ==================== Onboarding ====================
    public string OnboardingTagline => isArabic ? "الافتتاحيات… بسهولة واتقان" : "Openings. Made easy.";
    public string OnboardingSubtitle => isArabic
        ? "مدرب شطرنج شخصي ذكي يربط مبارياتك، يكشف أخطاءك، ويصنع لك ذخيرة افتتاحيات متكاملة — مجاناً ودون إعلانات."
        : "Your personal chess trainer: connect your games, find real patterns, and build a winning repertoire.";
    public string GetStarted => isArabic ? "ابدأ الآن" : "Get Started";
    public string ChooseFocusTitle => isArabic ? "اختر ما تريد التركيز عليه" : "Choose your focus";
    public string ChooseFocusSubtitle => isArabic
        ? "يمكنك تغيير مسارك أو استخدام كل الأقسام في أي وقت لاحقاً."
        : "Pick where to start — all training tracks remain unlocked anytime.";

    public string FocusOpeningsTitle => isArabic ? "الافتتاحيات" : "Openings";
    public string FocusOpeningsSub => isArabic
        ? "تعلّم افتتاحيات هجومية مصممة للفوز السريع ضد البشر"
        : "Learn practical openings designed to win quickly against humans";
    public string FocusOpeningsBadge => isArabic ? "للمتوسطين والمتقدمين" : "Intermediate to Advanced";

    public string FocusEndgamesTitle => isArabic ? "نهايات اللعب" : "Endgames";
    public string FocusEndgamesSub => isArabic
        ? "تعلّم تحويل النهايات الرابحة إلى فوز وإنقاذ البقية"
        : "Learn to convert winning endgames — and save the rest";
    public string FocusEndgamesBadge => isArabic ? "من المبتدئ حتى المحترف" : "Beginner to Advanced";

    public string FocusFoundationsTitle => isArabic ? "الأساسيات" : "Foundations";
    public string FocusFoundationsSub => isArabic
        ? "تعلّم قواعد اللعب الجيد — النقلات، الكش مات، والأفكار"
        : "Learn to play chess well — the moves, the mates, the ideas";
    public string FocusFoundationsBadge => isArabic ? "للمبتدئين" : "For Beginners";

    public string ConnectAccountTitle => isArabic ? "فقط أدخل حسابك، وسنتولّى الباقي" : "Just enter your online account. We'll do the rest.";
    public string ConnectAccountSub => isArabic
        ? "سنقرأ تقييماتك وآخر مبارياتك لعرض نسب الفوز وأهم اللحظات للمراجعة الفورية."
        : "We pull your public ratings and recent games to compute opening win rates and instant reviews.";
    public string ConnectAndAnalyze => isArabic ? "ربط وتحليل حسابي" : "Connect & Sync Account";
    public string SyncingAccount => isArabic ? "جارٍ سحب تقييماتك ومبارياتك..." : "Syncing profile & recent games...";
    public string SkipNoAccount => isArabic ? "لا أملك حساباً — المتابعة الآن" : "I don't have an account — Skip";
    public string AccountNotFound => isArabic ? "تعذر العثور على هذا الحساب — تأكد من الاسم أو الاتصال." : "Account not found — check username or connection.";
    public string YourPlayerCardTitle => isArabic ? "بطاقة اللاعب الخاصة بك" : "Your Lotus Player Card";
    public string EnterTrainer => isArabic ? "دخول إلى التدريب" : "Enter Trainer";
    public string Back => isArabic ? "رجوع" : "Back";

    // ==================== Daily Workout & Openings ====================
    public string TodaysWorkout => isArabic ? "تمرين اليوم" : "Today's Workout";
    public string StartWorkout => isArabic ? "ابدأ تمرين اليوم" : "Start Workout";
    public string WorkoutComplete => isArabic ? "أحسنت! اكتمل تمرين اليوم" : "Today's Workout Complete!";
    public string DayStreak => isArabic ? "سلسلة الأيام" : "Day Streak";
    public string OpeningsTitle => isArabic ? "الافتتاحيات" : "Openings";
    public string OpeningsSubtitle => isArabic
        ? "تعلّم وراجع التفريعات بنظام التكرار المتباعد"
        : "Master practical lines with spaced repetition";
    public string SearchOpeningsPlaceholder => isArabic ? "ابحث في الافتتاحيات..." : "Search openings...";
    public string WhiteRepertoire => isArabic ? "ذخيرة الأبيض" : "White";
    public string BlackRepertoire => isArabic ? "ذخيرة الأسود" : "Black";
    public string LinesLabel => isArabic ? "تفريعات" : "Lines";
    public string DueForReview => isArabic ? "مستحق للمراجعة" : "Due for review";
    public string MasteryRankStarter => isArabic ? "مبتدئ الذخيرة" : "Starter";
    public string MasteryRankClub => isArabic ? "متمرس" : "Adept";
    public string MasteryRankMaster => isArabic ? "أستاذ" : "Master";
    public string MasteryRankLegend => isArabic ? "أسطورة" : "Legend";
    public string YourMoveOpening => isArabic ? "دورك — العب نقلة الافتتاح" : "Your move — play the theory move";
    public string OpponentPlaying => isArabic ? "الخصم يرد..." : "Opponent replying...";
    public string LineCompleted => isArabic ? "أحسنت! أتقنت هذا التفريع (+25 XP)" : "Line Mastered! (+25 XP)";
    public string RestartLine => isArabic ? "إعادة" : "Restart";
    public string NextLine => isArabic ? "التالي" : "Next";
    public string HintLabel => isArabic ? "تلميح" : "Hint";

    // ==================== Play ====================
    public string NewGame => isArabic ? "مباراة جديدة" : "New Game";
    public string VsAi => isArabic ? "ضد الذكاء الاصطناعي" : "vs Local AI";
    public string TwoPlayers => isArabic ? "لاعبان (محلي)" : "2 Players (Local)";
    public string SelectSide => isArabic ? "اختر لونك" : "Choose Your Side";
    public string White => isArabic ? "الأبيض" : "White";
    public string Black => isArabic ? "الأسود" : "Black";
    public string Random => isArabic ? "عشوائي" : "Random";
    public string SelectBot => isArabic ? "اختر مستوى المنافس" : "Select AI Level";
    public string TimeControl => isArabic ? "الوقت" : "Time Control";
    public string Unlimited => isArabic ? "غير محدود" : "Unlimited";
    public string StartGame => isArabic ? "بدء المباراة" : "Start Game";
    public string Thinking => isArabic ? "يفكّر..." : "Thinking...";
    public string YourTurn => isArabic ? "دورك" : "Your Turn";
    public string WhiteTurn => isArabic ? "دور الأبيض" : "White to Move";
    public string BlackTurn => isArabic ? "دور الأسود" : "Black to Move";
    public string Hint => isArabic ? "تلميح" : "Hint";
    public string Undo => isArabic ? "تراجع" : "Undo";
    public string Flip => isArabic ? "اقلب" : "Flip";
    public string Resign => isArabic ? "استسلام" : "Resign";
    public string ReviewGame => isArabic ? "تحليل المباراة" : "Review Game";
    public string PlayAgain => isArabic ? "العب مجدداً" : "Play Again";
    public string MovesLabel => isArabic ? "النقلات" : "Moves";
    public string EvalBar => isArabic ? "شريط التقييم" : "Eval Bar";
    public string ChoosePromotion => isArabic ? "اختر قطعة الترقية" : "Choose Promotion Piece";
    public string YouLabel => isArabic ? "أنت" : "You";

    public string CheckmateWhiteWins => isArabic ? "كش مات! فاز الأبيض" : "Checkmate! White Wins";
    public string CheckmateBlackWins => isArabic ? "كش مات! فاز الأسود" : "Checkmate! Black Wins";
    public string StalemateDraw => isArabic ? "تعادل (طريق مسدود)" : "Draw by Stalemate";
    public string InsufficientMaterialDraw => isArabic ? "تعادل لعدم كفاية القطع" : "Draw by Insufficient Material";
    public string RepetitionDraw => isArabic ? "تعادل بتكرار الوضعية" : "Draw by Repetition";
    public string FiftyMoveDraw => isArabic ? "تعادل بقاعدة الـ 50 نقلة" : "Draw by 50-Move Rule";
    public string TimeoutWhiteWins => isArabic ? "انتهى الوقت! فاز الأبيض" : "Time Out! White Wins";
    public string TimeoutBlackWins => isArabic ? "انتهى الوقت! فاز الأسود" : "Time Out! Black Wins";
    public string ResignedWhiteWins => isArabic ? "استسلم الأسود — فاز الأبيض" : "Black Resigned — White Wins";
    public string ResignedBlackWins => isArabic ? "استسلم الأبيض — فاز الأسود" : "White Resigned — Black Wins";

    // ==================== Train (Puzzles + Endgames + Foundations) ====================
    public string PuzzlesTab => isArabic ? "الألغاز" : "Puzzles";
    public string PuzzleRating => isArabic ? "تصنيف الألغاز" : "Puzzle Elo";
    public string EndgamesTab => isArabic ? "النهايات" : "Endgames";
    public string FoundationsTab => isArabic ? "الأساسيات" : "Foundations";
    public string PuzzleRushLabel => isArabic ? "تحدي السرعة (3 دقائق)" : "Puzzle Rush (3m)";
    public string AllThemes => isArabic ? "الكل" : "All";
    public string PuzzleSolved => isArabic ? "أحسنت! نقلة رائعة" : "Solved! Great move";
    public string WrongMove => isArabic ? "نقلة غير صحيحة — حاول مجدداً" : "Incorrect move — try again";
    public string FindBestMoveWhite => isArabic ? "ابحث عن أفضل نقلة للأبيض" : "Find the best move for White";
    public string FindBestMoveBlack => isArabic ? "ابحث عن أفضل نقلة للأسود" : "Find the best move for Black";
    public string ShowSolution => isArabic ? "الحل" : "Solution";
    public string Retry => isArabic ? "إعادة" : "Retry";
    public string NextPuzzle => isArabic ? "اللغز التالي" : "Next Puzzle";

    public string ThemeLabel(string theme) => theme switch
    {
        "mateIn1" => isArabic ? "مات في 1" : "Mate in 1",
        "mateIn2" => isArabic ? "مات في 2" : "Mate in 2",
        "mateIn3" => isArabic ? "مات في 3" : "Mate in 3",
        "fork" => isArabic ? "الشوكة" : "Fork",
        "pin" => isArabic ? "التثبيت" : "Pin",
        "discoveredAttack" => isArabic ? "هجوم مكشوف" : "Discovered Attack",
        "sacrifice" => isArabic ? "تضحية" : "Sacrifice",
        "deflection" => isArabic ? "إبعاد المدافع" : "Deflection",
        "endgame" => isArabic ? "تكتيك النهايات" : "Endgame Tactics",
        "skewer" => isArabic ? "السيخ (Skewer)" : "Skewer",
        "intermezzo" => isArabic ? "النقلة البينية" : "Intermezzo",
        "zugzwang" => isArabic ? "تسوكزفانغ" : "Zugzwang",
        "backRank" => isArabic ? "كش الصف الخلفي" : "Back Rank",
        "trappedPiece" => isArabic ? "قطعة محاصرة" : "Trapped Piece",
        "capturingDefender" => isArabic ? "إزالة المدافع" : "Capturing Defender",
        "clearance" => isArabic ? "تضحية التفريغ" : "Clearance",
        "doubleCheck" => isArabic ? "كش مزدوج" : "Double Check",
        "exposedKing" => isArabic ? "الملك المكشوف" : "Exposed King",
        "kingsideAttack" => isArabic ? "هجوم جناح الملك" : "Kingside Attack",
        "quietMove" => isArabic ? "النقلة الهادئة" : "Quiet Move",
        "xRayAttack" => isArabic ? "هجوم الأشعة (X-Ray)" : "X-Ray Attack",
        "advancedPawn" => isArabic ? "البيدق المتقدم" : "Advanced Pawn",
        "bishopEndgame" => isArabic ? "نهاية الفيل" : "Bishop Endgame",
        "rookEndgame" => isArabic ? "نهاية الرخ" : "Rook Endgame",
        _ => theme,
    };

    public string EndgamesSubtitle => isArabic
        ? "أتقن النهايات الحاسمة باللعب العملي ضد المحرك"
        : "Master essential endgames against the engine";
    public string FoundationsSubtitle => isArabic
        ? "دروس عملية تفاعلية لتثبيت مبادئ الشطرنج والتكتيك"
        : "Interactive lessons covering core chess principles and tactics";
    public string Objective => isArabic ? "الهدف" : "Objective";
    public string CoachingTip => isArabic ? "نصيحة المدرب" : "Coaching Tip";
    public string Mastered => isArabic ? "مُتقَن" : "Mastered";
    public string GoalWin => isArabic ? "تحقيق الفوز" : "Win";
    public string GoalDraw => isArabic ? "تحقيق التعادل" : "Hold Draw";
    public string DrillSuccessWin => isArabic ? "ممتاز! حققت الفوز وأتقنت النهاية!" : "Excellent! Endgame Won!";
    public string DrillSuccessDraw => isArabic ? "رائع! انتزعت التعادل بنجاح!" : "Great defense! Draw held!";
    public string DrillFailed => isArabic ? "لم يكتمل الهدف — أعد المحاولة" : "Goal missed — try again";
    public string RestartDrill => isArabic ? "إعادة التمرين" : "Restart";
    public string NextDrill => isArabic ? "التالي" : "Next";

    public string EndgameCategoryLabel(string cat) => cat switch
    {
        "basicMates" => isArabic ? "الماتات الأساسية" : "Basic Checkmates",
        "pawnEndgames" => isArabic ? "نهايات البيادق" : "Pawn Endgames",
        "rookEndgames" => isArabic ? "نهايات الرخاخ" : "Rook Endgames",
        "minorPieces" => isArabic ? "نهايات القطع الخفيفة" : "Minor Piece Endgames",
        "queenEndgames" => isArabic ? "نهايات الوزير" : "Queen Endgames",
        _ => cat,
    };

    // ==================== Games & Game Analysis ====================
    public string GamesOnlineTab => isArabic ? "أونلاين" : "Online";
    public string GamesSavedTab => isArabic ? "المحفوظة" : "Saved";
    public string GamesPgnTab => isArabic ? "كلاسيكية / PGN" : "Classic & PGN";
    public string ConnectAccountCta => isArabic ? "ربط حساب Chess.com أو Lichess" : "Connect Chess.com or Lichess";
    public string ConnectAccountDesc => isArabic
        ? "اربط حسابك لجلب مبارياتك الأخيرة، نسب فوزك في الافتتاحيات، وتحليل أخطائك تلقائياً."
        : "Link your account to pull your latest games, compute opening win rates, and review mistakes.";
    public string HighlightsTitle => isArabic ? "أبرز اللقطات" : "Game Highlights";
    public string ImportPgn => isArabic ? "استيراد PGN" : "Import PGN";
    public string AnalyzeNow => isArabic ? "تحليل المباراة" : "Analyze Game";
    public string AnalyzingPly => isArabic ? "جاري التحليل" : "Analyzing";
    public string WhiteAccuracy => isArabic ? "دقة الأبيض" : "White Accuracy";
    public string BlackAccuracy => isArabic ? "دقة الأسود" : "Black Accuracy";
    public string PastePgnHint => isArabic
        ? "ألصق نص الـ PGN هنا (مثلاً: 1. e4 e5 2. Nf3 ...)"
        : "Paste PGN text here (e.g., 1. e4 e5 2. Nf3 ...)";
    public string InvalidPgn => isArabic
        ? "تعذّر قراءة الـ PGN أو لم يحتوِ على نقلات صحيحة"
        : "Could not parse valid moves from PGN";
    public string BestMoveLabel => isArabic ? "الأفضل" : "Best";
    public string PracticeFromHere => isArabic ? "تدرّب من هذا الموقف ضد المحرك" : "Practice vs Engine from Here";
    public string TapToReview => isArabic ? "اضغط لتحليل المباراة" : "Tap to analyze";
    public string ChessComLabel => "Chess.com";
    public string LichessLabel => "Lichess";
    public string UsernamePlaceholder => isArabic ? "اسم المستخدم..." : "Username...";

    public string ClassificationLabel(string key) => key.ToLowerInvariant() switch
    {
        "brilliant" => isArabic ? "رائعة" : "Brilliant",
        "best" => isArabic ? "الأفضل" : "Best",
        "good" => isArabic ? "جيدة" : "Good",
        "book" => isArabic ? "كتابية" : "Book",
        "inaccuracy" => isArabic ? "عدم دقة" : "Inaccuracy",
        "mistake" => isArabic ? "خطأ" : "Mistake",
        "blunder" => isArabic ? "خطأ فادح" : "Blunder",
        _ => key,
    };

    // ==================== Profile & Settings ====================
    public string StatsTab => isArabic ? "إحصائيات" : "Stats";
    public string RanksTab => isArabic ? "الرتب" : "Ranks";
    public string SettingsTab => isArabic ? "الإعدادات" : "Settings";
    public string PlayerCardTitle => isArabic ? "بطاقة اللاعب" : "Player Card";
    public string OpeningWinRatesTitle => isArabic ? "نسب الفوز في الافتتاحيات" : "Opening Win Rates";
    public string RankProgressionTitle => isArabic ? "تقدّم رتبتك في الافتتاحيات" : "Your Rank Progression";
    public string SwitchAccount => isArabic ? "ربط / تبديل الحساب" : "Link / Switch Account";
    public string RerunOnboarding => isArabic ? "إعادة معالج الترحيب والربط" : "Open Welcome & Account Setup";
    public string PuzzleRetrySetting => isArabic ? "إعادة المحاولة بعد الخطأ في الألغاز" : "Puzzles: Retry after mistake";

    public string Language => isArabic ? "اللغة" : "Language";
    public string Appearance => isArabic ? "المظهر" : "Appearance";
    public string DarkTheme => isArabic ? "داكن" : "Dark";
    public string LightTheme => isArabic ? "فاتح" : "Light";
    public string SystemTheme => isArabic ? "تلقائي" : "System";
    public string BoardTheme => isArabic ? "ألوان الرقعة" : "Board Colors";
    public string PieceStyle => isArabic ? "نمط القطع" : "Piece Style";
    public string SoundEffects => isArabic ? "المؤثرات الصوتية" : "Sound Effects";
    public string HapticFeedback => isArabic ? "الاهتزاز التفاعلي" : "Haptic Feedback";
    public string ShowCoordinates => isArabic ? "إحداثيات الرقعة" : "Board Coordinates";
    public string ShowEvalBar => isArabic ? "شريط التقييم أثناء اللعب" : "Show Eval Bar in Play";
    public string ClearProgress => isArabic ? "إعادة تعيين الإحصائيات" : "Reset Stats";
    public string Cancel => isArabic ? "إلغاء" : "Cancel";
    public string Confirm => isArabic ? "تأكيد" : "Confirm";
    public string Done => isArabic ? "تم" : "Done";
    public string Next => isArabic ? "التالي" : "Next";
    public string OfflineNote => isArabic ? "غير متصل" : "Offline";

    // ==================== V2 Smart Coach, Placement, Flashcards, Playout ====================
    public string BrandHeroSub => isArabic
        ? "مدرّبك الشخصي الذكي من الصفر حتى الاحتراف — تحليل أعمق، بطاقات أخطاء ذكية، وتجربة افتتاحيات تفاعلية."
        : "Your intelligent personal chess coach from zero to mastery — deep diagnostics, mistake flashcards, and coach-led playouts.";
    public string ProfileUrlPlaceholder => isArabic
        ? "ألصق رابط Chess.com / Lichess أو اسم المستخدم..."
        : "Paste Chess.com / Lichess link or username...";
    public string TakePlacementTestCta => isArabic
        ? "لا أملك حساباً — قِس مستواي بـ 5 مواقف ذكية"
        : "No account? Measure my level (5 quick positions)";
    public string PlacementTestTitle => isArabic ? "اختبار تحديد المستوى السريع" : "Quick Skill Placement Test";
    public string CoachInsightTitle => isArabic ? "رأي المدرب في النقلة" : "Coach Breakdown";
    public string ShowWhyCta => isArabic ? "اعرض السبب (Show Why)" : "Show Why";
    public string HideWhyCta => isArabic ? "إخفاء التفرّع" : "Hide Refutation";
    public string MistakeFlashcardsTitle => isArabic ? "أخطائي للتثبيت (Flashcards)" : "My Mistakes Flashcards";
    public string MistakeFlashcardsSub => isArabic
        ? "أخطاؤك المستخرجة من مبارياتك تُراجع بنظام 3 مستويات حتى تتقنها نهائياً."
        : "Mistakes harvested from your reviewed games, drilled until mastered.";
    public string PlayoutTitle => isArabic ? "تطبيق حيّ مع المدرب (Playout)" : "Coach-Supervised Playout";
    public string PlayoutCta => isArabic ? "العب هذا الموقف ضد المحرك بتوجيه المدرب" : "Play vs Coach (Playout)";
    public string PlayoutWrongMove => isArabic ? "ليست النقلة الأفضل! راجع السهم الأخضر وحاول مرة أخرى:" : "Slipped! Check the green coach arrow and try again:";
    public string BucketMistake => isArabic ? "خطأ جديد" : "Mistake";
    public string BucketUnsure => isArabic ? "قيد التثبيت" : "Unsure";
    public string BucketMastered => isArabic ? "متقن" : "Mastered";
    public string CloudEvalBadge => isArabic ? "سحابة Lichess" : "Lichess Cloud";
    public string RedoPlacementTest => isArabic ? "إعادة اختبار تحديد المستوى" : "Retake Skill Placement Test";
    public string YourTrainingPlanTitle => isArabic ? "خطتك التدريبية المخصّصة" : "Your Calibrated Training Plan";

    // ==================== V3 External AI Coach, Roadmap, Position Analyzer, Text Size ====================
    public string TextSizeLabel => isArabic ? "حجم الخطوط والواجهة" : "Text & Interface Size";
    public string ExternalAiSectionTitle => isArabic ? "مدرّب الذكاء الاصطناعي الاختياري (BYOK)" : "External AI Coach (Optional BYOK)";
    public string ExternalAiSectionSub => isArabic
        ? "أضف مفتاح Gemini أو OpenAI أو Claude أو Groq الخاص بك للحصول على شروحات حوارية عميقة مبنية على حسابات المحرك — محفوظة بأمان على جهازك فقط."
        : "Plug in your own Gemini, OpenAI, Claude, or Groq key for conversational coaching grounded in engine lines — stored securely on your device.";
    public string AskAiCoachCta => isArabic ? "اسأل المدرب AI" : "Ask AI Coach";
    public string AiCoachSheetTitle => isArabic ? "استشارة المدرب الذكي" : "AI Coach Consultation";
    public string RoadmapTitle => isArabic ? "مسارك من الصفر للاحتراف" : "Zero to Mastery Roadmap";
    public string RoadmapSub => isArabic
        ? "خطة واضحة من 6 مراحل تقودك خطوة بخطوة حتى الاحتراف."
        : "A structured 6-stage curriculum taking you from basics to mastery.";
    public string PositionAnalyzerTitle => isArabic ? "محلل المواقف الحر (FEN)" : "Free Position & FEN Analyzer";
    public string PositionAnalyzerSub => isArabic
        ? "ضع أي وضعية شطرنج أو حرّك القطع بحرية لرؤية التقييم الفوري + رأي المدرب."
        : "Set up any FEN or move pieces freely for live bitboard evaluation and AI coaching.";
    public string SaveAiKeyCta => isArabic ? "حفظ الإعدادات والمفتاح" : "Save AI Key & Settings";
    public string TestAiConnectionCta => isArabic ? "اختبار الاتصال" : "Test Connection";
    public string ClearAiKeyCta => isArabic ? "مسح المفتاح" : "Remove Key";

    // ==================== V4 Quiet Luxury, Voice Coach, Tablebase, Daily Puzzle & Tournaments ====================
    public string VoiceCoachLabel => isArabic ? "القراءة الصوتية لشرح المدرب (TTS)" : "Voice Coach Narration (TTS)";
    public string ReduceMotionLabel => isArabic ? "تقليل الحركات والتأثيرات" : "Reduce Motion";
    public string GamesTournamentsTab => isArabic ? "البطولات" : "Tournaments";
    public string GlobalDailyPuzzleCta => isArabic ? "لغز اليوم العالمي (Lichess)" : "Lichess Global Daily Puzzle";
    public string SyzygyExactLabel => isArabic ? "جداول Syzygy المثالية" : "Syzygy 7-Piece Tablebase";
    public string QuickToolsHeader => isArabic ? "أدوات التطوير الذكية" : "Smart Training Tools";

    // ==================== Lotus Pro Features Strings ====================
    public string CrushingLinesBadge => isArabic ? "فخ قاتل" : "Crushing Trap";
    public string AllLinesTab => isArabic ? "كل التفريعات" : "All Lines";
    public string CrushingOnlyTab => isArabic ? "الفخاخ القاتلة" : "Crushing Traps";
    public string AdoptCustomMoveCta => isArabic ? "اعتماد في خطتي الخاصة" : "Adopt in My Repertoire";
    public string CustomMoveSavedBadge => isArabic ? "خطة مخصّصة" : "Custom Repertoire";
    public string ResetCourseCustomCta => isArabic ? "استعادة الخط الأساسي" : "Reset Custom Moves";
    public string MasteryScoreLabel => isArabic ? "نقاط الإتقان" : "Mastery";
    public string RankTestTitle => isArabic ? "اختبار ترقية الرتبة" : "Opening Rank Test";
    public string RankTestSub => isArabic ? "مراجعة مركّزة لتثبيت افتتاحياتك ورفع رتبتك." : "Focused repertoire exam to solidify lines and unlock ranks.";
    public string SectionCupTitle => isArabic ? "كأس الأساسيات الشامل" : "Foundations Section Cup";
    public string SectionCupSub => isArabic ? "اجمع تمارين الأساسيات في اختبار تطبيقي واحد ممتع." : "Combine all foundation concepts in one mastery challenge.";
    public string PhaseAccuracyTitle => isArabic ? "دقة مراحل المباراة" : "Phase Accuracy";
    public string OpeningPhase => isArabic ? "الافتتاح" : "Opening";
    public string MiddlegamePhase => isArabic ? "الوسط" : "Middlegame";
    public string EndgamePhase => isArabic ? "النهاية" : "Endgame";
    public string TheoryDeviationLabel => isArabic ? "انحراف عن النظرية" : "Deviated from Theory";
    public string StrongestWeaponLabel => isArabic ? "أقوى سلاح" : "Best Weapon";
    public string BiggestWeaknessLabel => isArabic ? "أكبر نقطة ضعف" : "Main Weakness";
    public string ExpectedGainLabel => isArabic ? "التحسن المتوقع في 90 يوماً" : "90-Day Projected Elo Gain";
    public string RivalsTitle => isArabic ? "أبرز المنافسين" : "Your Rivals";
    public string MotifAccuracyTitle => isArabic ? "دقة التكتيكات حسب النمط" : "Tactical Motif Accuracy";
    public string RarityFrameTitle => isArabic ? "إطار ندرة بطاقة اللاعب" : "Player Card Rarity";
    public string ForgivingStreakTitle => isArabic ? "تقويم الالتزام (آخر 30 يوماً)" : "30-Day Consistency Calendar";
    public string CopyPgnCta => isArabic ? "نسخ PGN" : "Copy PGN";
    public string CopiedBadge => isArabic ? "تم النسخ ✓" : "Copied ✓";

    // ==================== V5 Pro+ Multi-PV, Masters DB, Vision & Share ====================
    public string TopLinesHeader => isArabic ? "أفضل 3 خيارات للمحرك" : "Top 3 Engine Lines";
    public string MastersDbTab => isArabic ? "الأساتذة (Masters)" : "Masters DB";
    public string ClubDbTab => isArabic ? "اللاعبين" : "Club Explorer";
    public string BoardVisionTitle => isArabic ? "سرعة رؤية المربعات (30 ث)" : "30s Board Vision";
    public string BoardVisionSub => isArabic
        ? "اضغط على المربع المطلوب بأقصى سرعة لبناء قراءة لا شعورية للرقعة."
        : "Tap the target coordinate as fast as possible to build instant board intuition.";
    public string BlindfoldModeLabel => isArabic ? "التدريب الأعمى (إخفاء القطع)" : "Blindfold Mode (Hide Pieces)";
    public string SwitchToCoachPlayoutCta => isArabic ? "تدريب مع المدرب من هنا" : "Coach Playout from Here";
    public string ShareCardCta => isArabic ? "مشاركة الإنجاز" : "Share Progress";
    public string SharePgnCta => isArabic ? "مشاركة PGN" : "Share PGN";
    public string ImportPgnFileCta => isArabic ? "استيراد ملف .pgn" : "Import .pgn File";

    // ==================== V6 Ultimate Merge (Courses Path, ECO Encyclopedia, Badges, Heatmap) ====================
    public string EcoEncyclopediaTitle => isArabic ? "موسوعة الافتتاحيات (ECO)" : "ECO Openings Explorer";
    public string EcoEncyclopediaSub => isArabic
        ? "تصفح 3,864+ خطاً افتتاحياً مصنّفاً وأضف خطوطك المخصصة وتدرّب عليها."
        : "Browse 3,864+ classified ECO opening lines, create custom lines, and drill them.";
    public string CreateCustomLineCta => isArabic ? "+ إضافة خط مخصّص" : "+ New Custom Line";
    public string CoursePathTitle => isArabic ? "منهج التعلّم الشامل (14 فصلاً)" : "Guided 14-Chapter Path";
    public string CoursePathSub => isArabic
        ? "42 درساً تفاعلياً مع 5 نقاط تفتيش من القواعد الأساسية حتى الاستراتيجية."
        : "42 interactive lessons & 5 checkpoints from piece movement to strategy.";
    public string CheckpointBadge => isArabic ? "نقطة تفتيش" : "Checkpoint";
    public string AchievementsTitle => isArabic ? "الأوسمة والإنجازات" : "Achievement Badges";
    public string Heatmap16WeeksTitle => isArabic ? "خريطة النشاط (آخر 16 أسبوعاً)" : "16-Week Activity Heatmap";
    public string CategoryLabel(string cat) => cat switch
    {
        "open" => isArabic ? "مفتوحة (1.e4 e5)" : "Open Games",
        "semiOpen" => isArabic ? "نصف مفتوحة" : "Semi-Open",
        "closed" => isArabic ? "مغلقة (1.d4 d5)" : "Closed Games",
        "indian" => isArabic ? "الدفاعات الهندية" : "Indian Defenses",
        "flank" => isArabic ? "الأجنحة" : "Flank",
        "custom" => isArabic ? "خطوطي المخصصة" : "My Custom",
        _ => isArabic ? "الكل" : "All",
    };

    // ==================== V7 Lotus Pro Parity ====================
    public string FlashPositionsTitle => isArabic ? "تدريب الفلاش السريع" : "Flash Positions Trainer";
    public string FlashPositionsSub => isArabic
        ? "استدعاء فوري لنقلاتك المتقنة وخطوطك المخصصة خلال ثوانٍ."
        : "Rapid-recall flashcards from your mastered repertoire and custom lines.";
    public string PersonalNoteCta => isArabic ? "ملاحظتي الخاصة" : "Personal Note";
    public string PersonalNotePlaceholder => isArabic ? "اكتب فكرة الخط أو خطتك هنا..." : "Add your personal plan or reminder for this line...";
    public string BestWinsTitle => isArabic ? "أفضل انتصاراتك" : "Best Wins Showcase";
    public string LookbackAll => isArabic ? "كل الوقت" : "All Time";
    public string Lookback7d => isArabic ? "7 أيام" : "7d";
    public string Lookback30d => isArabic ? "30 يوماً" : "30d";
    public string Lookback90d => isArabic ? "90 يوماً" : "90d";
    public string MoveBreakdownTitle => isArabic ? "تصنيف النقلات والأداء" : "Move Breakdown & Performance";
    public string EstimatedPerfLabel => isArabic ? "الأداء المقدر" : "Est. Performance";
    public string SessionSummaryTitle => isArabic ? "ملخص الجلسة" : "Session Complete";
    public string ExportBackupCta => isArabic ? "تصدير نسخة احتياطية JSON" : "Export JSON Backup";
    public string ImportBackupCta => isArabic ? "استيراد نسخة احتياطية JSON" : "Import JSON Backup";
    public string BackupSuccessMsg => isArabic ? "تم حفظ واستعادة التقدم بنجاح!" : "Progress backup restored cleanly!";
    public string BackupInvalidMsg => isArabic ? "ملف النسخة الاحتياطية غير صالح." : "Invalid backup JSON file.";

    // ==================== V8 Master Upgrade ====================
    public string OpeningTreeTitle => isArabic ? "شجرة الافتتاحيات التفاعلية" : "Interactive Opening Tree";
    public string OpeningTreeSub => isArabic
        ? "استكشف التفريعات ونسب فوزك الحقيقية نقلة بنقلة من الرقعة."
        : "Explore ECO & repertoire branches + personal W/D/L% move by move.";
    public string ExternalEngineSectionTitle => isArabic ? "محرك UCI خارجي (Stockfish)" : "External UCI Engine (Stockfish)";
    public string ExternalEnginePathPlaceholder => isArabic ? "مسار ملف المحرك التنفيذي..." : "Path to UCI engine binary...";
    public string PickEngineBinaryCta => isArabic ? "اختيار ملف المحرك" : "Pick Binary";
    public string TestEngineCta => isArabic ? "فحص وربط المحرك" : "Test & Connect";
    public string EngineThreadsLabel => isArabic ? "خيوط المعالجة" : "CPU Threads";
    public string DailyReminderTitle => isArabic ? "تنبيه التدريب اليومي" : "Daily Streak Reminder";
    public string DailyReminderSub => isArabic
        ? "إشعار محلي يومي للحفاظ على سلسلة الأيام دون الحاجة للإنترنت."
        : "Offline native daily notification to keep your training streak alive.";
    public string ReminderTimeLabel => isArabic ? "ساعة التذكير" : "Reminder Hour";
    public string SendTestNotificationCta => isArabic ? "إرسال إشعار تجريبي" : "Send Test Notification";
    public string AdaptivePuzzlesLabel => isArabic ? "ألغاز تكيّفية حسب مستواك (Elo)" : "Adaptive Elo-Matched Puzzles";
}
