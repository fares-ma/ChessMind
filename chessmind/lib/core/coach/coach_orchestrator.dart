import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/chessmind_api_client.dart';
import '../platform/platform_compat.dart';
import '../services/external_ai_coach_service.dart';
import '../services/local_chess_coach_service.dart';
import '../storage/app_storage.dart';
import 'coach_phrases.dart';
import 'move_facts.dart';

/// Builds verifiable, `dartchess`-grounded position facts, SAN conversions,
/// and hanging-piece diagnostics shared by all coach paths (offline & cloud).
class CoachBoardFactsBuilder {
  const CoachBoardFactsBuilder._();

  /// Converts a UCI [uci] move string to legal SAN from [fen], returning
  /// `null` if [fen] cannot be parsed or [uci] is illegal in that position.
  static String? uciToSan(String fen, String? uci) {
    final raw = (uci ?? '').trim();
    if (raw.isEmpty) return null;
    try {
      final pos = Chess.fromSetup(Setup.parseFen(fen));
      final parsed = Move.parse(raw);
      final norm = legalNormalMove(pos, parsed);
      if (norm == null) return null;
      return pos.makeSan(norm).$2;
    } catch (_) {
      return null;
    }
  }

  /// Converts up to [maxPlies] UCI moves starting at [startFen] into numbered
  /// SAN strings (e.g. `['1. e4', 'c5', '2. Nf3']`), stopping at the first
  /// illegal or unparseable move.
  static List<String> pvToSanList(
    String startFen,
    List<String> uciMoves, {
    int maxPlies = 6,
  }) {
    if (uciMoves.isEmpty || maxPlies <= 0) return const [];
    try {
      Position cur = Chess.fromSetup(Setup.parseFen(startFen));
      final out = <String>[];
      for (final raw in uciMoves.take(maxPlies)) {
        final mv = Move.parse(raw);
        final norm = legalNormalMove(cur, mv);
        if (norm == null) break;
        final moveNum = cur.fullmoves;
        final isWhite = cur.turn == Side.white;
        final (next, san) = cur.makeSan(norm);
        if (isWhite) {
          out.add('$moveNum. $san');
        } else if (out.isEmpty) {
          out.add('$moveNum... $san');
        } else {
          out.add(san);
        }
        cur = next;
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Lists non-king, non-pawn pieces of [side] attacked by [side.opposite]
  /// that are either undefended or attacked by a strictly cheaper piece.
  static List<({Role role, Square square})> hangingPieces(
    Position pos,
    Side side,
  ) {
    final enemy = side.opposite;
    final out = <({Role role, Square square})>[];
    for (final sq in pos.board.bySide(side).squares) {
      final role = pos.board.roleAt(sq);
      if (role == null || role == Role.king || role == Role.pawn) continue;
      final attackers = pos.board.attacksTo(sq, enemy);
      if (attackers.isEmpty) continue;
      final defenders = pos.board.attacksTo(sq, side);
      var minAttacker = 999;
      for (final asq in attackers.squares) {
        final ar = pos.board.roleAt(asq);
        if (ar != null) {
          final v = pieceValue(ar);
          if (v < minAttacker) minAttacker = v;
        }
      }
      if (defenders.isEmpty || minAttacker < pieceValue(role)) {
        out.add((role: role, square: sq));
      }
    }
    return out;
  }

  /// Builds a concise, strictly factual board summary for LLM/offline grounding.
  static String describe(
    String fen, {
    String? bestMoveUci,
    String? playedSan,
    List<String> refutationMoves = const [],
  }) {
    final Position pos;
    try {
      pos = Chess.fromSetup(Setup.parseFen(fen));
    } catch (_) {
      return '';
    }

    final sideName = pos.turn == Side.white ? 'White' : 'Black';
    final pieceCount = pos.board.pieces.length;
    final phase = pieceCount >= 26
        ? 'opening/early middlegame'
        : (pieceCount <= 12 ? 'endgame' : 'middlegame');

    var whiteMat = 0;
    var blackMat = 0;
    for (final sq in pos.board.white.squares) {
      final r = pos.board.roleAt(sq);
      if (r != null && r != Role.king) whiteMat += pieceValue(r);
    }
    for (final sq in pos.board.black.squares) {
      final r = pos.board.roleAt(sq);
      if (r != null && r != Role.king) blackMat += pieceValue(r);
    }
    final matDiff = whiteMat - blackMat;
    final matLabel = matDiff == 0
        ? 'equal'
        : (matDiff > 0 ? 'White +$matDiff' : 'Black +${matDiff.abs()}');

    final fenFields = fen.trim().split(RegExp(r'\s+'));
    final castlingRights = fenFields.length > 2 ? fenFields[2] : '-';

    final buf = StringBuffer()
      ..writeln(
        'Side to move: $sideName | Phase: $phase ($pieceCount pieces) | Material: $matLabel | Castling: $castlingRights',
      );
    if (pos.isCheckmate) {
      buf.writeln('Status: checkmate');
    } else if (pos.isStalemate || pos.isInsufficientMaterial) {
      buf.writeln('Status: draw');
    } else if (pos.isCheck) {
      buf.writeln('Status: $sideName king is in check');
    }

    final hanging = hangingPieces(pos, pos.turn);
    if (hanging.isNotEmpty) {
      final formatted = hanging
          .take(3)
          .map((h) => '${h.role.name} on ${h.square.name}')
          .join(', ');
      buf.writeln('Exposed/hanging ($sideName): $formatted');
    }

    if (bestMoveUci != null && bestMoveUci.trim().isNotEmpty) {
      final facts = moveFactsOf(pos, Move.parse(bestMoveUci.trim()));
      if (facts != null) {
        final tags = <String>[
          if (facts.isMate) 'checkmate',
          if (!facts.isMate && facts.givesCheck) 'check',
          if (facts.isCastling) 'castling',
          if (facts.captured != null)
            facts.capturedWasUndefended
                ? 'captures undefended ${facts.captured!.name}'
                : 'captures ${facts.captured!.name}',
          if (facts.promotion != null) 'promotes to ${facts.promotion!.name}',
          if (facts.attacked != null)
            facts.attackedUndefended
                ? 'attacks undefended ${facts.attacked!.name} on ${facts.attackedSquare?.name}'
                : 'attacks ${facts.attacked!.name} on ${facts.attackedSquare?.name}',
        ];
        final suffix = tags.isEmpty ? '' : ' (${tags.join(', ')})';
        buf.writeln('Verified best move facts: ${facts.san}$suffix');
      }
    }

    if (playedSan != null && playedSan.trim().isNotEmpty) {
      final refText = refutationMoves.take(4).join(' ');
      if (refText.isNotEmpty) {
        buf.writeln(
          'Played move: ${playedSan.trim()} | Refutation line: $refText',
        );
      } else {
        buf.writeln('Played move: ${playedSan.trim()}');
      }
    }

    return buf.toString().trim();
  }
}

/// Incremental or final emission from [ChessCoachOrchestrator.ask].
class CoachUpdate {
  const CoachUpdate({
    this.answer,
    this.providerTag,
    this.byokWarning,
    this.serviceUnavailableWarning = false,
    this.errorText,
    this.isStreaming = false,
  });

  final String? answer;
  final String? providerTag;
  final String? byokWarning;
  final bool serviceUnavailableWarning;
  final String? errorText;
  final bool isStreaming;
}

/// Single entry point coordinating BYOK -> Cloud streaming/REST -> Offline
/// Stockfish + dartchess coach fallback with auto-computed board facts.
class ChessCoachOrchestrator {
  const ChessCoachOrchestrator(this._ref);

  final Ref _ref;

  Stream<CoachUpdate> ask({
    required AiCoachPositionContext context,
    required String question,
  }) async* {
    final settings = _ref.read(settingsProvider);
    final isAr = settings.isArabic;
    final dialect = settings.coachEgyptian ? 'egyptian' : 'fusha';
    final effectiveElo =
        context.playerElo ?? _ref.read(userStatsProvider).puzzleElo;
    final existingFacts = (context.boardFacts ?? '').trim();
    final autoFacts = existingFacts.isNotEmpty
        ? existingFacts
        : CoachBoardFactsBuilder.describe(
            context.fen,
            playedSan: context.playedSan,
            refutationMoves: context.refutationMoves,
          );

    final ctx = AiCoachPositionContext(
      fen: context.fen,
      fenAfter: context.fenAfter,
      playedSan: context.playedSan,
      bestMoveSan: context.bestMoveSan,
      evaluationText: context.evaluationText,
      pvMoves: context.pvMoves,
      refutationMoves: context.refutationMoves,
      userColor: context.userColor,
      dialect: context.dialect ?? dialect,
      playerElo: effectiveElo,
      boardFacts: autoFacts.isEmpty ? null : autoFacts,
      isArabic: isAr,
    );

    String? byokWarning;
    final hasPersonalByok = settings.aiProvider != ExternalAiProvider.none &&
        settings.aiApiKey.trim().isNotEmpty;

    try {
      // 1. Direct BYOK AI provider (Gemini / OpenAI / Claude / Custom).
      if (hasPersonalByok) {
        try {
          final reply = await _ref.read(externalAiCoachProvider).askCoach(
                provider: settings.aiProvider,
                apiKey: settings.aiApiKey,
                model: settings.aiModel,
                customEndpoint: settings.aiCustomEndpoint,
                context: ctx,
                question: question,
              );
          if (reply.success) {
            yield CoachUpdate(
              answer: reply.text,
              providerTag: settings.aiProvider.label(isAr),
            );
            return;
          }
          final fallbackMsg = (reply.errorMessage ?? '').trim();
          byokWarning = fallbackMsg.isNotEmpty
              ? fallbackMsg
              : CoachPhrases.aiCoachFallbackLocal.of(settings);
          yield CoachUpdate(byokWarning: byokWarning);
        } catch (_) {
          byokWarning = CoachPhrases.aiCoachFallbackLocal.of(settings);
          yield CoachUpdate(byokWarning: byokWarning);
        }
      }

      // 2. Managed Cloud AI Coach (SSE stream with non-stream fallback).
      if ((settings.useCloudServer || settings.cloudAiCoachEnabled) &&
          !isFlutterTestEnv) {
        try {
          final api = _ref.read(chessMindApiClientProvider);
          await api.ensureSession();
          final streamedBuf = StringBuffer();
          String? streamModel;
          var streamQuotaHit = false;
          var streamServerError = false;

          final pvLine = ctx.pvMoves.take(6).join(' ');
          final refLine = ctx.refutationMoves.take(6).join(' ');
          await for (final chunk in api.askAiCoachStream(
            fen: ctx.fen,
            question: question,
            lastMove: ctx.playedSan,
            bestMove: ctx.bestMoveSan,
            evalText: ctx.evaluationText,
            fenAfter: ctx.fenAfter,
            pvLine: pvLine.isEmpty ? null : pvLine,
            refutationLine: refLine.isEmpty ? null : refLine,
            userColor: ctx.userColor,
            dialect: ctx.dialect ?? dialect,
            playerElo: ctx.playerElo,
            boardFacts: ctx.boardFacts,
            isArabic: isAr,
          )) {
            if (chunk.errorCode == 'AI_QUOTA_EXCEEDED') {
              streamQuotaHit = true;
              break;
            }
            if (chunk.errorCode != null && chunk.errorCode!.isNotEmpty) {
              streamServerError = true;
              break;
            }
            if (chunk.model != null && chunk.model!.isNotEmpty) {
              streamModel = chunk.model!.split('/').last;
            }
            if (chunk.delta.isNotEmpty) {
              streamedBuf.write(chunk.delta);
              yield CoachUpdate(
                answer: streamedBuf.toString(),
                providerTag: (streamModel == null || streamModel.isEmpty)
                    ? (isAr ? 'المدرب السحابي' : 'Cloud AI Coach')
                    : streamModel,
                byokWarning: byokWarning,
                isStreaming: true,
              );
            }
          }
          if (streamedBuf.isNotEmpty) {
            yield CoachUpdate(
              answer: streamedBuf.toString(),
              providerTag: (streamModel == null || streamModel.isEmpty)
                  ? (isAr ? 'المدرب السحابي' : 'Cloud AI Coach')
                  : streamModel,
              byokWarning: byokWarning,
              isStreaming: false,
            );
            return;
          }

          if (!streamQuotaHit && !streamServerError) {
            final res = await api.askAiCoach(
              fen: ctx.fen,
              question: question,
              lastMove: ctx.playedSan,
              bestMove: ctx.bestMoveSan,
              evalText: ctx.evaluationText,
              fenAfter: ctx.fenAfter,
              pvLine: pvLine.isEmpty ? null : pvLine,
              refutationLine: refLine.isEmpty ? null : refLine,
              userColor: ctx.userColor,
              dialect: ctx.dialect ?? dialect,
              playerElo: ctx.playerElo,
              boardFacts: ctx.boardFacts,
              isArabic: isAr,
            );
            if (res.success && res.data != null) {
              final shortModel = res.data!.model.split('/').last;
              yield CoachUpdate(
                answer: res.data!.answer,
                providerTag: shortModel.isEmpty
                    ? (isAr ? 'المدرب السحابي' : 'Cloud AI Coach')
                    : shortModel,
                byokWarning: byokWarning,
              );
              return;
            }
            if (res.error?.code == 'AI_QUOTA_EXCEEDED') {
              streamQuotaHit = true;
            }
          }
          if (streamQuotaHit) {
            yield CoachUpdate(
              byokWarning: byokWarning,
              serviceUnavailableWarning: true,
              errorText: CoachPhrases.aiCoachQuota.of(settings),
            );
          }
        } catch (_) {
          // Fall through cleanly to the offline local coach.
        }
      }

      // 3. Offline Stockfish Multi-PV + Rust motif + dartchess facts coach.
      final localReply = await _ref.read(localChessCoachProvider).askOffline(
            context: ctx,
            question: question,
            isArabic: isAr,
            isEgyptian: settings.coachEgyptian,
          );
      yield CoachUpdate(
        answer: localReply.answer,
        providerTag: localReply.engineBadge,
        byokWarning: byokWarning,
      );
    } catch (_) {
      yield CoachUpdate(
        byokWarning: byokWarning,
        errorText: CoachPhrases.aiCoachCannotAnalyze.of(
          _ref.read(settingsProvider),
        ),
      );
    }
  }
}

final chessCoachOrchestratorProvider = Provider<ChessCoachOrchestrator>(
  (ref) => ChessCoachOrchestrator(ref),
);
