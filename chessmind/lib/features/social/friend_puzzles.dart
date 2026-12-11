import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/coach/coach_text.dart';
import '../../core/coach/move_facts.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/puzzles_data.dart';
import 'friend_play_controller.dart';

// ===========================================================================
// Puzzles sent between friends: send sheet, inbox section, solve screen.
// ===========================================================================

/// Outcome of one move in a [FriendPuzzleSession].
enum FriendPuzzleStep { correct, solved, wrong, ignored }

/// Plays a Lichess-layout puzzle line: `moves[0]` is the opponent's setup
/// move, the solver plays `moves[1]`, `moves[3]`, … and the replies are
/// played automatically. Everything is checked with dartchess.
class FriendPuzzleSession {
  FriendPuzzleSession({required String fen, required List<String> moves})
      : _moves = moves {
    Position pos = Chess.fromSetup(Setup.parseFen(fen));
    final setup = legalNormalMove(pos, Move.parse(moves.first));
    if (setup != null) {
      pos = pos.play(setup);
      lastMove = setup;
    }
    position = pos;
    cursor = 1;
    solverSide = pos.turn;
  }

  final List<String> _moves;
  late Position position;
  late int cursor;
  late final Side solverSide;
  NormalMove? lastMove;
  int wrongMoves = 0;
  bool revealed = false;
  bool get finished => cursor >= _moves.length;

  /// The solver's expected move now (null when finished).
  NormalMove? get expected =>
      finished ? null : legalNormalMove(position, Move.parse(_moves[cursor]));

  /// Applies the solver's [move]. A different move that mates on the last
  /// step is accepted too (it is just as good).
  FriendPuzzleStep play(Move move) {
    if (finished || position.turn != solverSide) return FriendPuzzleStep.ignored;
    final played = legalNormalMove(position, move);
    if (played == null) return FriendPuzzleStep.ignored;
    final want = expected;
    final isLast = cursor >= _moves.length - 1;
    final matches = want != null &&
        played.from == want.from &&
        played.to == want.to &&
        (played.promotion ?? Role.queen) == (want.promotion ?? Role.queen);
    final altMate = isLast && position.play(played).isCheckmate;
    if (!matches && !altMate) {
      wrongMoves++;
      return FriendPuzzleStep.wrong;
    }
    position = position.play(played);
    lastMove = played;
    cursor++;
    _playReply();
    return finished ? FriendPuzzleStep.solved : FriendPuzzleStep.correct;
  }

  void _playReply() {
    if (finished) return;
    final reply = legalNormalMove(position, Move.parse(_moves[cursor]));
    if (reply == null) {
      cursor = _moves.length;
      return;
    }
    position = position.play(reply);
    lastMove = reply;
    cursor++;
  }

  /// Plays the rest of the line (counts as not solved).
  void reveal() {
    revealed = true;
    while (!finished) {
      final m = legalNormalMove(position, Move.parse(_moves[cursor]));
      if (m == null) break;
      position = position.play(m);
      lastMove = m;
      cursor++;
    }
    cursor = _moves.length;
  }
}

/// One-line result of a puzzle exchanged with a friend, from the viewer's side.
String puzzleShareStatusText(ApiPuzzleShare p, bool isAr) {
  final r = p.result;
  if (p.isPending) {
    return p.isReceived
        ? (isAr ? 'لم تحلّه بعد' : 'Not solved yet')
        : (isAr ? 'بانتظار ${p.friendName}' : 'Waiting for ${p.friendName}');
  }
  if (r == null) return '';
  final who = p.isReceived ? (isAr ? 'أنت' : 'You') : p.friendName;
  if (r.revealed) {
    return isAr ? '$who: عرض الحل' : '$who: looked at the solution';
  }
  if (!r.solved) return isAr ? '$who: لم يُحل' : '$who: not solved';
  final secs = (r.timeMs / 1000).round();
  final time = secs > 0 ? (isAr ? ' في $secs ث' : ' in ${secs}s') : '';
  if (r.wrongMoves == 0) {
    return isAr ? '$who: حُلّ من أول محاولة$time' : '$who: solved first try$time';
  }
  return isAr
      ? '$who: حُلّ بعد ${r.wrongMoves} ${r.wrongMoves == 1 ? 'خطأ' : 'أخطاء'}$time'
      : '$who: solved after ${r.wrongMoves} wrong ${r.wrongMoves == 1 ? 'move' : 'moves'}$time';
}

