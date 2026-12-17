# ChessMind Minimalist UX, Design System & Performance Overhaul — Design Specification

ChessMind (`chessmind/`) will move from its current fragmented, card-heavy UI (36 screens, 3 blocking `LotusIntroGate` walls, faux-bold typography, multi-color section gradients, hidden explanations, and unprioritized background Stockfish work) to its own calm, high-craft minimalist identity (**Royal Slate & Emerald**) built on a strict **3-Zone Board Layout**, unified **4-tab Navigation**, clean **3-subtab Learn flow** without blocking intro walls, immediate **1-line Coaching + Vector Arrows** paired with an optional **1-tap «اعرض الرد» / «Show Reply»** move-sequence button, unified `150ms` / `0ms` Material 3 motion, and a strict **Stockfish Priority Scheduler** isolating live play from background analysis. All existing FastAPI server capabilities remain intact. An interactive clickable prototype of this finalized design is saved alongside this document at [chessmind-minimalist-overhaul-visual.html](chessmind-minimalist-overhaul-visual.html).

---

## Terms

- **Guided Rail**: مسار تعلّم متسلسل نظيف يقود المستخدم للخطوة التالية بسلاسة دون التنقل بين قوائم وأزرار كثيرة.
  - *Avoid*: لوحة تحكم ديناميك، شيت الأدوات الـ 8.
- **3-Zone Board Layout**: تقسيم كل شاشة لوح إلى هيدر هادئ (10%) + لوح بعرض الشاشة Edge-to-Edge (55%) + شريط مدرب سطرين وزر أساسي واحد (20%).
  - *Avoid*: تكديس الكروت فوق اللوح.
- **Royal Slate & Emerald**: الهوية البصرية المستقلة لـ ChessMind: عاجي دافئ `#F7F6F3` نهاراً وفحم Slate `#0D1117` ليلاً مع براند زمردي `#0F8A65`/`#10B981` ولمسة ذهبية هادئة للعقدة النشطة.
  - *Avoid*: تقليد برتقالي Lotus.
- **Auto-Refute**: عرض شرح الرد القاتل والسهم تلقائياً فور الخطأ، مع إتاحة تحريك قطع التفريع على اللوح عبر زر اختياري بلمسة واحدة (`اعرض الرد`).
  - *Avoid*: اضغط أرني السبب ثم النقلة التالية في خطوات متفرقة.

---

## Why

The current app (`v9.1.0`) has strong underlying chess engines (Stockfish 19 NNUE, Rust `libchessmind_rs`, `MoveFacts`, `RefutationEngine`, `GradedHints`), but everyday players find the experience cluttered, overly dynamic, and confusing compared to minimalist chess trainers:
- Navigating to an opening drill takes up to 6 taps and drops the learner into the crowded `Explorer` at the end of the line instead of a clean step-by-step board.
- Blocking intro gates (`LotusIntroGate`), 6 stacked cards above Games, 8 stacked panels in Review, an inline promotional Boss banner above the Play chessboard, and ~38 Settings rows (exposing `Qwen3.8`, `Diagnostics`, `Send Test Notification`, and NNUE paths) bury the core board experience.
- `Cairo` only bundles weights `400` and `600`, and `Inter` only bundles `400`, causing blurry Android `Faux-Bold` rendering across headings and buttons, while mixing 7 themes, 3 saturated section gradients, emojis, and inconsistent icons.
- `lotus_lesson_player.dart` sets `animateMoves: false` (teleporting pieces between lesson steps), and unprioritized background Stockfish work can contend with foreground bot moves and hints.

---

## Locked decisions

### Q1 — هيكل شاشة التعلّم الرئيسية (`TrainHomeScreen`) والمسار النظيف
**Decision: Option C — الإبقاء على الـ 3 تبويبات الحالية (الأساسيات / الافتتاحيات / النهايات) وتنظيف الكروت فقط، مع حذف حوائط `LotusIntroGate` وتقليل الزحمة بدون بطاقة «خطوتك الآن» التلقائية.**

