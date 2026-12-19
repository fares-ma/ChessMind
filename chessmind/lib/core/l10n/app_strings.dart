/// Bilingual localization strings for ChessMind (Arabic RTL & English LTR).
class AppStrings {
  const AppStrings(this.isArabic);

  final bool isArabic;

  static AppStrings of(bool isArabic) => AppStrings(isArabic);

  /// Wraps chess notation / scores with Unicode LRI..PDI so Arabic RTL never reverses them.
  static String bidiLtr(String value) => '\u2066$value\u2069';

  String get appTitle => isArabic ? 'عقل الشطرنج' : 'ChessMind';
  String get appSubtitle =>
      isArabic ? 'مدرّب الشطرنج الذكي' : 'Smart Chess Trainer';

  // Navigation tabs (official Lotus Chess 4.0.6 terminology)
  String get navHome => isArabic ? 'الرئيسية' : 'Home';
  String get navLearn => isArabic ? 'تعلّم' : 'Learn';
  String get navPlay => isArabic ? 'العب' : 'Play';
  String get navPuzzles => isArabic ? 'ألغاز' : 'Puzzles';
  String get navEndgames => isArabic ? 'نهايات' : 'Endgames';
  String get navReview => isArabic ? 'مباريات' : 'Games';
  String get navCourses => isArabic ? 'الدورة' : 'Course';
  String get navOpenings => isArabic ? 'الافتتاحيات' : 'Openings';
  String get navProfile => isArabic ? 'الملف الشخصي' : 'Profile';
  String get navSettings => isArabic ? 'الإعدادات' : 'Settings';

  // Engine badge
  String get engineStockfish => isArabic ? 'Stockfish 19' : 'Stockfish 19';
  String get engineDart => isArabic ? 'محرك Dart المحلي' : 'Local Dart Engine';

  // Home Dashboard
  String get welcomeTitle =>
      isArabic ? 'طوّر مستواك في الشطرنج كل يوم' : 'Sharpen Your Chess Every Day';
  String get welcomeDesc => isArabic
      ? 'العب ضد الذكاء الاصطناعي، تعلّم الافتتاحيات والكورسات، وحلّل مبارياتك بدقة.'
      : 'Play against AI, master openings & courses, and analyze your games.';
  String get startPlaying => isArabic ? 'ابدأ اللعب الآن' : 'Play Now';
  String get dailyPuzzle => isArabic ? 'لغز التحدي' : 'Featured Puzzle';
  String get solveNow => isArabic ? 'حل اللغز' : 'Solve Puzzle';
  String get puzzleRating => isArabic ? 'تصنيف الألغاز' : 'Puzzle Elo';
  String get streakLabel => isArabic ? 'السلسلة' : 'Streak';
  String get solvedLabel => isArabic ? 'محلولة' : 'Solved';
  String get endgamesMastered => isArabic ? 'النهايات' : 'Endgames';
  String get quickAccess => isArabic ? 'وصول سريع' : 'Quick Access';
  String get recentGames => isArabic ? 'المباريات المحفوظة' : 'Saved Games';
  String get noSavedGames => isArabic
      ? 'لا توجد مباريات محفوظة بعد. العب مباراة أو استورد PGN في المراجعة!'
      : 'No saved games yet. Play a game or import a PGN in Review!';
  String get tapToReview =>
      isArabic ? 'اضغط لمراجعة وتحليل المباراة' : 'Tap to analyze game';

