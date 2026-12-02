using ChessMind.Core.Chess;
using ChessMind.Core.Data;
using ChessMind.Core.Engine;

namespace ChessMind.Core.Services;

public sealed record OpeningTreeBranch(
    string Uci,
    string San,
    string EcoCode,
    string OpeningNameAr,
    string OpeningNameEn,
    int SubtreeLineCount,
    bool IsInRepertoire,
    bool IsMastered,
    int UserGames,
    int UserWins,
    int UserDraws,
    int UserLosses,
    double UserWinRatePct,
    int GlobalGames = 0,
    double GlobalWhitePct = 0,
    double GlobalDrawPct = 0,
    double GlobalBlackPct = 0,
    int GlobalAvgElo = 0);

public sealed record OpeningTreeSnapshot(
    string CurrentFen,
    string? MatchedEco,
    string? MatchedNameAr,
    string? MatchedNameEn,
    IReadOnlyList<OpeningTreeBranch> Branches);

/// <summary>
/// Dynamic 3,900+ ECO + Personal Repertoire + Offline Global W/D/L Stats + Personal Online Games opening tree explorer.
/// </summary>
public static class OpeningTreeService
{
    public static OpeningTreeSnapshot InspectPosition(
        IReadOnlyList<string> playedUci,
        IReadOnlyList<EcoOpeningLine>? customEcoLines = null,
        IReadOnlySet<string>? masteredLineIds = null,
        IReadOnlyList<ImportedOnlineGame>? onlineGames = null,
        string? username = null)
    {
        ChessPosition cur = ChessPosition.Initial();
        foreach (string uci in playedUci)
        {
            if (ChessMove.TryParseUci(uci, out ChessMove mv) && cur.IsLegal(mv))
                cur = cur.PlayUnchecked(mv);
            else
                break;
        }

        string currentFen = cur.ToFen();
        string currentPosKey = OpeningBook.PositionKey(currentFen);

        EcoOpeningLine? exactMatch = EcoDatabase.Instance.IdentifyOpening(playedUci, customEcoLines);
        string? matchedEco = exactMatch?.Eco;
        string? matchedNameAr = exactMatch?.NameAr;
        string? matchedNameEn = exactMatch?.NameEn;

        // Track repertoire line membership by (positionKey|uci)
        Dictionary<string, string> repertoireKeys = new(StringComparer.Ordinal);
        foreach (OpeningCourse c in OpeningsData.All)
        {
            foreach (OpeningLine l in c.Lines)
            {
                bool mastered = masteredLineIds?.Contains(l.Id) == true;
                ChessPosition lp = ChessPosition.Initial();
                foreach (OpeningStep st in l.Steps)
                {
                    if (!ChessMove.TryParseUci(st.Uci, out ChessMove mv) || !lp.IsLegal(mv)) break;
                    string key = $"{OpeningBook.PositionKey(lp.ToFen())}|{st.Uci}";
                    if (!repertoireKeys.ContainsKey(key) || mastered)
                        repertoireKeys[key] = mastered ? "M" : "R";
                    lp = lp.PlayUnchecked(mv);
                }
            }
        }

        Dictionary<string, BranchAcc> branches = new(StringComparer.Ordinal);

        // 1) Ultra-fast O(N) prefix match across all 3,900+ EcoDatabase lines + custom lines (0 board allocations)
        void ScanPrefix(IReadOnlyList<EcoOpeningLine> source)
        {
            foreach (EcoOpeningLine line in source)
            {
                if (line.MovesUci.Count <= playedUci.Count) continue;
                bool prefixMatch = true;
                for (int i = 0; i < playedUci.Count; i++)
                {
                    if (!string.Equals(line.MovesUci[i], playedUci[i], StringComparison.OrdinalIgnoreCase))
                    {
                        prefixMatch = false;
                        break;
                    }
                }
                if (!prefixMatch) continue;

                string nextUci = line.MovesUci[playedUci.Count];
                if (!ChessMove.TryParseUci(nextUci, out ChessMove mv) || !cur.IsLegal(mv))
                    continue;

                if (!branches.TryGetValue(nextUci, out BranchAcc? acc))
                {
                    string san = line.MovesSan.Count > playedUci.Count ? line.MovesSan[playedUci.Count] : cur.ToSan(mv);
                    acc = new BranchAcc(nextUci, san, line.Eco, line.NameAr, line.NameEn);
                    branches[nextUci] = acc;
                }

                acc.LineIds.Add(line.Id);
                if (line.IsCustom || repertoireKeys.ContainsKey($"{currentPosKey}|{nextUci}"))
                    acc.IsInRepertoire = true;
                if (masteredLineIds?.Contains(line.Id) == true ||
                    (repertoireKeys.TryGetValue($"{currentPosKey}|{nextUci}", out string? repFlag) && repFlag == "M"))
                    acc.IsMastered = true;
            }
        }

        if (customEcoLines is { Count: > 0 }) ScanPrefix(customEcoLines);
        ScanPrefix(EcoDatabase.Instance.AllLines);

        // 2) Full transposition match across curated EcoOpeningsData + custom lines + OpeningsData courses
        IEnumerable<EcoOpeningLine> curatedTrans = customEcoLines is { Count: > 0 }
            ? EcoOpeningsData.All.Concat(customEcoLines)
            : EcoOpeningsData.All;

        foreach (EcoOpeningLine line in curatedTrans)
        {
            ChessPosition lp = ChessPosition.Initial();
            for (int i = 0; i < line.MovesUci.Count; i++)
            {
                string stepUci = line.MovesUci[i];
                if (!ChessMove.TryParseUci(stepUci, out ChessMove mv) || !lp.IsLegal(mv))
                    break;

                if (OpeningBook.PositionKey(lp.ToFen()) == currentPosKey && cur.IsLegal(mv))
                {
                    if (!branches.TryGetValue(stepUci, out BranchAcc? acc))
                    {
                        acc = new BranchAcc(stepUci, cur.ToSan(mv), line.Eco, line.NameAr, line.NameEn);
                        branches[stepUci] = acc;
                    }
                    acc.LineIds.Add(line.Id);
                    if (line.IsCustom || repertoireKeys.ContainsKey($"{currentPosKey}|{stepUci}"))
                        acc.IsInRepertoire = true;
                    if (masteredLineIds?.Contains(line.Id) == true)
                        acc.IsMastered = true;
                }
                lp = lp.PlayUnchecked(mv);
            }
        }

        foreach (OpeningCourse c in OpeningsData.All)
        {
            foreach (OpeningLine l in c.Lines)
            {
                ChessPosition lp = ChessPosition.Initial();
                bool mastered = masteredLineIds?.Contains(l.Id) == true;
                foreach (OpeningStep st in l.Steps)
                {
                    if (!ChessMove.TryParseUci(st.Uci, out ChessMove mv) || !lp.IsLegal(mv)) break;
                    if (OpeningBook.PositionKey(lp.ToFen()) == currentPosKey && cur.IsLegal(mv))
                    {
                        if (!branches.TryGetValue(st.Uci, out BranchAcc? acc))
                        {
                            acc = new BranchAcc(st.Uci, cur.ToSan(mv), c.Eco, l.NameAr, l.NameEn);
                            branches[st.Uci] = acc;
                        }
                        acc.LineIds.Add(l.Id);
                        acc.IsInRepertoire = true;
                        if (mastered) acc.IsMastered = true;
                    }
                    lp = lp.PlayUnchecked(mv);
                }
            }
        }

        // 3) Fuse offline CC0 human/club W/D/L statistics
        OpeningPositionStats? offlineStats = OpeningStatsDatabase.Instance.StatsForPrefix(playedUci);
        if (offlineStats is not null)
        {
            foreach (OpeningMoveStat st in offlineStats.Moves)
            {
                if (!ChessMove.TryParseUci(st.Uci, out ChessMove mv) || !cur.IsLegal(mv)) continue;
                if (!branches.TryGetValue(st.Uci, out BranchAcc? acc))
                {
                    List<string> extended = [.. playedUci, st.Uci];
                    EcoOpeningLine? hit = EcoDatabase.Instance.IdentifyOpening(extended, customEcoLines);
                    acc = new BranchAcc(
                        st.Uci,
                        st.San,
                        hit?.Eco ?? (matchedEco ?? string.Empty),
                        hit?.NameAr ?? st.San,
                        hit?.NameEn ?? st.San);
                    branches[st.Uci] = acc;
                }
                acc.GlobalGames = st.TotalGames;
                acc.GlobalWhitePct = Math.Round(st.WhitePct, 1);
                acc.GlobalDrawPct = Math.Round(st.DrawPct, 1);
                acc.GlobalBlackPct = Math.Round(st.BlackPct, 1);
                acc.GlobalAvgElo = st.AvgElo;
            }
        }

        // 4) Aggregate user's real imported online games
        if (onlineGames is { Count: > 0 })
        {
            string normUser = username?.Trim() ?? string.Empty;
            foreach (ImportedOnlineGame game in onlineGames)
            {
                ParsedPgnGame? parsed = PgnParser.Parse(game.Pgn);
                if (parsed is null || parsed.Plies.Count == 0) continue;

                bool userIsWhite = !string.IsNullOrEmpty(normUser) &&
                                   string.Equals(game.White.Trim(), normUser, StringComparison.OrdinalIgnoreCase);
                bool userIsBlack = !string.IsNullOrEmpty(normUser) &&
                                   string.Equals(game.Black.Trim(), normUser, StringComparison.OrdinalIgnoreCase);

                int cap = Math.Min(parsed.Plies.Count, 18);
                for (int i = 0; i < cap; i++)
                {
                    PgnPly ply = parsed.Plies[i];
                    if (OpeningBook.PositionKey(ply.FenBefore) != currentPosKey) continue;
                    if (!cur.IsLegal(ply.Move)) continue;

                    if (!branches.TryGetValue(ply.Uci, out BranchAcc? acc))
                    {
                        acc = new BranchAcc(ply.Uci, ply.San, game.Eco ?? "", game.OpeningName ?? ply.San, game.OpeningName ?? ply.San);
                        branches[ply.Uci] = acc;
                    }

                    acc.UserGames++;
                    if (game.Result == "1/2-1/2")
                        acc.UserDraws++;
                    else if ((game.Result == "1-0" && (userIsWhite || (!userIsWhite && !userIsBlack))) ||
                             (game.Result == "0-1" && userIsBlack))
                        acc.UserWins++;
                    else
                        acc.UserLosses++;
                    break;
                }
            }
        }

        List<OpeningTreeBranch> sorted = branches.Values
            .Select(a => new OpeningTreeBranch(
                a.Uci,
                a.San,
                a.EcoCode,
                a.OpeningNameAr,
                a.OpeningNameEn,
                a.LineIds.Count,
                a.IsInRepertoire,
                a.IsMastered,
                a.UserGames,
                a.UserWins,
                a.UserDraws,
                a.UserLosses,
                a.UserGames > 0 ? Math.Round(100.0 * a.UserWins / a.UserGames, 1) : 0.0,
                a.GlobalGames,
                a.GlobalWhitePct,
                a.GlobalDrawPct,
                a.GlobalBlackPct,
                a.GlobalAvgElo))
            .OrderByDescending(b => b.IsInRepertoire)
            .ThenByDescending(b => b.UserGames)
            .ThenByDescending(b => b.GlobalGames)
            .ThenByDescending(b => b.SubtreeLineCount)
            .ThenBy(b => b.San, StringComparer.Ordinal)
            .ToList();

        return new OpeningTreeSnapshot(currentFen, matchedEco, matchedNameAr, matchedNameEn, sorted);
    }

    private sealed class BranchAcc(string uci, string san, string ecoCode, string openingNameAr, string openingNameEn)
    {
        public string Uci { get; } = uci;
        public string San { get; } = san;
        public string EcoCode { get; } = ecoCode;
        public string OpeningNameAr { get; } = openingNameAr;
        public string OpeningNameEn { get; } = openingNameEn;
        public HashSet<string> LineIds { get; } = new(StringComparer.Ordinal);
        public bool IsInRepertoire { get; set; }
        public bool IsMastered { get; set; }
        public int UserGames { get; set; }
        public int UserWins { get; set; }
        public int UserDraws { get; set; }
        public int UserLosses { get; set; }
        public int GlobalGames { get; set; }
        public double GlobalWhitePct { get; set; }
        public double GlobalDrawPct { get; set; }
        public double GlobalBlackPct { get; set; }
        public int GlobalAvgElo { get; set; }
    }
}
