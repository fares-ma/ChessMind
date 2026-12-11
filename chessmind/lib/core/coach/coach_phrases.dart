/// Shared coach phrases in the three registers (simplified Fusha, Egyptian
/// colloquial, English), so every screen speaks with the same voice.
///
/// Rules for writing lines here:
/// * Fusha: short, simple, fully Arabic (chess notation such as `Bxf6` is the
///   only Latin text allowed, wrapped with [san]).
/// * Egyptian: natural spoken Cairene ("برافو! كده صح", "جرّب تاني").
/// * English: unchanged from the original UI wording where one existed.
/// * Never state anything the caller has not verified — templates only take
///   facts (pieces, moves, counts) as parameters.
library;

import 'package:dartchess/dartchess.dart';

import '../storage/app_storage.dart';
import 'coach_text.dart';

/// One coach line in the three registers.
class CoachLine {
  const CoachLine({required this.fusha, this.egy, required this.en});

  final String fusha;

  /// Egyptian colloquial; falls back to [fusha] when null.
  final String? egy;
  final String en;

  String of(AppSettings s) => coachText(s, fusha: fusha, egy: egy, en: en);

  String inRegister(CoachRegister r) =>
      coachTextFor(r, fusha: fusha, egy: egy, en: en);

  /// Every variant (for tests / audits).
  List<String> get arabicVariants => [fusha, ?egy];
}

/// Wraps chess notation in left-to-right marks so `Rxd1#` / `Bxf6+` keep
/// their shape inside right-to-left Arabic text (Flutter's text layout
/// does not honour the Unicode isolate characters; LRM marks do).
String san(String s) => '\u200E$s\u200E';

/// "+12 XP" that keeps its order inside right-to-left text.
String xpLabel(int xp) => '\u200E+$xp XP\u200E';

/// Arabic count of moves with correct agreement ("نقلة واحدة", "نقلتين",
/// "3 نقلات", "11 نقلة").
String _arMoves(int n) {
  if (n == 1) return 'نقلة واحدة';
  if (n == 2) return 'نقلتين';
  if (n >= 3 && n <= 10) return '$n نقلات';
  return '$n نقلة';
}

String _enMoves(int n) => n == 1 ? 'one move' : '$n moves';

/// Piece names per register.
String pieceName(Role r, CoachRegister reg) => switch (reg) {
      CoachRegister.english => switch (r) {
          Role.king => 'king',
          Role.queen => 'queen',
          Role.rook => 'rook',
          Role.bishop => 'bishop',
          Role.knight => 'knight',
          Role.pawn => 'pawn',
        },
      CoachRegister.fusha => switch (r) {
          Role.king => 'الملك',
          Role.queen => 'الوزير',
          Role.rook => 'الرخ',
          Role.bishop => 'الفيل',
          Role.knight => 'الحصان',
          Role.pawn => 'البيدق',
        },
      CoachRegister.egyptian => switch (r) {
          Role.king => 'الملك',
          Role.queen => 'الوزير',
          Role.rook => 'الطابية',
          Role.bishop => 'الفيل',
          Role.knight => 'الحصان',
          Role.pawn => 'العسكري',
        },
    };

/// "your knight" per register.
String yourPiece(Role r, CoachRegister reg) => switch (reg) {
      CoachRegister.english => 'your ${pieceName(r, reg)}',
      CoachRegister.fusha => switch (r) {
          Role.king => 'ملكك',
          Role.queen => 'وزيرك',
          Role.rook => 'رخّك',
          Role.bishop => 'فيلك',
          Role.knight => 'حصانك',
          Role.pawn => 'بيدقك',
        },
      CoachRegister.egyptian => switch (r) {
          Role.king => 'ملكك',
          Role.queen => 'وزيرك',
          Role.rook => 'الطابية بتاعتك',
          Role.bishop => 'فيلك',
          Role.knight => 'حصانك',
          Role.pawn => 'العسكري بتاعك',
        },
    };