  // Play Screen
  String get newGame => isArabic ? 'مباراة جديدة' : 'New Game';
  String get vsAi => isArabic ? 'ضد الذكاء الاصطناعي' : 'vs Stockfish AI';
  String get twoPlayers => isArabic ? 'لاعبان (محلي)' : '2 Players (Local)';
  String get selectSide => isArabic ? 'اختر لونك' : 'Choose Your Side';
  String get white => isArabic ? 'الأبيض' : 'White';
  String get black => isArabic ? 'الأسود' : 'Black';
  String get random => isArabic ? 'عشوائي' : 'Random';
  String get selectBot => isArabic ? 'اختر مستوى المنافس' : 'Select AI Level';
  String get timeControl => isArabic ? 'الوقت' : 'Time Control';
  String get unlimited => isArabic ? 'بدون وقت' : 'Unlimited';
  String get startGame => isArabic ? 'بدء المباراة' : 'Start Game';
  String get thinking => isArabic ? 'يفكّر...' : 'Thinking...';
  String get yourTurn => isArabic ? 'دورك' : 'Your Turn';
  String get whiteTurn => isArabic ? 'دور الأبيض' : 'White to Move';
  String get blackTurn => isArabic ? 'دور الأسود' : 'Black to Move';
  String get hint => isArabic ? 'تلميح' : 'Hint';
  String get undo => isArabic ? 'تراجع' : 'Undo';
  String get flip => isArabic ? 'اقلب' : 'Flip';
  String get resign => isArabic ? 'استسلام' : 'Resign';
  String get reviewGame => isArabic ? 'تحليل المباراة' : 'Review Game';
  String get playAgain => isArabic ? 'العب مجدداً' : 'Play Again';
  String get movesLabel => isArabic ? 'النقلات' : 'Moves';
  String get evalBar => isArabic ? 'شريط التقييم' : 'Eval Bar';

  // Game Outcomes
  String get checkmateWhiteWins =>
      isArabic ? 'كش مات! فاز الأبيض' : 'Checkmate! White Wins';
  String get checkmateBlackWins =>
      isArabic ? 'كش مات! فاز الأسود' : 'Checkmate! Black Wins';
  String get stalemateDraw =>
      isArabic ? 'تعادل (طريق مسدود - Stalemate)' : 'Draw by Stalemate';
  String get insufficientMaterialDraw =>
      isArabic ? 'تعادل لعدم كفاية القطع' : 'Draw by Insufficient Material';
  String get repetitionDraw =>
      isArabic ? 'تعادل بتكرار الوضعية' : 'Draw by Repetition';
  String get fiftyMoveDraw =>
      isArabic ? 'تعادل بقاعدة الـ 50 نقلة' : 'Draw by 50-Move Rule';
  String get timeoutWhiteWins =>
      isArabic ? 'انتهى الوقت! فاز الأبيض' : 'Time Out! White Wins';
  String get timeoutBlackWins =>
      isArabic ? 'انتهى الوقت! فاز الأسود' : 'Time Out! Black Wins';
  String get resignedWhiteWins =>
      isArabic ? 'استسلم الأسود — فاز الأبيض' : 'Black Resigned — White Wins';
  String get resignedBlackWins =>
      isArabic ? 'استسلم الأبيض — فاز الأسود' : 'White Resigned — Black Wins';

