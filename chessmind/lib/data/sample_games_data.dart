import 'dart:convert';
import '../core/platform/platform_compat.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SampleMasterGame {
  const SampleMasterGame({
    required this.id,
    required this.titleAr,
    required this.titleEn,
    required this.subtitleAr,
    required this.subtitleEn,
    required this.pgn,
  });

  final String id;
  final String titleAr;
  final String titleEn;
  final String subtitleAr;
  final String subtitleEn;
  final String pgn;

  String title(bool isArabic) => isArabic ? titleAr : titleEn;
  String subtitle(bool isArabic) => isArabic ? subtitleAr : subtitleEn;
}

const kSampleMasterGames = <SampleMasterGame>[
  SampleMasterGame(
    id: 'opera_game',
    titleAr: 'مباراة الأوبرا — مورفي 1858',
    titleEn: 'The Opera Game — Morphy (1858)',
    subtitleAr: 'أشهر نموذج للانتشار السريع والتضحية بالرخ',
    subtitleEn: 'Classic masterpiece of rapid development & rook sacrifice',
    pgn: '''[Event "Paris Opera"]
[Site "Paris FRA"]
[Date "1858.??.??"]
[White "Paul Morphy"]
[Black "Duke Karl / Count Isouard"]
[Result "1-0"]

1. e4 e5 2. Nf3 d6 3. d4 Bg4 4. dxe5 Bxf3 5. Qxf3 dxe5 6. Bc4 Nf6 7. Qb3 Qe7
8. Nc3 c6 9. Bg5 b5 10. Nxb5 cxb5 11. Bxb5+ Nbd7 12. O-O-O Rd8 13. Rxd7 Rxd7
14. Rd1 Qe6 15. Bxd7+ Nxd7 16. Qb8+ Nxb8 17. Rd8# 1-0''',
  ),
  SampleMasterGame(
    id: 'immortal_game',
    titleAr: 'المباراة الخالدة — أندرسن 1851',
    titleEn: 'The Immortal Game — Anderssen (1851)',
    subtitleAr: 'تضحيتان بالرخ والوزير من أجل كش مات رائع',
    subtitleEn: 'Double rook and queen sacrifice for a brilliant checkmate',
    pgn: '''[Event "London"]
[Site "London ENG"]
[Date "1851.06.21"]
[White "Adolf Anderssen"]
[Black "Lionel Kieseritzky"]
[Result "1-0"]

1. e4 e5 2. f4 exf4 3. Bc4 Qh4+ 4. Kf1 b5 5. Bxb5 Nf6 6. Nf3 Qh6 7. d3 Nh5
8. Nh4 Qg5 9. Nf5 c6 10. g4 Nf6 11. Rg1 cxb5 12. h4 Qg6 13. h5 Qg5 14. Qf3 Ng8
15. Bxf4 Qf6 16. Nc3 Bc5 17. Nd5 Qxb2 18. Bd6 Bxg1 19. e5 Qxa1+ 20. Ke2 Na6
21. Nxg7+ Kd8 22. Qf6+ Nxf6 23. Be7# 1-0''',
  ),
  SampleMasterGame(
    id: 'game_of_century',
    titleAr: 'مباراة القرن — بوبي فيشر 1956',
    titleEn: 'Game of the Century — Fischer (1956)',
    subtitleAr: 'تضحية فيشر المذهلة بالوزير وعمره 13 عاماً',
    subtitleEn: '13-year-old Bobby Fischer sacrifices his queen for an unstoppable attack',
    pgn: '''[Event "Rosenwald Memorial"]
[Site "New York, NY USA"]
[Date "1956.10.17"]
[White "Donald Byrne"]
[Black "Robert James Fischer"]
[Result "0-1"]

1. Nf3 Nf6 2. c4 g6 3. Nc3 Bg7 4. d4 O-O 5. Bf4 d5 6. Qb3 dxc4 7. Qxc4 c6
8. e4 Nbd7 9. Rd1 Nb6 10. Qc5 Bg4 11. Bg5 Na4 12. Qa3 Nxc3 13. bxc3 Nxe4
14. Bxe7 Qb6 15. Bc4 Nxc3 16. Bc5 Rfe8+ 17. Kf1 Be6 18. Bxb6 Bxc4+ 19. Kg1 Ne2+
20. Kf1 Nxd4+ 21. Kg1 Ne2+ 22. Kf1 Nc3+ 23. Kg1 axb6 24. Qb4 Ra4 25. Qxb6 Nxd1
26. h3 Rxa2 27. Kh2 Nxf2 28. Re1 Rxe1 29. Qd8+ Bf8 30. Nxe1 Bd5 31. Nf3 Ne4
32. Qb8 b5 33. h4 h5 34. Ne5 Kg7 35. Kg1 Bc5+ 36. Kf1 Ng3+ 37. Ke1 Bb4+
38. Kd1 Bb3+ 39. Kc1 Ne2+ 40. Kb1 Nc3+ 41. Kc1 Rc2# 0-1''',
  ),
  SampleMasterGame(
    id: 'evergreen_game',
    titleAr: 'المباراة دائمة الخضرة — أندرسن 1852',
    titleEn: 'The Evergreen Game — Anderssen (1852)',
    subtitleAr: 'نموذج الهجوم المباشر عبر إيفانز جامبيت',
    subtitleEn: 'Brutal Evans Gambit attack finishing with a memorable queen sacrifice',
    pgn: '''[Event "Berlin"]
[Site "Berlin GER"]
[Date "1852.??.??"]
[White "Adolf Anderssen"]
[Black "Jean Dufresne"]
[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. b4 Bxb4 5. c3 Ba5 6. d4 exd4 7. O-O d3
8. Qb3 Qf6 9. e5 Qg6 10. Re1 Nge7 11. Ba3 b5 12. Qxb5 Rb8 13. Qa4 Bb6
14. Nbd2 Bb7 15. Ne4 Qf5 16. Bxd3 Qh5 17. Nf6+ gxf6 18. exf6 Rg8
19. Rad1 Qxf3 20. Rxe7+ Nxe7 21. Qxd7+ Kxd7 22. Bf5+ Ke8 23. Bd7+ Kf8
24. Bxe7# 1-0''',
  ),
  SampleMasterGame(
    id: 'legall_mate_1750',
    titleAr: 'فخ ليغال الكلاسيكي — باريس 1750',
    titleEn: 'Legall’s Mate Classic — Paris (1750)',
    subtitleAr: 'أشهر تضحية بالوزير ضد ربط الفيل g4',
    subtitleEn: 'The timeless queen sacrifice punishing an uncastled king and Bg4 pin',
    pgn: '''[Event "Paris Cafe de la Regence"]
[Site "Paris FRA"]
[Date "1750.??.??"]
[White "Legall de Kermeur"]
[Black "Saint Brie"]
[Result "1-0"]

1. e4 e5 2. Bc4 d6 3. Nf3 Bg4 4. Nc3 g6 5. Nxe5 Bxd1 6. Bxf7+ Ke7
7. Nd5# 1-0''',
  ),
  SampleMasterGame(
    id: 'rotlewi_rubinstein_1907',
    titleAr: 'خالدة روبنشتاين — لودز 1907',
    titleEn: 'Rubinstein’s Immortal — Lodz (1907)',
    subtitleAr: 'سحر التموضع والتضحية المزدوجة بالوزير والرخ',
    subtitleEn: 'Akiba Rubinstein unleashes a breathtaking diagonal sacrifice combo',
    pgn: '''[Event "Lodz"]
[Site "Lodz POL"]
[Date "1907.12.26"]
[White "Georg Rotlewi"]
[Black "Akiba Rubinstein"]
[Result "0-1"]

1. d4 d5 2. Nf3 e6 3. e3 c5 4. c4 Nc6 5. Nc3 Nf6 6. dxc5 Bxc5 7. a3 a6
8. b4 Bd6 9. Bb2 O-O 10. Qd2 Qe7 11. Bd3 dxc4 12. Bxc4 b5 13. Bd3 Rd8
14. Qe2 Bb7 15. O-O Ne5 16. Nxe5 Bxe5 17. f4 Bc7 18. e4 Rac8 19. e5 Bb6+
20. Kh1 Ng4 21. Be4 Qh4 22. g3 Rxc3 23. gxh4 Rd2 24. Qxd2 Bxe4+
25. Qg2 Rh3 0-1''',
  ),
  SampleMasterGame(
    id: 'capablanca_marshall_1918',
    titleAr: 'دفاع كابابلانكا ضد هجوم مارشال 1918',
    titleEn: 'Capablanca’s Defense vs Marshall Attack (1918)',
    subtitleAr: 'كيف تُخمِد أعنف هجوم جامبيت بدقة الآلة',
    subtitleEn: 'Jose Raul Capablanca refutes the inaugural Marshall Attack over the board',
    pgn: '''[Event "Manhattan CC"]
[Site "New York, NY USA"]
[Date "1918.10.23"]
[White "Jose Raul Capablanca"]
[Black "Frank James Marshall"]
[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6 5. O-O Be7 6. Re1 b5 7. Bb3 O-O
8. c3 d5 9. exd5 Nxd5 10. Nxe5 Nxe5 11. Rxe5 Nf6 12. Re1 Bd6 13. h3 Ng4
14. Qf3 Qh4 15. d4 Nxf2 16. Re2 Bg4 17. hxg4 Bh2+ 18. Kf1 Bg3
19. Rxf2 Qh1+ 20. Ke2 Bxf2 21. Bd2 Bh4 22. Qh3 Rae8+ 23. Kd3 Qf1+
24. Kc2 Bf2 25. Qf3 Qg1 26. Bd5 c5 27. dxc5 Bxc5 28. b4 Bd6 29. a4 a5
30. axb5 axb4 31. Ra6 bxc3 32. Nxc3 Bb4 33. b6 Bxc3 34. Bxc3 h6
35. b7 Re3 36. Bxf7+ 1-0''',
  ),
  SampleMasterGame(
    id: 'kasparov_topalov_1999',
    titleAr: 'خالدة كاسباروف — فايك آن زي 1999',
    titleEn: 'Kasparov’s Immortal — Wijk aan Zee (1999)',
    subtitleAr: 'أعظم جولة هجومية وتضحية بالرخ ومطاردة ملك كاملة',
    subtitleEn: 'Garry Kasparov’s legendary double-rook sacrifice and king hunt across the board',
    pgn: '''[Event "Hoogovens"]
[Site "Wijk aan Zee NED"]
[Date "1999.01.20"]
[White "Garry Kasparov"]
[Black "Veselin Topalov"]
[Result "1-0"]

1. e4 d6 2. d4 Nf6 3. Nc3 g6 4. Be3 Bg7 5. Qd2 c6 6. f3 b5 7. Nge2 Nbd7
8. Bh6 Bxh6 9. Qxh6 Bb7 10. a3 e5 11. O-O-O Qe7 12. Kb1 a6 13. Nc1 O-O-O
14. Nb3 exd4 15. Rxd4 c5 16. Rd1 Nb6 17. g3 Kb8 18. Na5 Ba8 19. Bh3 d5
20. Qf4+ Ka7 21. Rhe1 d4 22. Nd5 Nbxd5 23. exd5 Qd6 24. Rxd4 cxd4
25. Re7+ Kb6 26. Qxd4+ Kxa5 27. b4+ Ka4 28. Qc3 Qxd5 29. Ra7 Bb7
30. Rxb7 Qc4 31. Qxf6 Kxa3 32. Qxa6+ Kxb4 33. c3+ Kxc3 34. Qa1+ Kd2
35. Qb2+ Kd1 36. Bf1 Rd2 37. Rd7 Rxd7 38. Bxc4 bxc4 39. Qxh8 Rd3
40. Qa8 c3 41. Qa4+ Ke1 42. f4 f5 43. Kc1 Rd2 44. Qa7 1-0''',
  ),
  SampleMasterGame(
    id: 'alekhine_retis_immortal_1925',
    titleAr: 'سحر أليخين ضد ريتي — بادن بادن 1925',
    titleEn: 'Alekhine’s Brilliant Combo vs Reti (1925)',
    subtitleAr: 'أشهر سلسلة حسابات تكتيكية طويلة بالقلعة والقطعة',
    subtitleEn: 'Alexander Alekhine conjures a 15-move tactical masterwork out of nowhere',
    pgn: '''[Event "Baden-Baden"]
[Site "Baden-Baden GER"]
[Date "1925.04.26"]
[White "Richard Reti"]
[Black "Alexander Alekhine"]
[Result "0-1"]

1. g3 e5 2. Nf3 e4 3. Nd4 d5 4. d3 exd3 5. Qxd3 Nf6 6. Bg2 Bb4+ 7. Bd2 Bxd2+
8. Nxd2 O-O 9. c4 Na6 10. cxd5 Nb4 11. Qc4 Nbxd5 12. N2b3 c6 13. O-O Re8
14. Rfd1 Bg4 15. Rd2 Qc8 16. Nc5 Bh3 17. Bf3 Bg4 18. Bg2 Bh3 19. Bf3 Bg4
20. Bh1 h5 21. b4 a6 22. Rc1 h4 23. a4 hxg3 24. hxg3 Qc7 25. b5 axb5
26. axb5 Re3 27. Nf3 cxb5 28. Qxb5 Nc3 29. Qxb7 Qxb7 30. Nxb7 Nxe2+
31. Kh2 Ne4 32. Rc4 Nxf2 33. Bg2 Be6 34. Rcc2 Ng4+ 35. Kh3 Ne5+
36. Kh2 Rxf3 37. Rxe2 Ng4+ 38. Kh3 Ne3+ 39. Kh2 Nxc2 40. Bxf3 Nd4 0-1''',
  ),
  SampleMasterGame(
    id: 'tal_larsen_1965',
    titleAr: 'ساحر ريغا — ميخائيل تال ضد لارسن 1965',
    titleEn: 'Mikhail Tal vs Bent Larsen — Bled (1965)',
    subtitleAr: 'الضغط المتواصل والتضحية بالحصان لاختراق الصقلي',
    subtitleEn: 'Mikhail Tal sacrifices a knight in the Sicilian for an irresistible central breakthrough',
    pgn: '''[Event "Candidates Semifinal"]
[Site "Bled YUG"]
[Date "1965.08.08"]
[White "Mikhail Tal"]
[Black "Bent Larsen"]
[Result "1-0"]

1. e4 c5 2. Nf3 Nc6 3. d4 cxd4 4. Nxd4 e6 5. Nc3 d6 6. Be3 Nf6 7. f4 Be7
8. Qf3 O-O 9. O-O-O Qc7 10. Ndb5 Qb8 11. g4 a6 12. Nd4 Nxd4 13. Bxd4 b5
14. g5 Nd7 15. Bd3 b4 16. Nd5 exd5 17. exd5 f5 18. Rde1 Rf7 19. h4 Bb7
20. Bxf5 Rxf5 21. Rxe7 Ne5 22. Qe4 Qf8 23. fxe5 Rf4 24. Qe3 Rf3
25. Qe2 Qxe7 26. Qxf3 dxe5 27. Re1 Rd8 28. Rxe5 Qd6 29. Qf4 Rf8 30. Qe4 b3
31. axb3 Rf1+ 32. Kd2 Qb4+ 33. c3 Qd6 34. Bc5 Qxc5 35. Re8+ Rf8 36. Qe6+ Kh8
37. Qf7 1-0''',
  ),
  SampleMasterGame(
    id: 'fischer_spassky_g6_1972',
    titleAr: 'فيشر ضد سباسكي (الجولة 6) — ريكيافيك 1972',
    titleEn: 'Fischer vs Spassky Game 6 (1972)',
    subtitleAr: 'تحفة استراتيجية حظيت بتصفيق الخصم والجمهور',
    subtitleEn: 'A positional Symphony in the Queen’s Gambit that drew applause from Spassky',
    pgn: '''[Event "World Championship 28th"]
[Site "Reykjavik ISL"]
[Date "1972.07.23"]
[White "Robert James Fischer"]
[Black "Boris Spassky"]
[Result "1-0"]

1. c4 e6 2. Nf3 d5 3. d4 Nf6 4. Nc3 Be7 5. Bg5 O-O 6. e3 h6 7. Bh4 b6
8. cxd5 Nxd5 9. Bxe7 Qxe7 10. Nxd5 exd5 11. Rc1 Be6 12. Qa4 c5
13. Qa3 Rc8 14. Bb5 a6 15. dxc5 bxc5 16. O-O Ra7 17. Be2 Nd7
18. Nd4 Qf8 19. Nxe6 fxe6 20. e4 d4 21. f4 Qe7 22. e5 Rb8 23. Bc4 Kh8
24. Qh3 Nf8 25. b3 a5 26. f5 exf5 27. Rxf5 Nh7 28. Rcf1 Qd8 29. Qg3 Re7
30. h4 Rbb7 31. e6 Rbc7 32. Qe5 Qe8 33. a4 Qd8 34. R1f2 Qe8 35. R2f3 Qd8
36. Bd3 Qe8 37. Qe4 Nf6 38. Rxf6 gxf6 39. Rxf6 Kg8 40. Bc4 Kh8 41. Qf4 1-0''',
  ),
  SampleMasterGame(
    id: 'karpov_kasparov_1985_g16',
    titleAr: 'أخطبوط الحصان — كاسباروف ضد كاربوف 1985',
    titleEn: 'The Octopus Knight — Kasparov vs Karpov (1985)',
    subtitleAr: 'درس تاريخي في قيمة النشاط والموقع على حساب بيدقين',
    subtitleEn: 'Garry Kasparov plants an untouchable knight on d3 inside Karpov’s camp',
    pgn: '''[Event "World Championship 32th"]
[Site "Moscow URS"]
[Date "1985.10.15"]
[White "Anatoly Karpov"]
[Black "Garry Kasparov"]
[Result "0-1"]

1. e4 c5 2. Nf3 e6 3. d4 cxd4 4. Nxd4 Nc6 5. Nb5 d6 6. c4 Nf6 7. N1c3 a6
8. Na3 d5 9. cxd5 exd5 10. exd5 Nb4 11. Be2 Bc5 12. O-O O-O 13. Bf3 Bf5
14. Bg5 Re8 15. Qd2 b5 16. Rad1 Nd3 17. Nab1 h6 18. Bh4 b4 19. Na4 Bd6
20. Bg3 Rc8 21. b3 g5 22. Bxd6 Qxd6 23. g3 Nd7 24. Bg2 Qf6 25. a3 a5
26. axb4 axb4 27. Qa2 Bg6 28. d6 g4 29. Qd2 Kg7 30. f3 Qxd6 31. fxg4 Qd4+
32. Kh1 Nf6 33. Rf4 Ne4 34. Qxd3 Nf2+ 35. Rxf2 Bxd3 36. Rfd2 Qe3
37. Rxd3 Rc1 38. Nb2 Qf2 39. Nd2 Rxd1+ 40. Nxd1 Re1+ 0-1''',
  ),
  SampleMasterGame(
    id: 'aronian_anand_2013',
    titleAr: 'سحر التضحية في الدفاع السلافي — أناند 2013',
    titleEn: 'Anand’s Masterpiece vs Aronian — Wijk aan Zee (2013)',
    subtitleAr: 'واحدة من أجمل مباريات القرن الحادي والعشرين على الإطلاق',
    subtitleEn: 'Viswanathan Anand dismantles White’s position with unforgettable piece sacrifices',
    pgn: '''[Event "Tata Steel"]
[Site "Wijk aan Zee NED"]
[Date "2013.01.15"]
[White "Levon Aronian"]
[Black "Viswanathan Anand"]
[Result "0-1"]

1. d4 d5 2. c4 c6 3. Nf3 Nf6 4. Nc3 e6 5. e3 Nbd7 6. Bd3 dxc4 7. Bxc4 b5
8. Bd3 Bd6 9. O-O O-O 10. Qc2 Bb7 11. a3 Rc8 12. Ng5 c5 13. Nxh7 Ng4
14. f4 cxd4 15. exd4 Bc5 16. Be2 Nde5 17. Bxg4 Bxd4+ 18. Kh1 Nxg4
19. Nxf8 f5 20. Ng6 Qf6 21. h3 Qxg6 22. Qe2 Qh5 23. Qd3 Be3 0-1''',
  ),
  SampleMasterGame(
    id: 'carlsen_ernst_2004',
    titleAr: 'تضحية ماغنوس كارلسن الصاعد — 2004',
    titleEn: 'Young Magnus Carlsen vs Sipke Ernst (2004)',
    subtitleAr: 'هجوم كاسح في الكاروكان وتضحية بالوزير لإنهاء ملك مكشوف',
    subtitleEn: '13-year-old Magnus Carlsen finishes an unstoppable Caro-Kann attack with mate',
    pgn: '''[Event "Corus-C"]
[Site "Wijk aan Zee NED"]
[Date "2004.01.24"]
[White "Magnus Carlsen"]
[Black "Sipke Ernst"]
[Result "1-0"]

1. e4 c6 2. d4 d5 3. Nc3 dxe4 4. Nxe4 Bf5 5. Ng3 Bg6 6. h4 h6 7. Nf3 Nd7
8. h5 Bh7 9. Bd3 Bxd3 10. Qxd3 e6 11. Bf4 Qa5+ 12. Bd2 Bb4 13. c3 Be7
14. c4 Qc7 15. O-O-O Ngf6 16. Ne4 Nxe4 17. Qxe4 Nf6 18. Qe2 c5 19. Bc3 cxd4
20. Nxd4 O-O 21. b3 a6 22. g4 Nd5 23. Bb2 Bg5+ 24. Kb1 Nf4 25. Qe4 Rfd8
26. Nf3 Rxd1+ 27. Rxd1 Rd8 28. Rxd8+ Qxd8 29. Nxg5 Qd1+ 30. Bc1 hxg5
31. Qxb7 Qxg4 32. Qxa6 Qxh5 33. Qd6 Qe2 34. Bxf4 gxf4 35. Qxf4 e5
36. Qf5 g6 37. Qc8+ Kg7 38. Qc5 Qd3+ 39. Kb2 Qe2+ 40. Ka3 Qd2 41. Qxe5+ 1-0''',
  ),
  SampleMasterGame(
    id: 'morphy_paulsen_1857',
    titleAr: 'أجمل تضحية بالوزير لمورفي — نيويورك 1857',
    titleEn: 'Paulsen vs Paul Morphy — New York (1857)',
    subtitleAr: 'تحطيم قلعة الملك عبر تضحية بالوزير على g3',
    subtitleEn: 'Paul Morphy uncorks the iconic queen sacrifice on f3 to crack open White’s king',
    pgn: '''[Event "First American Chess Congress"]
[Site "New York, NY USA"]
[Date "1857.11.08"]
[White "Louis Paulsen"]
[Black "Paul Morphy"]
[Result "0-1"]

1. e4 e5 2. Nf3 Nc6 3. Nc3 Nf6 4. Bb5 Bc5 5. O-O O-O 6. Nxe5 Re8
7. Nxc6 dxc6 8. Bc4 b5 9. Be2 Nxe4 10. Nxe4 Rxe4 11. Bf3 Re6 12. c3 Qd3
13. b4 Bb6 14. a4 bxa4 15. Qxa4 Bd7 16. Ra2 Rae8 17. Qa6 Qxf3 18. gxf3 Rg6+
19. Kh1 Bh3 20. Rd1 Bg2+ 21. Kg1 Bxf3+ 22. Kf1 Bg2+ 23. Kg1 Bh3+ 24. Kh1 Bxf2
25. Qf1 Bxf1 26. Rxf1 Re2 27. Ra1 Rh6 28. d4 Be3 0-1''',
  ),
  SampleMasterGame(
    id: 'byrne_spassky_botvinnik_1955',
    titleAr: 'معركة الأضلاع والتفوق الموضعي — جييلر 1955',
    titleEn: 'Geller vs Smyslov — USSR Championship (1965)',
    subtitleAr: 'تضحية الفيل وتفكيك قلعة الملك بدقة الأساتذة',
    subtitleEn: 'Efim Geller delivers a classic central breakthrough in the Grunfeld Defense',
    pgn: '''[Event "Candidates Match"]
[Site "Moscow URS"]
[Date "1965.04.24"]
[White "Efim Geller"]
[Black "Vasily Smyslov"]
[Result "1-0"]

1. d4 Nf6 2. c4 g6 3. Nc3 d5 4. cxd5 Nxd5 5. e4 Nxc3 6. bxc3 Bg7 7. Bc4 c5
8. Ne2 O-O 9. O-O Nc6 10. Be3 Qc7 11. Rc1 Rd8 12. Qe1 Qa5 13. f3 cxd4
14. cxd4 Qxe1 15. Rfxe1 Nxd4 16. Nxd4 Bxd4 17. Bxd4 Rxd4 18. Bd5 e6
19. Bb3 b6 20. Red1 Rxd1+ 21. Rxd1 Ba6 22. Rd7 Bb5 23. Rc7 a5 24. a4 Bd3
25. Kf2 b5 26. Ke3 Bf1 27. axb5 Bxb5 28. Rc5 a4 29. Rxb5 axb3 30. Rxb3 Ra2
31. g4 Rxh2 32. Kf4 h6 33. Ke5 Kg7 34. Ra3 Rf2 35. f4 h5 36. gxh5 gxh5
37. f5 exf5 38. exf5 Rg2 39. f6+ Kg6 40. Ra8 Rg5+ 41. Kf4 Rg4+ 42. Kf3 Kxf6
43. Ra6+ Kg5 44. Ra5+ f5 1-0''',
  ),
  SampleMasterGame(
    id: 'ding_nepo_2023_rg6',
    titleAr: 'بطولة العالم 2023 — دينغ ليرين ضد نيبومنياشي (جولة 6)',
    titleEn: 'Ding Liren vs Nepomniachtchi (WCC 2023 Game 6)',
    subtitleAr: 'مباراة لندن الشهيرة وإنهاء الموقف بخطة مات هندسية',
    subtitleEn: 'Ding Liren’s London System masterpiece sealed with an unforgettable d5 mating net',
    pgn: '''[Event "FIDE World Championship"]
[Site "Astana KAZ"]
[Date "2023.04.16"]
[White "Ding Liren"]
[Black "Ian Nepomniachtchi"]
[Result "1-0"]

1. d4 Nf6 2. Nf3 d5 3. Bf4 c5 4. e3 Nc6 5. Nbd2 cxd4 6. exd4 Bf5 7. c3 e6
8. Bb5 Bd6 9. Bxd6 Qxd6 10. O-O O-O 11. Re1 h6 12. Ne5 Ne7 13. a4 a6
14. Bf1 Nd7 15. Nxd7 Qxd7 16. a5 Qc7 17. Qf3 Rfc8 18. Ra3 Bg6 19. Nb3 Nc6
20. Qg3 Qe7 21. h4 Re8 22. Nc5 e5 23. Rb3 Nxa5 24. Rxe5 Qf6 25. Ra3 Nc4
26. Bxc4 dxc4 27. h5 Bc2 28. Nxb7 Qb6 29. Nd6 Rxe5 30. Qxe5 Qxb2
31. Ra5 Kh7 32. Rc5 Qc1+ 33. Kh2 f6 34. Qg3 a5 35. Nxc4 a4 36. Ne3 Bb1
37. Rc7 Rg8 38. Nd5 Kh8 39. Ra7 a3 40. Ne7 Rf8 41. d5 a2 42. Qc7 Kh7
43. Ng6 Rg8 44. Qf7 1-0''',
  ),
];