/// "the opponent's queen" per register.
String enemyPiece(Role r, CoachRegister reg) => switch (reg) {
      CoachRegister.english => "your opponent's ${pieceName(r, reg)}",
      CoachRegister.fusha => '${pieceName(r, reg)} الخصم'.replaceFirst('ال', ''),
      CoachRegister.egyptian => switch (r) {
          Role.rook => 'طابية الخصم',
          Role.pawn => 'عسكري الخصم',
          _ => '${pieceName(r, reg).replaceFirst('ال', '')} الخصم',
        },
    };

/// Egyptian piece names that are grammatically feminine ("الطابية").
bool _egyFem(Role r) => r == Role.rook;

abstract final class CoachPhrases {
  // ------------------------------------------------------------ feedback
  static const wellDone = CoachLine(
    fusha: 'أحسنت!',
    egy: 'برافو! كده صح',
    en: 'Well done!',
  );
  static const solvedWithHelp = CoachLine(
    fusha: 'حللته بمساعدة — جرّب التالي دون تلميح.',
    egy: 'حلّيته بمساعدة — جرّب اللي بعده من غير تلميح.',
    en: 'Solved with help — try the next one unaided.',
  );
  static const solutionShown = CoachLine(
    fusha: 'هذا هو الحل — جرّب اللغز التالي',
    egy: 'ده الحل — جرّب اللغز اللي بعده',
    en: 'Here is the solution — try the next one',
  );
  static const solvedWithHelpShort = CoachLine(
    fusha: 'حُلّ بمساعدة',
    egy: 'اتحلّ بمساعدة',
    en: 'Solved with help',
  );
  static const solutionShownShort = CoachLine(
    fusha: 'تم عرض الحل',
    egy: 'ده الحل',
    en: 'Solution shown',
  );
  static const notQuite = CoachLine(
    fusha: 'نقلة غير صحيحة — حاول مجددًا',
    egy: 'مش هي دي — جرّب تاني',
    en: 'Not quite — try again',
  );
  static const tryAgain = CoachLine(
    fusha: 'حاول مجددًا',
    egy: 'جرّب تاني',
    en: 'Try again',
  );
  static const notTheSolution = CoachLine(
    fusha: 'ليست هذه نقلة الحل. حاول مجددًا.',
    egy: 'دي مش نقلة الحل. جرّب تاني.',
    en: "That's not the solution move. Try again.",
  );
  static const checkingReply = CoachLine(
    fusha: 'نتحقق من رد الخصم…',
    egy: 'بنشوف الخصم هيرد إزاي…',
    en: "Checking your opponent's reply…",
  );
  static const noHint = CoachLine(
    fusha: 'لا يتوفر تلميح الآن.',
    egy: 'مفيش تلميح دلوقتي.',
    en: 'No hint available right now.',
  );
  static const findingHint = CoachLine(
    fusha: 'جارٍ البحث عن تلميح…',
    egy: 'بدوّر على تلميح…',
    en: 'Finding a hint…',
  );
  static const engineThinking = CoachLine(
    fusha: 'المحرك يفكّر…',
    egy: 'المحرك بيفكّر…',
    en: 'Engine is thinking…',
  );
  static const playArrowMove = CoachLine(
    fusha: 'العب النقلة التي يشير إليها السهم الأخضر.',
    egy: 'العب النقلة اللي السهم الأخضر بيشاور عليها.',
    en: 'Play the move shown by the green arrow.',
  );
  static const notKeyMove = CoachLine(
    fusha: 'ليست النقلة المفتاحية — فكّر مجددًا أو اطلب تلميحًا.',
    egy: 'مش دي النقلة المهمة — فكّر تاني أو خد تلميح.',
    en: 'Not the key move — look again or take a hint.',
  );
  static const moveHighlightedPiece = CoachLine(
    fusha: 'حرّك القطعة المحدّدة.',
    egy: 'حرّك القطعة اللي عليها علامة.',
    en: 'Move the highlighted piece.',
  );
  static const tooManyMoves = CoachLine(
    fusha: 'نقلات أكثر من اللازم — حاول مجددًا من البداية.',
    egy: 'نقلات أكتر من اللازم — جرّب تاني من الأول.',
    en: 'Too many moves — try again from the start.',
  );
  static const quizWrong = CoachLine(
    fusha: 'ليست الإجابة الصحيحة — حاول مجددًا.',
    egy: 'مش دي الإجابة — جرّب تاني.',
    en: 'Not the right answer — try again.',
  );
  static const mistakeInEndgame = CoachLine(
    fusha: 'نقلتك الأخيرة كانت خطأ. شاهد السبب أو ارجع والعب نقلة أفضل.',
    egy: 'نقلتك اللي فاتت كانت غلط. شوف السبب أو ارجع والعب نقلة أحسن.',
    en: 'Your last move was a mistake. See why or go back and play a better move.',
  );
  static const showWhy = CoachLine(
    fusha: 'أظهر السبب',
    egy: 'وريني ليه',
    en: 'Show why',
  );
  static const goBackAndRetry = CoachLine(
    fusha: 'ارجع وحاول مجددًا',
    egy: 'ارجع وجرّب تاني',
    en: 'Go back and try again',
  );
  static const showNextMove = CoachLine(
    fusha: 'أظهر النقلة التالية',
    egy: 'وريني النقلة اللي بعدها',
    en: 'Show next move',
  );
  static const showWhyTitle = CoachLine(
    fusha: 'السهم يوضح رد الخصم على نقلتك.',
    egy: 'السهم بيوريك رد الخصم على نقلتك.',
    en: "The arrow shows your opponent's reply to your move.",
  );