  // Puzzles Screen & Pro Mode
  String get allThemes => isArabic ? 'الكل' : 'All';
  String get puzzleSolved => isArabic ? 'أحسنت! لغز صحيح' : 'Solved! Great move';
  String get wrongMove =>
      isArabic ? 'نقلة غير صحيحة — حاول مجدداً' : 'Incorrect move — try again';
  String get findBestMoveWhite =>
      isArabic ? 'ابحث عن أفضل نقلة للأبيض' : 'Find the best move for White';
  String get findBestMoveBlack =>
      isArabic ? 'ابحث عن أفضل نقلة للأسود' : 'Find the best move for Black';
  String get showSolution => isArabic ? 'الحل' : 'Solution';
  String get retry => isArabic ? 'إعادة' : 'Retry';
  String get nextPuzzle => isArabic ? 'اللغز التالي' : 'Next Puzzle';
  String get solvedBadge => isArabic ? 'تم الحل' : 'Solved';
  String get puzzleRush => isArabic ? 'تحدي السرعة' : 'Puzzle Rush';
  String get puzzleRushDesc => isArabic
      ? 'حل أكبر عدد من الألغاز خلال 3 دقائق بحد أقصى 3 أخطاء'
      : 'Solve as many puzzles as possible in 3 minutes with 3 strikes';
  String get puzzleRushStart => isArabic ? 'ابدأ تحدي السرعة' : 'Start Puzzle Rush';
  String get puzzleRushBestLabel => isArabic ? 'أفضل رقم' : 'Best Score';
  String get strikesLeft => isArabic ? 'المحاولات المتبقية' : 'Strikes';
  String get timeLeft => isArabic ? 'الوقت المتبقي' : 'Time Left';
  String get nearMyElo => isArabic ? 'حسب مستواي' : 'Near My Elo';
  String get allRatings => isArabic ? 'كل التصنيفات' : 'All Ratings';
  String get tacticalThemes => isArabic ? 'أنماط التكتيك' : 'Tactical Themes';
  String get ratingBracket => isArabic ? 'فئة التصنيف' : 'Rating Tier';
  String get searchOpeningsHint =>
      isArabic ? 'ابحث في +3500 افتتاحية...' : 'Search 3,500+ openings...';
  String get openingsLibraryCount =>
      isArabic ? 'مكتبة الافتتاحيات' : 'Openings Library';
  String get puzzlesLibraryCount =>
      isArabic ? 'مكتبة الألغاز' : 'Puzzles Library';

  String themeLabel(String theme) {
    switch (theme) {
      case 'mateIn1':
        return isArabic ? 'مات في 1' : 'Mate in 1';
      case 'mateIn2':
        return isArabic ? 'مات في 2' : 'Mate in 2';
      case 'mateIn3':
        return isArabic ? 'مات في 3' : 'Mate in 3';
      case 'fork':
        return isArabic ? 'الشوكة' : 'Fork';
      case 'pin':
        return isArabic ? 'التثبيت' : 'Pin';
      case 'skewer':
        return isArabic ? 'الطعن التكتيكي' : 'Skewer';
      case 'discoveredAttack':
        return isArabic ? 'هجوم مكشوف' : 'Discovered Attack';
      case 'sacrifice':
        return isArabic ? 'تضحية' : 'Sacrifice';
      case 'deflection':
        return isArabic ? 'إبعاد المدافع' : 'Deflection';
      case 'backRank':
      case 'backRankMate':
        return isArabic ? 'مات الصف الخلفي' : 'Back Rank Mate';
      case 'trappedPiece':
        return isArabic ? 'قطعة محاصرة' : 'Trapped Piece';
      case 'endgame':
        return isArabic ? 'تكتيك النهايات' : 'Endgame Tactics';
      case 'attraction':
        return isArabic ? 'الجذب التكتيكي' : 'Attraction';
      case 'clearance':
        return isArabic ? 'إخلاء المسار' : 'Clearance';
      case 'hangingPiece':
        return isArabic ? 'قطعة معلّقة' : 'Hanging Piece';
      case 'interference':
        return isArabic ? 'التدخل وقطع الخط' : 'Interference';
      case 'kingsideAttack':
        return isArabic ? 'هجوم جناح الملك' : 'Kingside Attack';
      case 'opening':
        return isArabic ? 'تكتيك الافتتاح' : 'Opening Tactics';
      case 'promotion':
        return isArabic ? 'تكتيك الترقية' : 'Promotion';
      case 'quietMove':
        return isArabic ? 'نقلة هادئة حاسمة' : 'Quiet Move';
      case 'smotheredMate':
        return isArabic ? 'المات المخنوق' : 'Smothered Mate';
      case 'xRayAttack':
        return isArabic ? 'هجوم الأشعة' : 'X-Ray Attack';
      case 'zugzwang':
        return isArabic ? 'الزوغزوانغ (إجبار)' : 'Zugzwang';
      case 'doubleCheck':
        return isArabic ? 'كش مزدوج' : 'Double Check';
      default:
        return theme;
    }
  }