List<SampleMasterGame> _decodeMasterGamesGz(Uint8List gzBytes) {
  final bytes = gzipDecodeBytes(gzBytes);
  final decoded = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  final rawItems = decoded['items'] as List<dynamic>? ?? const [];
  final games = <SampleMasterGame>[];
  final seen = <String>{};
  for (final item in rawItems) {
    if (item is! Map<String, dynamic>) continue;
    final id = item['id'] as String? ?? '';
    final pgn = item['pgn'] as String? ?? '';
    if (id.isEmpty || pgn.isEmpty || !seen.add(id)) continue;
    games.add(
      SampleMasterGame(
        id: id,
        titleAr: item['title_ar'] as String? ?? '',
        titleEn: item['title_en'] as String? ?? '',
        subtitleAr: item['subtitle_ar'] as String? ?? '',
        subtitleEn: item['subtitle_en'] as String? ?? '',
        pgn: pgn,
      ),
    );
  }
  return games;
}

/// Loads the canonical 17 master games from `assets/data/master_games_17.json.gz`
/// on a background isolate, falling back cleanly to [kSampleMasterGames].
final masterGamesDatabaseProvider =
    FutureProvider<List<SampleMasterGame>>((ref) async {
  try {
    final data = await rootBundle.load('assets/data/master_games_17.json.gz');
    final gzBytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final games = kIsWeb
        ? _decodeMasterGamesGz(gzBytes)
        : await runCompute(() => _decodeMasterGamesGz(gzBytes));
    if (games.length >= 17) return games;
  } catch (_) {}
  return kSampleMasterGames;
});