| Option | UX | Correctness | Risk | Cost |
| :--- | :--- | :--- | :--- | :--- |
| A. بطاقة «خطوتك الآن» التلقائية + مسار خطي مع Segmented pill | good | good | mixed | good |
| B. مسار واحد مندمج بالكامل بدون تبويبات فرعية | mixed | mixed | mixed | good |
| **C. الإبقاء على الـ 3 تبويبات الحالية وتنظيف الكروت فقط (بدون حوائط الترحيب وبدون بطاقة يومية تلقائية)** | **mixed** | **good** | **good** | **good** |

- **Why the user chose C**: Keeps the familiar 3-pillar mental model (Foundations / Openings / Endgames) clean and predictable without forcing an algorithmic daily card above the path, while still deleting all 3 `LotusIntroGate` blocking walls and the hidden 8-item Tools sheet clutter.
- **Why rejected options lost**: Option A introduces background auto-plan freshness risks and an algorithmic banner the user did not want; Option B removes quick switching between Openings and Endgames (`ux: mixed`, `correct: mixed`, `risk: mixed`).

### Q2 — سلوك اللوح التلقائي في الافتتاحيات والنهايات والمراجعة
**Decision: Option B — شرح وسهم تلقائي فوراً على اللوح، وعرض تفريع الرد بزر واحد اختياري («اعرض الرد» / «Show Reply»).**

| Option | UX | Correctness | Risk | Cost |
| :--- | :--- | :--- | :--- | :--- |
| A. أتمتة كاملة (`Auto-Walk & Auto-Refute`) تحرّك قطع الرد تلقائياً فور الخطأ | good | good | mixed | good |
| **B. شرح وسهم تلقائي فوراً، وتحريك قطع الرد القاتل بزر واحد اختياري («اعرض الرد»)** | **good** | **good** | **good** | **good** |
| C. إبقاء التشغيل اليدوي مع إزالة خطوات الدخول الزائدة فقط | poor | good | good | good |

- **Why rejected options lost**: Option A risks surprising players by moving pieces autonomously on the board (`risk: mixed`); Option C keeps explanations and arrows hidden behind secondary links (`ux: poor`). Option B scores `good` across all four axes by displaying the concrete reason, key opening idea, and vector arrow immediately without hiding anything, while letting the player trigger piece-by-piece animation calmly via a single clear button.

### Q3 — تثبيت هوية `Royal Slate & Emerald` وإصلاح الخطوط وتوحيد الأيقونات
**Decision: Option A — تثبيت `Royal Slate & Emerald` + خطوط كاملة الأوزان (`Cairo` 400/600/700، `Inter` 400/500/600/700) + أيقونات `Rounded` موحّدة + تقليص الثيمات إلى 3.**

| Option | UX | Correctness | Risk | Cost |
| :--- | :--- | :--- | :--- | :--- |
| **A. تثبيت `Royal Slate & Emerald` + خطوط كاملة الأوزان + أيقونات `Rounded` موحّدة + 3 ثيمات راقية فقط** | **good** | **good** | **good** | **good** |
| B. تطبيق الهوية كافتراضي مع إبقاء الـ 7 ثيمات والـ 7 أيقونات الحالية | mixed | mixed | good | good |
| C. إصلاح الخطوط فقط مع إبقاء تدرجات الأقسام الثلاثة الحالية | poor | good | good | good |

- **Notes**: Warm ivory `#F7F6F3` light canvas + Slate charcoal `#0D1117` dark canvas, single Emerald brand accent (`#0F8A65` light / `#10B981` dark), subtle gold active path highlight, curated themes limited to `Royal Emerald` (default), `Slate Monochrome`, and `Classic Sand` (keeping wire-name backward compatibility for existing settings sync), and strict `3-Zone Board Layout`. Best on every axis.

### Q4 — شريط التنقل السفلي (`Navigation`) وموقع الحساب والإعدادات
**Decision: Option A — 4 تبويبات مينيماليست موحّدة (`تعلّم` / `ألغاز` / `العب` / `مباريات`) + أيقونة حساب نظيفة واحدة في الرأس على الموبايل والتابلت.**