  // -------------------------------------------------------- graded hints
  static const ideaMateInOne = CoachLine(
    fusha: 'الفكرة: يوجد كش مات في نقلة واحدة.',
    egy: 'الفكرة: فيه كش مات في نقلة واحدة.',
    en: 'Idea: there is a checkmate in one move.',
  );
  static CoachLine ideaLineMate(int k) => CoachLine(
        fusha: 'الفكرة: الحل ينتهي بكش مات خلال ${_arMoves(k)}.',
        egy: 'الفكرة: الحل بيخلص بكش مات في ${_arMoves(k)}.',
        en: 'Idea: the solution ends in checkmate in ${_enMoves(k)}.',
      );
  static CoachLine ideaEngineMate(int k) => CoachLine(
        fusha: 'الفكرة: المحرك يجد كش مات إجباريًا خلال ${_arMoves(k)}.',
        egy: 'الفكرة: المحرك شايف كش مات إجباري في ${_arMoves(k)}.',
        en: 'Idea: the engine sees a forced mate in ${_enMoves(k)}.',
      );
  static const ideaCheck = CoachLine(
    fusha: 'الفكرة: ابدأ بكش.',
    egy: 'الفكرة: ابدأ بكش.',
    en: 'Idea: start with a check.',
  );
  static const ideaUndefended = CoachLine(
    fusha: 'الفكرة: هناك قطعة للخصم غير محمية.',
    egy: 'الفكرة: فيه قطعة للخصم مش محمية.',
    en: "Idea: one of your opponent's pieces is undefended.",
  );
  static const ideaCapture = CoachLine(
    fusha: 'الفكرة: الحل يبدأ بأخذ قطعة.',
    egy: 'الفكرة: الحل بيبدأ إنك تاخد قطعة.',
    en: 'Idea: the solution starts with a capture.',
  );
  static const ideaPromotion = CoachLine(
    fusha: 'الفكرة: أحد بيادقك يستطيع الترقية.',
    egy: 'الفكرة: فيه عسكري عندك يقدر يترقّى.',
    en: 'Idea: one of your pawns can promote.',
  );
  static CoachLine ideaAttack(Role r) => CoachLine(
        fusha: 'الفكرة: هاجم ${enemyPiece(r, CoachRegister.fusha)}.',
        egy: 'الفكرة: هاجم ${enemyPiece(r, CoachRegister.egyptian)}.',
        en: 'Idea: attack ${enemyPiece(r, CoachRegister.english)}.',
      );
  static CoachLine ideaRoute(int n) => CoachLine(
        fusha: 'الفكرة: أقصر طريق إلى المربع يحتاج ${_arMoves(n)}.',
        egy: 'الفكرة: أقصر طريق للمربع محتاج ${_arMoves(n)}.',
        en: 'Idea: the shortest route to the square takes ${_enMoves(n)}.',
      );
  static CoachLine ideaPlan(String tipFusha, String tipEn) => CoachLine(
        fusha: 'تذكّر الخطة: $tipFusha',
        egy: 'افتكر الخطة: $tipFusha',
        en: 'Remember the plan: $tipEn',
      );
  static const ideaNeutral = CoachLine(
    fusha: 'فكّر أولًا: ما كل الكشوش والأخذات والتهديدات المتاحة لك؟',
    egy: 'فكّر الأول: إيه كل الكشّات والأخد والتهديدات اللي قدامك؟',
    en: 'First, list every check, capture and threat you have.',
  );
  static CoachLine ideaTheme(String titleAr, String teachAr, String? egyLine,
          String titleEn, String teachEn) =>
      CoachLine(
        fusha: 'فكرة اللغز: $titleAr. $teachAr',
        egy: 'فكرة اللغز: $titleAr. ${egyLine ?? teachAr}',
        en: 'Puzzle idea: $titleEn. $teachEn',
      );
  static CoachLine hintPiece(Role r) => CoachLine(
        fusha: 'حرّك ${pieceName(r, CoachRegister.fusha)} المحاط بالدائرة.',
        egy:
            'حرّك ${pieceName(r, CoachRegister.egyptian)} اللي ${_egyFem(r) ? 'عليها' : 'عليه'} الدايرة.',
        en: 'Move the circled ${pieceName(r, CoachRegister.english)}.',
      );
  static CoachLine hintMove(String moveSan) => CoachLine(
        fusha: 'النقلة هي ${san(moveSan)}.',
        egy: 'النقلة هي ${san(moveSan)}.',
        en: 'The move is $moveSan.',
      );