/// "⋯ → Send to friend" from a puzzle: pick a friend, the server validates
/// the line and stores it for them.
Future<void> showSendPuzzleToFriendSheet(
  BuildContext context,
  WidgetRef ref,
  ChessPuzzle puzzle,
) async {
  final isAr = ref.read(settingsProvider).isArabic;
  final messenger = ScaffoldMessenger.of(context);
  final api = ref.read(chessMindApiClientProvider);
  if (!api.isConfigured) {
    messenger.showSnackBar(SnackBar(
      content: Text(isAr
          ? 'أضف عنوان السيرفر من الإعدادات أولاً.'
          : 'Set the server address in Settings first.'),
    ));
    return;
  }
  final friendsRes = await api.getSocialFriends();
  if (!context.mounted) return;
  final friends = friendsRes.data?.friends ?? const <ApiSocialPlayer>[];
  if (!friendsRes.success || friends.isEmpty) {
    messenger.showSnackBar(SnackBar(
      content: Text(!friendsRes.success
          ? (isAr ? 'تعذّر الاتصال بالسيرفر الآن.' : 'Could not reach the server.')
          : (isAr ? 'أضف صديقاً أولاً من صفحة الأصدقاء.' : 'Add a friend first on the Friends page.')),
    ));
    return;
  }
  final picked = await showModalBottomSheet<ApiSocialPlayer>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isAr ? 'أرسل اللغز إلى' : 'Send this puzzle to',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            const SizedBox(height: 8),
            for (final f in friends)
              ListTile(
                key: ValueKey('send_puzzle_to_${f.userId}'),
                contentPadding: EdgeInsets.zero,
                title: Text(f.displayName),
                onTap: () => Navigator.of(ctx).pop(f),
              ),
          ],
        ),
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  final err = await ref.read(friendPlayProvider.notifier).sendPuzzle(
        friendUserId: picked.userId,
        puzzleId: puzzle.id,
        fen: puzzle.fen,
        movesUci: puzzle.movesUci,
        rating: puzzle.rating,
        themes: puzzle.effectiveTags,
      );
  messenger.showSnackBar(SnackBar(
    content: Text(err ??
        (isAr ? 'أُرسل اللغز إلى ${picked.displayName}.' : 'Sent to ${picked.displayName}.')),
  ));
}

/// Friends tab section: puzzles your friends sent (to solve) and the results
/// of the ones you sent. Hidden while there is nothing to show.
class FriendPuzzlesSection extends ConsumerStatefulWidget {
  const FriendPuzzlesSection({super.key});

  @override
  ConsumerState<FriendPuzzlesSection> createState() =>
      _FriendPuzzlesSectionState();
}

class _FriendPuzzlesSectionState extends ConsumerState<FriendPuzzlesSection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(friendPlayProvider.notifier).refreshPuzzles();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(settingsProvider.select((s) => s.isArabic));
    final st = ref.watch(friendPlayProvider);
    final pending = st.pendingReceived;
    final sent = st.inbox.sent.take(5).toList();
    if (pending.isEmpty && sent.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    Widget row(ApiPuzzleShare p) {
      final title = p.isReceived
          ? (isAr ? 'لغز من ${p.friendName}' : 'Puzzle from ${p.friendName}')
          : (isAr ? 'لغز إلى ${p.friendName}' : 'Puzzle to ${p.friendName}');
      return InkWell(
        key: ValueKey('friend_puzzle_${p.shareId}'),
        onTap: p.isReceived && p.isPending
            ? () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FriendPuzzleScreen(share: p),
                  ),
                )
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      puzzleShareStatusText(p, isAr),
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              if (p.isReceived && p.isPending)
                Text(
                  isAr ? 'حُلّه' : 'Solve',
                  style: const TextStyle(
                    color: AppColors.lotusOrange,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      key: const ValueKey('friend_puzzles_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        LotusSectionHeader(title: isAr ? 'ألغاز بينكم' : 'Puzzles between you'),
        LotusElevatedCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(
            children: [for (final p in [...pending, ...sent]) row(p)],
          ),
        ),
      ],
    );
  }
}

/// Solve a puzzle a friend sent; the single result is reported back.
class FriendPuzzleScreen extends ConsumerStatefulWidget {
  const FriendPuzzleScreen({super.key, required this.share});

  final ApiPuzzleShare share;

  @override
  ConsumerState<FriendPuzzleScreen> createState() => _FriendPuzzleScreenState();
}

class _FriendPuzzleScreenState extends ConsumerState<FriendPuzzleScreen> {
  late FriendPuzzleSession _session;
  final _started = DateTime.now();
  String? _line;
  bool _lastWrong = false;
  bool _reported = false;
  bool _valid = true;