| Option | UX | Correctness | Risk | Cost |
| :--- | :--- | :--- | :--- | :--- |
| **A. 4 تبويبات موحّدة (`تعلّم` / `ألغاز` / `العب` / `مباريات`) + أيقونة حساب هادئة في الأعلى** | **good** | **good** | **good** | **good** |
| B. دمج الألغاز داخل التعلّم (3 تبويبات فقط) | mixed | good | mixed | good |
| C. إضافة تبويب خامس «حسابي» في الموبايل | mixed | good | good | good |

- **Notes**: Eliminates the mobile-vs-tablet `NavigationRail` asymmetry (removing the 3 extra bottom rail destinations on tablet) and keeps narrow `360dp` RTL bottom bars uncluttered. Best on every axis.

### Q5 — تشذيب الشاشات المكررة وضغط شاشة الإعدادات (`Settings Pruning`)
**Decision: Option A — دمج الشاشات المكررة (`/opening-tree`، `/flash-positions`، `/learn`، `LessonPlayerPage`) وضغط `SettingsScreen` إلى ~12 إعداد صافي + قسم «خيارات متقدمة» مقفول افتراضياً.**

| Option | UX | Correctness | Risk | Cost |
| :--- | :--- | :--- | :--- | :--- |
| **A. دمج الشاشات المكررة + ضغط الإعدادات لـ ~12 سطر + قسم «خيارات متقدمة» مقفول افتراضياً** | **good** | **good** | **good** | **good** |
| B. ضغط الإعدادات فقط مع إبقاء كل الشاشات المكررة | poor | mixed | good | good |
| C. إبقاء الإعدادات مفصّلة وإخفاء `Diagnostics` فقط | poor | good | good | good |

- **Notes**: Preserves all backend capabilities and advanced developer diagnostics behind the collapsed `Advanced` disclosure without cluttering everyday player settings. Best on every axis.

### Q6 — تطبيق قانون الـ 3 مناطق في «العب» و«المباريات» وموقع حراس الملك (`Boss Battles`)
**Decision: Option A — مبدّل أوضاع علوي هادئ في «العب» (`ضد البوت` | `حراس الملك` | `أونلاين`) + لوح 3 مناطق صافي، ومدخل مراجعة نظيف في «المباريات».**

| Option | UX | Correctness | Risk | Cost |
| :--- | :--- | :--- | :--- | :--- |
| **A. مبدّل أوضاع علوي في «العب» + لوح 3 مناطق صافي + بطاقة دقة مدمجة في «المباريات»** | **good** | **good** | **mixed** | **good** |
| B. نقل دخول «حراس الملك» إلى قائمة `+ لعبة جديدة` فقط | mixed | good | good | good |
| C. إبقاء كارت الأبطال فوق اللوح مع تقليص ارتفاعه | poor | good | good | good |

- **Weakest axis**: `risk` (`mixed`) — removing the promotional Boss card above the chessboard requires strong visual clarity in the top segmented mode switcher so returning players spot `حراس الملك` immediately.

### Q7 — لغة الحركة والأنيميشن (`Motion Language` و`animateMoves`)
**Decision: Option A — حركة موحّدة ناعمة `150ms` + `0ms` للسحب والإفلات + تفعيل `animateMoves: true` في الدروس + فلاش هبوط وهالة كش + احترام `Reduce Motion`.**

| Option | UX | Correctness | Risk | Cost |
| :--- | :--- | :--- | :--- | :--- |
| **A. حركة موحّدة 150ms / 0ms + `animateMoves: true` في الدروس + Material 3 transitions + `Reduce Motion`** | **good** | **good** | **good** | **good** |
| B. تحريك القطع 150ms فقط بدون نبضة هبوط أو انتقالات شاشات | mixed | good | good | good |
| C. إبقاء `animateMoves: false` في الدروس | poor | good | good | good |

- **Notes**: Eliminates piece teleporting between lesson steps while preserving zero-bounce drag-and-drop and full accessibility compliance. Best on every axis.

### Q8 — أداء Flutter وعزل أولوية `Stockfish` ومنع التهنيج (`60fps / Zero-Jank`)
**Decision: Option A — طابور أولويات واحد لـ `Stockfish` + عزل رسم اللوح بـ `RepaintBoundary` + Riverpod `select()` + تحميل مسبق للقطع والخطوط.**