  // --------------------------------------------------- wrong-move feedback
  static CoachLine refuteMate(String w, String r) => CoachLine(
        fusha: 'بعد نقلتك ${san(w)}، يستطيع الخصم أن يعطي كش مات فورًا بـ ${san(r)}.',
        egy: 'بعد ${san(w)}، الخصم يقدر يديك كش مات على طول بـ ${san(r)}.',
        en: 'After $w, your opponent can checkmate at once with $r.',
      );
  static CoachLine refuteFreeCapture(String w, String r, Role p) => CoachLine(
        fusha:
            'بعد نقلتك ${san(w)}، يستطيع الخصم أخذ ${yourPiece(p, CoachRegister.fusha)} بـ ${san(r)} دون مقابل، لأنه غير محمي.',
        egy:
            'بعد ${san(w)}، الخصم يقدر ياخد ${yourPiece(p, CoachRegister.egyptian)} ببلاش بـ ${san(r)}، عشان ${_egyFem(p) ? 'مش محمية' : 'مش محمي'}.',
        en:
            'After $w, your opponent can take ${yourPiece(p, CoachRegister.english)} for free with $r — it is undefended.',
      );
  static CoachLine refuteCapture(String w, String r, Role p) => CoachLine(
        fusha:
            'بعد نقلتك ${san(w)}، يرد الخصم بـ ${san(r)} ويأخذ ${yourPiece(p, CoachRegister.fusha)}.',
        egy:
            'بعد ${san(w)}، الخصم بياخد ${yourPiece(p, CoachRegister.egyptian)} بـ ${san(r)}.',
        en:
            'After $w, your opponent replies $r, taking ${yourPiece(p, CoachRegister.english)}.',
      );
  static CoachLine refuteCheckAttack(String w, String r, Role p) => CoachLine(
        fusha:
            'بعد نقلتك ${san(w)}، يرد الخصم بكش ${san(r)} ويهاجم ${yourPiece(p, CoachRegister.fusha)} في الوقت نفسه.',
        egy:
            'بعد ${san(w)}، الخصم بيكش بـ ${san(r)} وفي نفس الوقت بيهاجم ${yourPiece(p, CoachRegister.egyptian)}.',
        en:
            'After $w, your opponent plays $r — check, and it also attacks ${yourPiece(p, CoachRegister.english)}.',
      );
  static CoachLine refuteCheck(String w, String r) => CoachLine(
        fusha: 'بعد نقلتك ${san(w)}، يرد الخصم بكش ${san(r)}.',
        egy: 'بعد ${san(w)}، الخصم بيرد بكش ${san(r)}.',
        en: 'After $w, your opponent replies with the check $r.',
      );
  static CoachLine refuteAttack(String w, String r, Role p) => CoachLine(
        fusha:
            'بعد نقلتك ${san(w)}، يرد الخصم بـ ${san(r)} ويهاجم ${yourPiece(p, CoachRegister.fusha)}.',
        egy:
            'بعد ${san(w)}، الخصم بيلعب ${san(r)} وبيهاجم ${yourPiece(p, CoachRegister.egyptian)}.',
        en:
            'After $w, your opponent plays $r, attacking ${yourPiece(p, CoachRegister.english)}.',
      );
  static CoachLine refutePromotion(String w, String r) => CoachLine(
        fusha: 'بعد نقلتك ${san(w)}، يرقّي الخصم بيدقه بـ ${san(r)}.',
        egy: 'بعد ${san(w)}، الخصم بيرقّي العسكري بتاعه بـ ${san(r)}.',
        en: 'After $w, your opponent promotes with $r.',
      );
  static CoachLine refuteEngineBest(String w, String r) => CoachLine(
        fusha: 'بعد نقلتك ${san(w)}، أقوى رد للخصم حسب المحرك هو ${san(r)}.',
        egy: 'بعد ${san(w)}، أحسن رد للخصم حسب المحرك هو ${san(r)}.',
        en: "After $w, the engine's best reply for your opponent is $r.",
      );
  static CoachLine wrongButStillGood(String w) => CoachLine(
        fusha:
            'المحرك يرى أن نقلتك ${san(w)} ليست سيئة، لكنها ليست الحل المطلوب. حاول مجددًا.',
        egy: 'المحرك شايف إن ${san(w)} مش وحشة، بس مش هي الحل المطلوب. جرّب تاني.',
        en: "The engine rates $w as not bad, but it isn't the solution here. Try again.",
      );