  // Courses & Learning Path
  String get coursesTitle => isArabic ? 'مسار التعلّم' : 'Course Path';
  String get coursesSubtitle => isArabic
      ? 'تعلّم الشطرنج خطوة بخطوة من الأساسيات حتى الاحتراف'
      : 'Master chess step-by-step from fundamentals to mastery';
  String get checkpointLabel => isArabic ? 'نقطة تفتيش' : 'Checkpoint';
  String get lessonCompleted => isArabic ? 'مكتمل' : 'Completed';
  String get startLesson => isArabic ? 'ابدأ الدرس' : 'Start Lesson';
  String get continueCourse => isArabic ? 'أكمل مسار التعلّم' : 'Continue Course';
  String get nextStep => isArabic ? 'الخطوة التالية' : 'Next Step';
  String get tryMovePrompt => isArabic ? 'نفّذ النقلة على الرقعة' : 'Play the move on the board';
  String get lessonStepCorrect =>
      isArabic ? 'نقلة ممتازة! خطوة صحيحة' : 'Excellent! Step completed';
  String get lessonStepWrong =>
      isArabic ? 'ليست هذه النقلة — استخدم التلميح أو أعد المحاولة' : 'Not that move — try a hint or retry';
  String get checkpointPassed =>
      isArabic ? 'مبارك! اجتزت نقطة التفتيش بنجاح' : 'Awesome! Checkpoint passed!';
  String get chapterProgress => isArabic ? 'تقدم الفصل' : 'Chapter Progress';

  // Openings & Flash Trainer (official Lotus Chess 4.0.6 terminology)
  String get openingsTitle => isArabic ? 'الافتتاحيات' : 'Openings';
  String get explorerTab => isArabic ? 'الخطوط' : 'Variations';
  String get repertoireTab => isArabic ? 'الدورة' : 'Course';
  String get flashModeTab => isArabic ? 'تمرين' : 'Drill';
  String get whiteRepertoire => isArabic ? 'افتتاحيات الأبيض' : 'White Repertoire';
  String get blackRepertoire => isArabic ? 'افتتاحيات الأسود' : 'Black Repertoire';
  String get addToRepertoire => isArabic ? 'أضف لافتتاحياتي' : 'Add to Repertoire';
  String get removeFromRepertoire => isArabic ? 'إزالة من افتتاحياتي' : 'Remove';
  String get dueCardsLabel => isArabic ? 'بطاقات مستحقة اليوم' : 'Due Today';
  String get startFlashSession => isArabic ? 'ابدأ جلسة الفلاش' : 'Start Flash Session';
  String get noDueCards =>
      isArabic ? 'راجعت كل بطاقاتك المستحقة اليوم!' : 'All due repertoire cards reviewed!';
  String get cardMastery => isArabic ? 'نسبة الإتقان' : 'Mastery';
  String get repertoireIdeas => isArabic ? 'الفكرة الاستراتيجية والفخ' : 'Key Idea & Trap';
  String get openingDetected => isArabic ? 'الافتتاح المكتشف' : 'Opening';
  String get practiceAllCards => isArabic ? 'تدرّب على كل الخطوط' : 'Practice All Lines';
  String get customLine => isArabic ? 'خط مخصص' : 'Custom Line';
  String get playLine => isArabic ? 'شغّل الخط' : 'Play Line';