| Option | UX | Correctness | Risk | Cost |
| :--- | :--- | :--- | :--- | :--- |
| **A. طابور أولويات لـ Stockfish + `RepaintBoundary` + Riverpod `select()` + Preload للقطع والخطوط** | **good** | **good** | **mixed** | **good** |
| B. تشغيل تحليل الخلفية يدوياً عند فتح المباريات فقط | mixed | good | good | good |
| C. عزل الرسم بالـ `RepaintBoundary` فقط بدون طابور أولويات | mixed | mixed | good | good |

- **Weakest axis**: `risk` (`mixed`) — preempting background game analysis when the user requests an immediate bot reply or hint requires strict cancellation tokens inside a single engine scheduler to avoid race conditions.

### Q9 — وتيرة التحليل التلقائي للمباريات وبداية المراجعة (`Auto-Analysis & Review Triage`)
**Decision: Option A — إلغاء تخمين الـ 1-ply + تحليل `Stockfish` حقيقي في الخلفية لآخر 3 مباريات جديدة (أونلاين ومحلية) + بطاقة ملخص مراجعة مدمجة مع زر «ابدأ بأهم لحظة».**

| Option | UX | Correctness | Risk | Cost |
| :--- | :--- | :--- | :--- | :--- |
| **A. إلغاء تخمين الـ 1-ply + Stockfish لآخر 3 مباريات جديدة + مدخل مراجعة «ابدأ بأهم لحظة»** | **good** | **good** | **mixed** | **mixed** |
| B. تحليل Stockfish تلقائي للمزامنة الأولى والمحلية فقط | mixed | good | good | good |
| C. إبقاء التخمين السريع 1-ply للمباريات الجديدة | poor | poor | good | good |

- **Weakest axes**: `risk` (`mixed`) and `cost` (`mixed`) — background Stockfish scans use finite CPU/battery after games, so capping auto-analysis to the latest 3 unanalyzed games during idle time eliminates fake 1-ply advice at negligible battery cost.

---

## v3 Ultra-Minimalist Craft Refinements (Post-Review Polish)

To match the whisper-quiet restraint and spatial clarity of top minimalist chess trainers while retaining ChessMind's **Royal Slate & Emerald** identity, the prototype and production UI adopt 6 subtractive minimalism rules:

1. **Edge-to-Edge Borderless Chessboard**: `0px` corner radius, `0px` border, `0px` drop shadow, and `100%` screen width across Openings, Play, and Review, using warm low-glare classic wood/sand squares (`#EADAC0` / `#B58863`) by default alongside Royal Emerald and Slate board options.
2. **Flush, Borderless Under-Board Coach Strip**: Directly touching the bottom edge of the board (`0px` gap, `0px` radius, subtle `#EAEDF2` light / `#161D26` dark fill) with **only 1–2 centered plain-language lines**—no icon box, border, shadow, or header chip—and at most **one** calm pill CTA (plus an optional `"اعرض الرد"` / `"Show Reply"` tonal button on mistakes per `Q2`).
3. **Bare Centered Headers**: Generous vertical whitespace with a centered screen title and only a bare corner icon (`Back` or `Account/Settings`)—no brand badges or step-dot pills cluttering board views.
4. **Lotus-Proportion `/train` Course Path**: Clean white/slate Rank Card, one solid **Royal Emerald Section Banner**, and `64px` tactile circular icon nodes winding through wide open canvas with **zero text labels next to nodes**, highlighting only the single active node with a concentric ring and floating `"ابدأ"` (`START`) speech bubble.
5. **Ultra-Clean `/games` Review**: Bare opponent header, edge-to-edge board with a centered **floating Accuracy Summary Card** (`82.7%` + clean category rows + 1-tap `"ابدأ بأهم لحظة"` button), and a **flush edge-to-edge evaluation sparkline** directly beneath the board (removing boxed cards and noisy moment chips).
6. **Flat Hairline Bottom Bar & Quiet `/play`**: Solid flat `border-top` 4-tab bottom navigation (`تعلّم / ألغاز / العب / مباريات`) with zero floating blur/shadow, and a quiet text mode switcher (`ضد البوت · حراس الملك · أونلاين`) + minimal icon controls on `/play`.