  // ------------------------------------------------------------ scoring
  static CoachLine xpEarned(int xp) => CoachLine(
        fusha: '+$xp XP',
        egy: '+$xp XP',
        en: '+$xp XP',
      );

  // ------------------------------------------------- playout / endgames
  static const playoutCheckmate = CoachLine(
    fusha: 'كش مات! أنجزت المهمة.',
    egy: 'كش مات! خلّصت المهمة.',
    en: 'Checkmate! Goal reached.',
  );
  static const playoutPromoted = CoachLine(
    fusha: 'رقّيت بيدقك! أنجزت المهمة.',
    egy: 'رقّيت العسكري! خلّصت المهمة.',
    en: 'Pawn promoted! Goal reached.',
  );
  static const playoutKeptAdvantage = CoachLine(
    fusha: 'حافظت على تفوّقك حتى النهاية — أحسنت!',
    egy: 'حافظت على تفوّقك للآخر — برافو!',
    en: 'You kept your advantage all the way — well done!',
  );
  static const playoutHeld = CoachLine(
    fusha: 'صمدت حتى النهاية — دفاع ممتاز!',
    egy: 'صمدت للآخر — دفاع جامد!',
    en: 'You held on — excellent defence!',
  );
  static const playoutDrawHeld = CoachLine(
    fusha: 'انتزعت التعادل — أحسنت!',
    egy: 'خطفت التعادل — برافو!',
    en: 'You secured the draw — well done!',
  );
  static const playoutGotMated = CoachLine(
    fusha: 'تلقّيت كش مات — حاول مجددًا.',
    egy: 'خدت كش مات — جرّب تاني.',
    en: 'You were checkmated — try again.',
  );
  static const playoutDrawn = CoachLine(
    fusha: 'انتهت المباراة بالتعادل وكان الفوز ممكنًا — حاول مجددًا.',
    egy: 'خلصت تعادل وكان المكسب ممكن — جرّب تاني.',
    en: 'The game ended in a draw while a win was possible — try again.',
  );
  static const playoutLostMaterial = CoachLine(
    fusha: 'خسرت مادة أكثر مما يجب — حاول مجددًا.',
    egy: 'خسرت قطع أكتر من اللازم — جرّب تاني.',
    en: 'You lost too much material — try again.',
  );
  static const playoutPawnsLost = CoachLine(
    fusha: 'لم يبقَ لك بيدق لترقيته — حاول مجددًا.',
    egy: 'مبقاش عندك عسكري ترقّيه — جرّب تاني.',
    en: 'No pawns left to promote — try again.',
  );
  static const playoutTooSlow = CoachLine(
    fusha: 'استغرقت نقلات كثيرة — حاول بخطة أسرع.',
    egy: 'خدت نقلات كتير — جرّب بخطة أسرع.',
    en: 'That took too many moves — try a faster plan.',
  );
  static CoachLine drawSurvived(int n) => CoachLine(
        fusha: 'رائع! صمدت $n نقلة وانتزعت التعادل!',
        egy: 'جامد! صمدت $n نقلة وخطفت التعادل!',
        en: 'Well done! Survived $n moves to hold the draw!',
      );
  static const endgameSolvedWithMoveShown = CoachLine(
    fusha: 'أنهيت التمرين بعد عرض النقلة، فلا يُحسب إتقانًا. أعده دون عرض النقلة لتتقنه.',
    egy: 'خلّصت التمرين بعد ما شفت النقلة، فمش هيتحسب إتقان. عيده من غير ما تشوف النقلة.',
    en: 'Finished after the move was shown, so it does not count as mastered. Replay it without that hint to master it.',
  );