  @override
  void initState() {
    super.initState();
    try {
      _session = FriendPuzzleSession(
        fen: widget.share.fen,
        moves: widget.share.movesUci,
      );
    } catch (_) {
      _valid = false;
      _session = FriendPuzzleSession(fen: kInitialFEN, moves: const ['e2e4']);
    }
  }

  Future<void> _report() async {
    if (_reported || !widget.share.isPending) return;
    _reported = true;
    await ref.read(friendPlayProvider.notifier).finishPuzzle(
          widget.share.shareId,
          solved: !_session.revealed,
          wrongMoves: _session.wrongMoves,
          revealed: _session.revealed,
          timeMs: DateTime.now().difference(_started).inMilliseconds,
        );
  }

  void _onMove(Move move) {
    final s = ref.read(settingsProvider);
    final step = _session.play(move);
    setState(() {
      switch (step) {
        case FriendPuzzleStep.wrong:
          _lastWrong = true;
          _line = coachText(
            s,
            fusha: 'ليست نقلة الحل. حاول مرة أخرى.',
            egy: 'مش دي نقلة الحل. جرّب تاني.',
            en: 'Not the solution move. Try again.',
          );
        case FriendPuzzleStep.correct:
          _lastWrong = false;
          _line = coachText(
            s,
            fusha: 'صحيح، تابع.',
            egy: 'صح، كمّل.',
            en: 'Correct, keep going.',
          );
        case FriendPuzzleStep.solved:
          _lastWrong = false;
          _line = coachText(
            s,
            fusha: 'حللت اللغز! أُرسلت النتيجة إلى ${widget.share.friendName}.',
            egy: 'حلّيته! النتيجة اتبعتت لـ ${widget.share.friendName}.',
            en: 'Solved! Your result was sent to ${widget.share.friendName}.',
          );
        case FriendPuzzleStep.ignored:
          break;
      }
    });
    if (step == FriendPuzzleStep.solved) _report();
  }

  void _reveal() {
    final s = ref.read(settingsProvider);
    setState(() {
      _session.reveal();
      _lastWrong = false;
      _line = coachText(
        s,
        fusha: 'هذا هو الحل. لن يُحتسب اللغز محلولاً.',
        egy: 'ده الحل. اللغز مش هيتحسب محلول.',
        en: 'This is the solution. The puzzle will not count as solved.',
      );
    });
    _report();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final pos = _session.position;
    final canMove = _valid && !_session.finished && pos.turn == _session.solverSide;
    final sideText = _session.solverSide == Side.white
        ? (isAr ? 'دورك بالأبيض' : 'You play White')
        : (isAr ? 'دورك بالأسود' : 'You play Black');

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr
            ? 'لغز من ${widget.share.friendName}'
            : 'Puzzle from ${widget.share.friendName}'),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final size = (c.maxWidth < 520 ? c.maxWidth : 480.0).clamp(220.0, 480.0);
            return SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  Text(sideText, style: TextStyle(color: muted)),
                  const SizedBox(height: 8),
                  Center(
                    child: ChessBoardWrapper(
                      key: const ValueKey('friend_puzzle_board'),
                      size: size,
                      orientation: _session.solverSide,
                      boardTheme: settings.boardTheme,
                      pieceSet: settings.pieceSet,
                      showCoordinates: settings.showCoordinates,
                      onMove: (m, {viaDragAndDrop}) => _onMove(m),
                      gameData: GameData(
                        fen: pos.fen,
                        playerSide: !canMove
                            ? PlayerSide.none
                            : (_session.solverSide == Side.white
                                ? PlayerSide.white
                                : PlayerSide.black),
                        sideToMove: pos.turn,
                        validMoves: makeLegalMoves(pos),
                        lastMove: _session.lastMove,
                        kingSquareInCheck:
                            pos.isCheck ? pos.board.kingOf(pos.turn) : null,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      !_valid
                          ? (isAr ? 'تعذّر فتح هذا اللغز.' : 'This puzzle could not be opened.')
                          : (_line ??
                              (isAr ? 'جد أفضل نقلة.' : 'Find the best move.')),
                      key: const ValueKey('friend_puzzle_line'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: _lastWrong ? AppColors.coral : null,
                      ),
                    ),
                  ),
                  if (canMove)
                    TextButton(
                      key: const ValueKey('friend_puzzle_reveal'),
                      onPressed: _reveal,
                      child: Text(
                        isAr ? 'اعرض الحل' : 'Show solution',
                        style: TextStyle(color: muted, fontSize: 12.5),
                      ),
                    ),
                  if (_session.finished)
                    TextButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: Text(isAr ? 'رجوع' : 'Back'),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