---

## Complete 17-Screen Atlas & Retired Screens Mapping (v4)

Every active page and sub-flow in ChessMind is mapped inside `docs/chessmind-minimalist-overhaul-visual.html` under the **Royal Slate & Emerald** ultra-minimalist rules:

| Group | # | Screen / Flow | Minimalist Role & Key Interaction |
|---|---|---|---|
| **تعلّم (Learn)** | 1 | مسار التعلّم (`/train`) | 3 تبويبات نظيفة (`الأساسيات` / `الافتتاحيات` / `النهايات`) + كارت الرتبة + بانر زمردي قابل للضغط (`▾`) + عقد `64px` بدون نصوص جانبية وواحدة نشطة بفقاعة «ابدأ». |
| **تعلّم (Learn)** | 2 | مشغّل الدروس (`Lesson Player`) | هيدر عارٍ + شريط تقدم رفيع + لوح `0px` بتحريك القطع `150ms` (`animateMoves: true`) + شريط شرح ملتصق وتمرين تفاعلي أو سؤال 3 خيارات. |
| **تعلّم (Learn)** | 3 | تدريب الافتتاحيات (`Openings Trainer`) | دخول بنقلة واحدة من العقدة النشطة + عرض الفكرة والفخ مبكراً + سهم تلقائي + زر اختياري «اعرض الرد» + شيت اختيار الافتتاحية (`أبيض/أسود`، افتتاحياتك، مقترحة، بناء من المباريات). |
| **تعلّم (Learn)** | 4 | تدريب النهايات (`Endgames Trainer`) | عرض الخطة الاستراتيجية فوراً في السطر الملتصق (بدل `⋯`) + لوح `0px` + زر «اعرض الرد» عند الخطأ + شيت أقسام النهايات الـ 5. |
| **تعلّم (Learn)** | 5 | مستكشف الشجرة (`Opening Explorer`) | لوح `0px` + أشرطة احتمالات النقلات من القاعدة للمتقدمين (متاح من شيت الافتتاحيات بدون فرضه على المبتدئ). |
| **تعلّم (Learn)** | 6 | البداية وتحديد المستوى (`Onboarding & Placement`) | شاشة دخول هادئة بخيار «ابدأ بدون حساب» + معاينة اختبار تحديد المستوى التفاعلي. |
| **ألغاز (Puzzles)** | 7 | الألغاز المباشرة (`/puzzles`) | دخول مباشر على اللوح + `Elo` + متدرّج `- مستوى +` + منتقي الأوضاع الـ 5 (`متدرجة`، `لغز اليوم`، `بطاقات الأخطاء`، `اندفاع`، `رادار الضعف`). |
| **ألغاز (Puzzles)** | 8 | بطاقات أخطائك (`Mistake Flashcards`) | صناديق `أخطاء / غير متأكد / متقن`، إخفاء الحل والشرح قبل اللعب، تلميح باسم القطعة فقط، وإزالة `سنتيبون`/`cp`. |
| **ألغاز (Puzzles)** | 9 | رادار نقاط الضعف (`Weakness Radar`) | أضعف 3 أنماط تكتيكية بأشرطة هادئة + زر أساسي واحد «ابدأ تدريب نقاط الضعف». |
| **العب والأبطال والأونلاين** | 10 | اللعب ضد البوت (`/play`) | مبدّل نصي هادئ (`ضد البوت · حراس الملك · أونلاين`) + لوح `0px` + شريط مدرب مباشر بأيقونة «اسأل المدرب» + شيت `مباراة جديدة`. |
| **العب والأبطال والأونلاين** | 11 | خريطة حراس الملك (`Boss Map`) | الأبطال الخمسة المدافعون عن الملك الأبيض ببطاقات Royal Obsidian & Emerald ومحدد الصعوبة والنجوم. |
| **العب والأبطال والأونلاين** | 12 | ساحة معركة البطل وملخص ما بعد المعركة (`Boss Arena & Post-Battle`) | شريط طاقة/درع مدمج فوق اللوح + لوح `0px` + سطر شرح آلية البطل + أزرار القدرات + نافذة **ملخص ما بعد المعركة** المدمجة بالنجوم والأدوار. |
| **العب والأبطال والأونلاين** | 13 | اللعب أونلاين والأصدقاء (`Online & Social`) | مبدّل فرعي هادئ (`مباراة سريعة / غرفة بكود` \| `الأصدقاء والأندية`) بتوقيتات سريعة وتحديات الأصدقاء والأندية بدون ضوضاء. |
| **المباريات (Games)** | 14 | قائمة المباريات (`/games`) | قائمة نظيفة خالية من تكديس الكروت + شريط علوي هادئ (`ربط Lichess / Chess.com` + `+ PGN`). |
| **المباريات (Games)** | 15 | مراجعة المباراة وما بعدها (`Review & Post-Game`) | بطاقة دقة عائمة `82.7%` → «ابدأ بأهم لحظة» + لوح `0px` + رسم تقييم ملتصق + شريط شرح مع «اعرض الرد» و«اسأل المدرب» + كارت ملخص ما بعد المباراة وزر تدريب الأخطاء. |
| **الحساب والملف** | 16 | الملف والرتب (`Profile & Ranks`) | شعار الرتبة والسلسلة + خريطة نشاط 16 أسبوع + إحصائيات مختصرة بدون زحمة بطاقات مبالغ فيها. |
| **الحساب والملف** | 17 | الإعدادات والحساب (`Settings`) | ~12 سطر إعدادات أساسية للاعب + قسم «خيارات متقدمة» مقفول افتراضياً يضم السيرفر ومفاتيح AI والتشخيص. |

