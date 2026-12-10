import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../review/game_review_service.dart';
import 'multiplayer_controller.dart';

class MultiplayerScreen extends ConsumerStatefulWidget {
  const MultiplayerScreen({super.key});

  @override
  ConsumerState<MultiplayerScreen> createState() => _MultiplayerScreenState();
}

class _MultiplayerScreenState extends ConsumerState<MultiplayerScreen> {
  final TextEditingController _roomCodeCtrl = TextEditingController();

  static const _timeControls = <({int timeMs, int incMs, String label})>[
    (timeMs: 60000, incMs: 0, label: '1+0'),
    (timeMs: 180000, incMs: 2000, label: '3+2'),
    (timeMs: 300000, incMs: 0, label: '5+0'),
    (timeMs: 600000, incMs: 0, label: '10+0'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final ctrl = ref.read(multiplayerControllerProvider.notifier);
        ctrl.loadHistory();
        ctrl.connectLobby();
      }
    });
  }

  @override
  void dispose() {
    _roomCodeCtrl.dispose();
    super.dispose();
  }

  static String _formatClock(int ms) {
    final totalSec = math.max(0, (ms / 1000).ceil());
    final mins = totalSec ~/ 60;
    final secs = totalSec % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final mp = ref.watch(multiplayerControllerProvider);
    final ctrl = ref.read(multiplayerControllerProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                isAr ? 'اللعب المباشر (أونلاين)' : 'Live Multiplayer',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
              ),
            ),
            if (mp.game?.isChess960 == true &&
                mp.game?.chess960Pos != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '960 #${mp.game!.chess960Pos}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            tooltip: isAr ? 'الأصدقاء والأندية والمتصدرون' : 'Friends, Clubs & Leaderboard',
            onPressed: () => context.push('/social'),
            icon: const Icon(Icons.groups_rounded),
          ),
          if (mp.phase == MultiplayerPhase.playing ||
              mp.phase == MultiplayerPhase.finished)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: Icon(
                mp.connected ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                size: 18,
                color: mp.connected ? AppColors.emerald : AppColors.coral,
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: switch (mp.phase) {
          MultiplayerPhase.lobby => _buildLobby(context, mp, ctrl, isAr),
          MultiplayerPhase.queueing => _buildQueueing(context, mp, ctrl, isAr),
          MultiplayerPhase.waitingRoom => _buildWaitingRoom(context, mp, ctrl, isAr),
          MultiplayerPhase.playing ||
          MultiplayerPhase.finished => _buildLiveGame(context, settings, mp, ctrl, isAr),
        },
      ),
    );
  }

  Widget _buildLobby(
    BuildContext context,
    MultiplayerState mp,
    MultiplayerController ctrl,
    bool isAr,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final rating = mp.history?.rating ?? 1200;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      child: WideReadingColumn(
        maxWidth: 680,
        horizontalPadding: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (mp.errorMessage != null) ...[
              LotusFeedbackBanner(
                isSuccess: false,
                text: mp.errorMessage!,
              ),
              const SizedBox(height: 12),
            ],
            for (final ch in mp.incomingChallenges) ...[
              LotusElevatedCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isAr
                                ? 'تحدٍ مباشر من ${ch.fromName} (${ch.fromElo})'
                                : 'Challenge from ${ch.fromName} (${ch.fromElo})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            isAr
                                ? 'الوقت: ${ch.timeControlLabel}${ch.variant == 'chess960' ? ' • فيشر 960' : ''}'
                                : 'Time: ${ch.timeControlLabel}${ch.variant == 'chess960' ? ' • Chess960' : ''}',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => ctrl.declineChallenge(ch.challengeId),
                      child: Text(isAr ? 'رفض' : 'Decline'),
                    ),
                    const SizedBox(width: 4),
                    FilledButton(
                      onPressed: () => ctrl.acceptChallenge(ch.challengeId),
                      child: Text(isAr ? 'قبول واللعب' : 'Accept'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (mp.outgoingChallenge != null) ...[
              LotusElevatedCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isAr
                            ? 'في انتظار قبول ${mp.outgoingChallenge!.toName} (${mp.outgoingChallenge!.timeControlLabel})...'
                            : 'Waiting for ${mp.outgoingChallenge!.toName} (${mp.outgoingChallenge!.timeControlLabel})...',
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                    ),
                    TextButton(
                      onPressed: ctrl.cancelOutgoingChallenge,
                      child: Text(isAr ? 'إلغاء' : 'Cancel'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            LotusElevatedCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.emerald.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          isAr ? 'تقييم الأونلاين: $rating' : 'Live Elo $rating',
                          style: const TextStyle(
                            color: AppColors.emerald,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (mp.history != null)
                        Text(
                          isAr
                              ? '${mp.history!.wins}ف • ${mp.history!.losses}خ • ${mp.history!.draws}ت'
                              : '${mp.history!.wins}W • ${mp.history!.losses}L • ${mp.history!.draws}D',
                          style: TextStyle(fontSize: 12.5, color: muted),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isAr ? 'نمط اللعب' : 'Variant',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: 'standard',
                        label: Text(
                          isAr ? 'شطرنج عادي' : 'Standard',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                      ButtonSegment(
                        value: 'chess960',
                        label: Text(
                          isAr ? 'فيشر 960' : 'Chess960',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    ],
                    selected: {mp.variant},
                    onSelectionChanged: (v) {
                      HapticFeedback.selectionClick();
                      ctrl.setVariant(v.first);
                    },
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isAr ? 'الوقت المتاح' : 'Time Control',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _timeControls.map((tc) {
                      final selected = mp.selectedTimeMs == tc.timeMs &&
                          mp.selectedIncrementMs == tc.incMs;
                      return ChoiceChip(
                        label: Text(tc.label),
                        selected: selected,
                        onSelected: (_) =>
                            ctrl.setTimeControl(tc.timeMs, tc.incMs),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isAr ? 'لونك في الغرفة الخاصة' : 'Friend Room Color',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: 'random',
                        label: Text(
                          isAr ? 'عشوائي' : 'Random',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                      ButtonSegment(
                        value: 'white',
                        label: Text(
                          isAr ? 'أبيض' : 'White',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                      ButtonSegment(
                        value: 'black',
                        label: Text(
                          isAr ? 'أسود' : 'Black',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    ],
                    selected: {mp.preferredSide},
                    onSelectionChanged: (v) => ctrl.setPreferredSide(v.first),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: mp.isBusy ? null : ctrl.startQuickMatch,
                      icon: const Icon(Icons.flash_on_rounded),
                      label: Text(
                        isAr ? 'مطابقة سريعة أونلاين' : 'Quick Online Match',
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: mp.isBusy ? null : ctrl.createRoom,
                      icon: const Icon(Icons.vpn_key_outlined),
                      label: Text(
                        isAr ? 'إنشاء غرفة لصديق' : 'Create Friend Room',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: LotusSectionHeader(
                    title: isAr
                        ? 'اللاعبون المتصلون الآن (${mp.onlinePlayers.length})'
                        : 'Players Online Now (${mp.onlinePlayers.length})',
                  ),
                ),
                IconButton(
                  tooltip: isAr ? 'تحديث المتصلين' : 'Refresh online',
                  onPressed: ctrl.connectLobby,
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 20,
                    color: mp.lobbyConnected ? AppColors.emerald : muted,
                  ),
                ),
              ],
            ),
            if (mp.onlinePlayers.isEmpty)
              LotusElevatedCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      mp.lobbyConnected
                          ? Icons.people_outline_rounded
                          : Icons.wifi_tethering_outlined,
                      size: 20,
                      color: muted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isAr
                            ? 'لا يوجد لاعبون آخرون في اللوبي الآن — أرسل كود الغرفة أو ابدأ مطابقة سريعة.'
                            : 'No other players in the lobby right now — share a room code or start Quick Match.',
                        style: TextStyle(fontSize: 12.5, color: muted),
                      ),
                    ),
                  ],
                ),
              )
            else
              LotusGroupedList(
                children: mp.onlinePlayers.map((p) {
                  final isBusyPlayer = p.status == 'playing';
                  final statusLabel = switch (p.status) {
                    'playing' => isAr ? 'في مباراة' : 'In Game',
                    'queueing' => isAr ? 'يبحث عن خصم' : 'Queueing',
                    _ => isAr ? 'متصل الآن' : 'Online',
                  };
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isBusyPlayer ? AppColors.amber : AppColors.emerald,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${p.displayName} (${p.elo})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                              Text(
                                statusLabel,
                                style: TextStyle(fontSize: 11.5, color: muted),
                              ),
                            ],
                          ),
                        ),
                        FilledButton.tonal(
                          onPressed: isBusyPlayer || mp.outgoingChallenge != null
                              ? null
                              : () => ctrl.sendChallenge(p.userId),
                          child: Text(isAr ? 'تحدّي' : 'Challenge'),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            const SizedBox(height: 18),
            LotusSectionHeader(
              title: isAr ? 'الانضمام بكود غرفة' : 'Join with Room Code',
            ),
            LotusElevatedCard(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _roomCodeCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        hintText: isAr ? 'مثال: 7K4P2M' : 'e.g. 7K4P2M',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: mp.isBusy
                        ? null
                        : () => ctrl.joinRoom(_roomCodeCtrl.text),
                    child: Text(isAr ? 'دخول' : 'Join'),
                  ),
                ],
              ),
            ),
            if (mp.history != null && mp.history!.games.isNotEmpty) ...[
              const SizedBox(height: 20),
              LotusSectionHeader(
                title: isAr ? 'مبارياتك المباشرة الأخيرة' : 'Recent Online Games',
              ),
              LotusGroupedList(
                children: mp.history!.games.take(6).map((g) {
                  return LotusListRow(
                    icon: Icons.public_rounded,
                    title: '${g.whiteName} ${isAr ? 'ضد' : 'vs'} ${g.blackName}',
                    subtitle: isAr
                        ? '${g.result} • ${g.movesUci.length} نقلة'
                        : '${g.result} • ${g.movesUci.length} plies',
                    trailingText: isAr ? 'تحليل' : 'Review',
                    onTap: () {
                      if (g.pgn.trim().isNotEmpty) {
                        ref
                            .read(reviewControllerProvider.notifier)
                            .analyzePgn(g.pgn);
                        context.go('/games');
                      }
                    },
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQueueing(
    BuildContext context,
    MultiplayerState mp,
    MultiplayerController ctrl,
    bool isAr,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: LotusElevatedCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                isAr
                    ? 'جاري البحث عن خصم أونلاين...'
                    : 'Searching for an online opponent...',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: ctrl.cancelQueue,
                child: Text(isAr ? 'إلغاء البحث' : 'Cancel Search'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWaitingRoom(
    BuildContext context,
    MultiplayerState mp,
    MultiplayerController ctrl,
    bool isAr,
  ) {
    final code = mp.game?.roomCode ?? '------';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: LotusElevatedCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isAr ? 'كود الغرفة لصديقك' : 'Share Room Code',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              SelectableText(
                code,
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 6,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: code));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isAr ? 'تم نسخ الكود ✓' : 'Room code copied ✓',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: Text(isAr ? 'نسخ الكود' : 'Copy Code'),
                  ),
                  OutlinedButton(
                    onPressed: ctrl.backToLobby,
                    child: Text(isAr ? 'إلغاء' : 'Cancel'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLiveGame(
    BuildContext context,
    AppSettings settings,
    MultiplayerState mp,
    MultiplayerController ctrl,
    bool isAr,
  ) {
    final g = mp.game!;
    final topIsBlack = mp.orientation == Side.white;
    final topName = topIsBlack
        ? '${g.blackName} (${g.blackElo})'
        : '${g.whiteName} (${g.whiteElo})';
    final bottomName = topIsBlack
        ? '${g.whiteName} (${g.whiteElo})'
        : '${g.blackName} (${g.blackElo})';
    final mySideStr = g.mySide;
    final hasIncomingDraw =
        g.drawOfferBy != null && mySideStr != null && g.drawOfferBy != mySideStr;

    final playerSide = mp.phase != MultiplayerPhase.playing || mp.mySide == null
        ? PlayerSide.none
        : (mp.mySide == Side.white ? PlayerSide.white : PlayerSide.black);

    return LayoutBuilder(
      builder: (context, constraints) {
        final boardSize = math
            .min(constraints.maxWidth - 16, constraints.maxHeight - 230)
            .clamp(220.0, 560.0);

        return Column(
          children: [
            if (mp.errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                child: LotusFeedbackBanner(
                  isSuccess: false,
                  text: mp.errorMessage!,
                ),
              ),
            if (hasIncomingDraw)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                child: LotusElevatedCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          isAr ? 'الخصم يعرض التعادل' : 'Opponent offers a draw',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      TextButton(
                        onPressed: ctrl.declineDraw,
                        child: Text(isAr ? 'رفض' : 'Decline'),
                      ),
                      FilledButton(
                        onPressed: ctrl.acceptDraw,
                        child: Text(isAr ? 'قبول' : 'Accept'),
                      ),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsetsDirectional.only(end: 7),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: mp.opponentConnected
                          ? AppColors.emerald
                          : AppColors.amber,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      mp.opponentConnected
                          ? topName
                          : '$topName • ${isAr ? 'منقطع' : 'Reconnecting'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  _IsolatedMpClock(isBlackSide: topIsBlack),
                ],
              ),
            ),
            ChessBoardWrapper(
              size: boardSize,
              orientation: mp.orientation,
              boardTheme: settings.boardTheme,
              pieceSet: settings.pieceSet,
              showCoordinates: settings.showCoordinates,
              onMove: (move, {viaDragAndDrop}) => ctrl.sendMove(move),
              gameData: GameData(
                fen: mp.position.fen,
                playerSide: playerSide,
                sideToMove: mp.position.turn,
                validMoves: mp.isMyTurn ? makeLegalMoves(mp.position) : const {},
                lastMove: mp.lastMove,
                kingSquareInCheck: mp.position.isCheck
                    ? mp.position.board.kingOf(mp.position.turn)
                    : null,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      bottomName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  _IsolatedMpClock(isBlackSide: !topIsBlack),
                ],
              ),
            ),
            const Spacer(),
            if (mp.phase == MultiplayerPhase.finished)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: LotusElevatedCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      Text(
                        '${g.result} • ${_formatTermination(g.termination, isAr)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      if (g.mySide != null &&
                          (g.mySide == 'white'
                                  ? g.eloDeltaWhite
                                  : g.eloDeltaBlack) !=
                              null) ...[
                        const SizedBox(height: 4),
                        Builder(
                          builder: (_) {
                            final d = (g.mySide == 'white'
                                ? g.eloDeltaWhite
                                : g.eloDeltaBlack)!;
                            final signed = d >= 0 ? '+$d' : '$d';
                            return Text(
                              isAr
                                  ? 'تغيير تقييم الأونلاين: $signed Elo'
                                  : 'Live Elo change: $signed',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: d >= 0 ? AppColors.emerald : AppColors.coral,
                              ),
                            );
                          },
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (g.pgn.trim().isNotEmpty)
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  ref
                                      .read(reviewControllerProvider.notifier)
                                      .analyzePgn(g.pgn);
                                  context.go('/games');
                                },
                                icon: const Icon(Icons.analytics_outlined),
                                label: Text(isAr ? 'تحليل' : 'Review'),
                              ),
                            ),
                          if (g.pgn.trim().isNotEmpty)
                            const SizedBox(width: 8),
                          if (g.mySide != null && g.status == 'finished')
                            Expanded(
                              child: OutlinedButton(
                                onPressed: g.rematchOfferBy == g.mySide
                                    ? null
                                    : (g.rematchOfferBy != null
                                          ? ctrl.acceptRematch
                                          : ctrl.offerRematch),
                                child: Text(
                                  g.rematchOfferBy == g.mySide
                                      ? (isAr ? 'بانتظار الخصم' : 'Sent...')
                                      : (g.rematchOfferBy != null
                                            ? (isAr ? 'قبول الإعادة' : 'Accept Rematch')
                                            : (isAr ? 'إعادة' : 'Rematch')),
                                ),
                              ),
                            ),
                          if (g.mySide != null && g.status == 'finished')
                            const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              onPressed: ctrl.backToLobby,
                              child: Text(isAr ? 'العودة للوبي' : 'Lobby'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: isAr ? 'عكس الرقعة' : 'Flip board',
                      onPressed: ctrl.flipBoard,
                      icon: const Icon(Icons.swap_vert_rounded),
                    ),
                    TextButton.icon(
                      onPressed: ctrl.offerDraw,
                      icon: const Icon(Icons.handshake_outlined, size: 18),
                      label: Text(isAr ? 'تعادل' : 'Draw'),
                    ),
                    TextButton.icon(
                      onPressed: g.movesUci.length < 2
                          ? ctrl.abort
                          : () => _confirmResign(context, ctrl, isAr),
                      icon: const Icon(Icons.flag_outlined, size: 18),
                      label: Text(
                        g.movesUci.length < 2
                            ? (isAr ? 'إلغاء' : 'Abort')
                            : (isAr ? 'استسلام' : 'Resign'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  static String _formatTermination(String? raw, bool isAr) {
    final t = (raw ?? 'finished').trim().toLowerCase();
    if (!isAr) return t;
    return switch (t) {
      'checkmate' => 'كش مات',
      'resign' => 'استسلام',
      'timeout' => 'انتهاء الوقت',
      'stalemate' => 'تعادل بالخنق',
      'draw' || 'agreement' => 'تعادل',
      'insufficient' => 'مادة غير كافية',
      'threefold' => 'تكرار ثلاثي',
      'aborted' => 'مباراة ملغاة',
      _ => 'انتهت المباراة',
    };
  }

  Future<void> _confirmResign(
    BuildContext context,
    MultiplayerController ctrl,
    bool isAr,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'تأكيد الاستسلام' : 'Confirm Resignation'),
        content: Text(
          isAr
              ? 'هل أنت متأكد من الاستسلام وإنهاء هذه المباراة؟'
              : 'Are you sure you want to resign this rated game?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isAr ? 'استسلام' : 'Resign'),
          ),
        ],
      ),
    );
    if (ok == true) ctrl.resign();
  }
}

class _IsolatedMpClock extends ConsumerWidget {
  const _IsolatedMpClock({required this.isBlackSide});

  final bool isBlackSide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ms = ref.watch(
      mpClockProvider.select(
        (c) => isBlackSide ? c.blackRemainingMs : c.whiteRemainingMs,
      ),
    );
    return Text(
      _MultiplayerScreenState._formatClock(ms),
      style: const TextStyle(
        fontWeight: FontWeight.w800,
        fontSize: 16,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}