  // ------------------------------------------------------- play coach
  static CoachLine liveAccurate(String playedSan) => CoachLine(
        fusha: 'نقلة دقيقة (${san(playedSan)}): المحرك لا يرى فيها خسارة تُذكر.',
        egy: 'نقلة مظبوطة (${san(playedSan)}): المحرك شايف إنك مخسرتش حاجة تُذكر.',
        en: 'Accurate move ($playedSan): the engine sees almost no loss.',
      );
  static CoachLine liveLostSome(String playedSan) => CoachLine(
        fusha:
            'النقلة (${san(playedSan)}) خسرت جزءًا من تقييم موقفك حسب المحرك — اضغط «أرِني السبب» لمشاهدة البديل الأقوى.',
        egy:
            'النقلة (${san(playedSan)}) ضيّعت شوية من موقفك حسب المحرك — دوس «أرِني السبب» عشان تشوف الأحسن.',
        en:
            'Move ($playedSan) lost some evaluation per the engine — tap "Show Why" to see the best reply.',
      );

  // ---------------------------------------------------------- AI coach
  static const aiCoachFallbackLocal = CoachLine(
    fusha: 'تعذّر الاتصال بالمفتاح الخارجي — تم التبديل للمدرب المحلي.',
    egy: 'معرفناش نوصل للمفتاح الخارجي — حوّلنا للمدرب المحلي.',
    en: 'External AI key failed — fell back to local coach.',
  );
  static const aiCoachQuota = CoachLine(
    fusha:
        'نفدت حصة المدرب السحابي لهذا اليوم — تم التبديل تلقائيًا للمدرب المحلي، أو أضف مفتاح ذكاء اصطناعي في الإعدادات.',
    egy:
        'حصة المدرب السحابي خلصت النهارده — حوّلنا للمدرب المحلي، أو ضيف مفتاح ذكاء اصطناعي من الإعدادات.',
    en: 'Daily cloud AI quota reached — switched to the offline coach, or add your own AI key in Settings.',
  );
  static const aiCoachCannotAnalyze = CoachLine(
    fusha: 'تعذّر تحليل الموقف حاليًا.',
    egy: 'مقدرناش نحلّل الموقف دلوقتي.',
    en: 'Unable to analyze this position right now.',
  );
}