**Retired Duplicate Screens (Consolidated):** `/opening-tree` (يُدمج في مستكشف الشجرة داخل شيت الافتتاحيات)، `/flash-positions` (يُدمج في وضع الاندفاع بالألغاز)، `/learn` (يُوجّه إلى `/train`)، و`LessonPlayerPage` القديمة (يُستبدل بمشغّل الدروس الموحّد).

---

## Verified facts

- `chessmind/pubspec.yaml` currently bundles `Cairo-Regular.ttf` (400) and `Cairo-SemiBold.ttf` (600), plus `Inter-Regular.ttf` (400) only; adding Bold (`700`) / Medium (`500`) font files is required to eliminate Android synthetic `Faux-Bold`.
- Codebase scan verified **0** `BackdropFilter` / `ImageFilter.blur` instances in `chessmind/lib/`, confirming compositor blur overhead is not present.
- `chessmind/lib/core/widgets/chess_board_wrapper.dart` already distinguishes drag-and-drop (`0ms` re-animation) from tap/engine moves (`140ms`) and tracks landing square pulses.
- `chessmind/lib/features/courses/lotus_lesson_player.dart` line 1202 currently sets `animateMoves: false`.
- `chessmind/lib/core/router/app_router.dart` contains 34 routes across 36 UI screen classes, including legacy overlaps (`/opening-tree`, `/flash-positions`, `/learn`, `LessonPlayerPage`) and 3 extra tablet-only `NavigationRail` destinations.
- `chessmind/lib/core/widgets/lotus_intro_card.dart` gates first-time entry into Openings, Endgames, and Play with 3-bullet marketing cards.
- Server features (`server/app/main.py` endpoints) remain preserved intact per user requirement.

## Risks

- Re-routing legacy paths (`/opening-tree`, `/flash-positions`, `/learn`) requires auditing deep links and widget tests so existing callers cleanly land on the unified routes.
- Restricting theme choices from 7 presets to 3 curated themes (`Royal Emerald`, `Slate Monochrome`, `Classic Sand`) must preserve legacy `wire_name` enum mapping (`BoardThemeOption.fromWire` / `AppAccentTheme`) so cloud sync and existing user preferences never break.
- Implementing foreground preemption inside the single Stockfish scheduler (`q8`) must guarantee cancelled background futures resolve cleanly without throwing unhandled exceptions or stalling the bot turn.
- Automated Android hardware verification (dark theme + `font_scale 1.3` screenshots on phone and tablet) should be run after implementation per Impeccable Android guidelines.

## Open threads

- None — all 9 core UX, visual system, motion, engine concurrency, and auto-analysis decisions are locked.