  // Endgames Screen
  String get endgamesTitle => isArabic ? 'مدرّب النهايات' : 'Endgame Trainer';
  String get endgamesSubtitle => isArabic
      ? 'أتقن النهايات الحاسمة باللعب العملي ضد المحرك'
      : 'Master essential endgames against the engine';
  String get objective => isArabic ? 'الهدف' : 'Objective';
  String get coachingTip => isArabic ? 'نصيحة المدرب' : 'Coaching Tip';
  String get mastered => isArabic ? 'مُتقَن' : 'Mastered';
  String get goalWin => isArabic ? 'تحقيق الفوز' : 'Win';
  String get goalDraw => isArabic ? 'تحقيق التعادل' : 'Hold Draw';
  String get drillSuccessWin =>
      isArabic ? 'ممتاز! حققت الفوز وأتقنت النهاية!' : 'Excellent! Endgame Won!';
  String get drillSuccessDraw =>
      isArabic ? 'رائع! انتزعت التعادل بنجاح!' : 'Great defense! Draw held!';
  String get drillFailed =>
      isArabic ? 'لم يكتمل الهدف — أعد المحاولة' : 'Goal missed — try again';
  String get restartDrill => isArabic ? 'إعادة التمرين' : 'Restart Drill';
  String get nextDrill => isArabic ? 'التمرين التالي' : 'Next Drill';

  String endgameCategoryLabel(String cat) {
    switch (cat) {
      case 'basicMates':
        return isArabic ? 'الماتات الأساسية' : 'Basic Checkmates';
      case 'pawnEndgames':
        return isArabic ? 'نهايات البيادق' : 'Pawn Endgames';
      case 'rookEndgames':
        return isArabic ? 'نهايات الرخاخ' : 'Rook Endgames';
      case 'minorPieces':
        return isArabic ? 'نهايات القطع الخفيفة' : 'Minor Piece Endgames';
      case 'queenEndgames':
        return isArabic ? 'نهايات الوزير' : 'Queen Endgames';
      default:
        return cat;
    }
  }

  // Review Screen, Voice Coach & Online Import
  String get importPgn => isArabic ? 'استيراد PGN' : 'Import PGN';
  String get analyzeNow => isArabic ? 'تحليل المباراة' : 'Analyze Game';
  String get analyzingPly => isArabic ? 'جاري التحليل' : 'Analyzing';
  String get whiteAccuracy => isArabic ? 'دقة الأبيض' : 'White Accuracy';
  String get blackAccuracy => isArabic ? 'دقة الأسود' : 'Black Accuracy';
  String get pastePgnHint => isArabic
      ? 'ألصق نص الـ PGN هنا (مثلاً: 1. e4 e5 2. Nf3 ...)'
      : 'Paste PGN text here (e.g., 1. e4 e5 2. Nf3 ...)';
  String get loadSampleGame =>
      isArabic ? 'مباريات كلاسيكية للتجربة' : 'Classic Master Games';
  String get loadSavedGame =>
      isArabic ? 'من مبارياتك المحفوظة' : 'From Saved Games';
  String get invalidPgn => isArabic
      ? 'تعذّر قراءة الـ PGN أو لم يحتوِ على نقلات صحيحة'
      : 'Could not parse valid moves from PGN';
  String get bestMoveLabel => isArabic ? 'الأفضل' : 'Best';
  String get coachExplanation => isArabic ? 'شرح المدرب الذكي' : 'Smart Coach Explanation';
  String get voiceCoach => isArabic ? 'المعلّق الصوتي للمدرب' : 'Voice Coach Commentary';
  String get voiceAutoRead => isArabic ? 'قراءة الشرح تلقائياً' : 'Auto-Read Explanations';
  String get speakExplanation => isArabic ? 'استمع للشرح' : 'Listen';
  String get stopSpeaking => isArabic ? 'إيقاف الصوت' : 'Stop Voice';
  String get retryMistakes => isArabic ? 'أعد لعب أخطائك' : 'Retry My Mistakes';
  String get retryMistakesDone =>
      isArabic ? 'ممتاز! صححت كل أخطاء المباراة' : 'Great! All mistakes corrected!';
  String get noMistakesFound =>
      isArabic ? 'لم تُرصد أخطاء كبيرة في هذه المباراة!' : 'No mistakes or blunders found in this game!';
  String get importOnline => isArabic ? 'استيراد أونلاين' : 'Online Import';
  String get lichessTab => 'Lichess';
  String get chessComTab => 'Chess.com';
  String get pgnPasteTab => isArabic ? 'لصق PGN' : 'Paste PGN';
  String get usernameHint => isArabic ? 'اسم المستخدم' : 'Username';
  String get fetchGames => isArabic ? 'جلب المباريات' : 'Fetch Games';
  String get fetchingGames => isArabic ? 'جاري جلب المباريات...' : 'Fetching games...';
  String get noOnlineGamesFound =>
      isArabic ? 'لم يتم العثور على مباريات لهذا الحساب' : 'No recent games found for this user';
  String get onlineImportError => isArabic
      ? 'تعذّر الاتصال أو اسم المستخدم غير صحيح'
      : 'Network error or username not found';
  String get analyzeThisGame => isArabic ? 'تحليل هذه المباراة' : 'Analyze';

  String classificationLabel(String key) {
    switch (key) {
      case 'brilliant':
        return isArabic ? 'نقلة عبقرية' : 'Brilliant Move';
      case 'great':
        return isArabic ? 'نقلة حاسمة' : 'Great Move';
      case 'best':
        return isArabic ? 'أفضل نقلة' : 'Best Move';
      case 'good':
        return isArabic ? 'نقلة جيدة' : 'Good Move';
      case 'book':
        return isArabic ? 'نقلة افتتاحية' : 'Book Move';
      case 'inaccuracy':
        return isArabic ? 'عدم دقة' : 'Inaccuracy';
      case 'mistake':
        return isArabic ? 'خطأ' : 'Mistake';
      case 'blunder':
        return isArabic ? 'خطأ فادح' : 'Blunder';
      default:
        return key;
    }
  }

  // Profile, Ranks & Streak Calendar (official Lotus Chess 4.0.6 terminology)
  String get profileTitle => isArabic ? 'الملف الشخصي' : 'Profile';
  String get currentRank => isArabic ? 'الرتبة الحالية' : 'Current Rank';
  String get nextRank => isArabic ? 'الرتبة القادمة' : 'Next Rank';
  String get totalXp => isArabic ? 'مجموع النقاط XP' : 'Total XP';
  String get dailyStreak => isArabic ? 'أيام متتالية' : 'Daily Streak';
  String get longestStreak => isArabic ? 'أطول سلسلة' : 'Longest Streak';
  String get activeDays => isArabic ? 'الأيام النشطة' : 'Active Days';
  String get streakCalendarTitle =>
      isArabic ? 'تقويم النشاط (آخر 16 أسبوعاً)' : 'Activity Heatmap (Last 16 Weeks)';
  String get achievementsTitle => isArabic ? 'الشارات والإنجازات' : 'Achievements & Badges';
  String get unlockedLabel => isArabic ? 'مفتوحة' : 'Unlocked';
  String get lockedLabel => isArabic ? 'مقفلة' : 'Locked';
  String get skillBreakdown => isArabic ? 'تفاصيل مستواك' : 'Skill Breakdown';

  // Settings Screen
  String get language => isArabic ? 'اللغة' : 'Language';
  String get arabic => 'العربية';
  String get english => 'English';
  String get appearance => isArabic ? 'المظهر' : 'Appearance';
  String get darkTheme => isArabic ? 'داكن' : 'Dark';
  String get lightTheme => isArabic ? 'فاتح' : 'Light';
  String get systemTheme => isArabic ? 'النظام' : 'System';
  String get boardTheme => isArabic ? 'لون الرقعة' : 'Board Theme';
  String get pieceSet => isArabic ? 'شكل القطع' : 'Piece Set';
  String get soundEffects => isArabic ? 'المؤثرات الصوتية' : 'Sound Effects';
  String get hapticFeedback => isArabic ? 'الاهتزاز التفاعلي' : 'Haptic Feedback';
  String get showCoordinates => isArabic ? 'إحداثيات الرقعة' : 'Board Coordinates';
  String get showEvalBar =>
      isArabic ? 'شريط التقييم أثناء اللعب' : 'Show Eval Bar in Play';
  String get clearProgress => isArabic ? 'إعادة ضبط الإحصائيات' : 'Reset Stats';
  String get clearProgressConfirm => isArabic
      ? 'هل تريد مسح سجل الألغاز والنهايات والكورسات والمباريات المحفوظة؟'
      : 'Clear solved puzzles, courses, endgame mastery, and saved games?';
  String get cancel => isArabic ? 'إلغاء' : 'Cancel';
  String get confirm => isArabic ? 'تأكيد' : 'Confirm';
  String get delete => isArabic ? 'حذف' : 'Delete';
  String get load => isArabic ? 'تحميل' : 'Load';
  String get backupCopied => isArabic ? 'تم نسخ رمز النسخة الاحتياطية!' : 'Backup JSON copied to clipboard!';
  String get backupRestored => isArabic ? 'تمت استعادة كامل تقدمك بنجاح!' : 'Progress restored successfully!';
  String get backupInvalid => isArabic ? 'نص النسخة الاحتياطية غير صالح' : 'Invalid backup JSON format';
  String get pasteBackupHint => isArabic ? 'ألصق نص النسخة الاحتياطية JSON هنا...' : 'Paste exported backup JSON here...';
  String get humanStatsTitle => isArabic ? 'إحصائيات اللاعبين الحقيقية' : 'Real Human Stats';
  String get gamesCountLabel => isArabic ? 'مباراة' : 'games';
  String get avgEloLabel => isArabic ? 'متوسط Elo' : 'Avg Elo';
  String get offlineStatsBadge => isArabic ? 'إحصائيات محلية' : 'Offline Stats';
  String get ratingBandAll => isArabic ? 'الكل' : 'All';
  String get ratingBandU1400 => '<1400';
  String get ratingBandMid => '1400–1900';
  String get ratingBandMaster => '1900+';
  String get liveLichessBadge => isArabic ? 'Lichess مباشر' : 'Live Lichess';
  String get mastersDbLabel => isArabic ? 'الأساتذة GM' : 'Masters';
  String get lichessDbLabel => isArabic ? 'لاعبو Lichess' : 'Lichess';
  String get lichessTokenLabel => isArabic ? 'مفتاح Lichess API (اختياري للمستكشف المباشر)' : 'Lichess API Token (Optional Live Explorer)';
  String get lichessTokenHint => isArabic ? 'ألصق رمز lip_... المجاني من Lichess' : 'Paste free lip_... token from Lichess';
  String get cloudEvalEnabled => isArabic ? 'تقييم Lichess السحابي (عمق 40–60)' : 'Lichess Cloud Eval (Depth 40-60)';
  String get cloudEvalBadge => isArabic ? 'تقييم سحابي' : 'Cloud Eval';
  String get topEngineLines => isArabic ? 'أفضل 3 نقلات مقترحة' : 'Top 3 Suggested Moves';
  String get depthLabel => isArabic ? 'عمق' : 'Depth';
  String get lichessDailyPuzzle => isArabic ? 'لغز Lichess اليومي المباشر' : 'Lichess Live Daily Puzzle';
  String get liveDailyBadge => isArabic ? 'مباشر' : 'Live';
  String get syncBackupTitle => isArabic ? 'مزامنة التقدم بين الآيفون والتابلت' : 'Cross-Device Sync (iPhone ↔ Tablet)';
  String get syncBackupDesc => isArabic
      ? 'انسخ ملف التقدم الاحتياطي والصقه في جهازك الآخر لمزامنة كل إنجازاتك.'
      : 'Export your progress backup and paste it on your other device.';
  String get exportProgress => isArabic ? 'تصدير ونسخ التقدم' : 'Export & Copy Backup';
  String get importProgress => isArabic ? 'استيراد التقدم' : 'Import Backup';
  String get engineInfo => isArabic ? 'معلومات المحرك' : 'Engine Status';
}
