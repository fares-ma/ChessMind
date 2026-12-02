using ChessMind.Core.Chess;
using ChessMind.Core.Data;

namespace ChessMind.Core.Engine;

public sealed record BookMoveOption(string Uci, int Weight);

/// <summary>
/// Built-in weighted opening book covering 65+ transposed master and club positions
/// constructed directly from legal ChessPosition sequences so every FEN key and UCI move
/// matches engine state exactly.
/// </summary>
public static class OpeningBook
{
    private static readonly IReadOnlyDictionary<string, IReadOnlyList<BookMoveOption>> Positions = BuildBook();

    public static int PositionCount => Positions.Count;

    public static string PositionKey(string fen)
    {
        if (string.IsNullOrWhiteSpace(fen))
            return string.Empty;

        string[] parts = fen.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        return parts.Length >= 4
            ? $"{parts[0]} {parts[1]} {parts[2]} {parts[3]}"
            : fen.Trim();
    }

    public static IReadOnlyList<BookMoveOption> GetBookMoves(string fen)
    {
        string key = PositionKey(fen);
        return Positions.TryGetValue(key, out IReadOnlyList<BookMoveOption>? moves)
            ? moves
            : Array.Empty<BookMoveOption>();
    }

    public static string? Probe(ChessPosition pos, Random? rng = null, int maxFullMove = 12)
    {
        if (pos.FullMoveNumber > maxFullMove)
            return null;

        IReadOnlyList<BookMoveOption> options = GetBookMoves(pos.ToFen());
        if (options.Count == 0)
            return null;

        // Filter to strictly legal moves as defense-in-depth.
        List<BookMoveOption> legalOptions = [];
        int totalWeight = 0;
        foreach (BookMoveOption opt in options)
        {
            if (ChessMove.TryParseUci(opt.Uci, out ChessMove move) && pos.IsLegal(move))
            {
                legalOptions.Add(opt);
                totalWeight += Math.Max(1, opt.Weight);
            }
        }

        if (legalOptions.Count == 0)
            return null;

        Random random = rng ?? Random.Shared;
        int roll = random.Next(totalWeight);
        int cumulative = 0;
        foreach (BookMoveOption opt in legalOptions)
        {
            cumulative += Math.Max(1, opt.Weight);
            if (roll < cumulative)
                return opt.Uci;
        }

        return legalOptions[0].Uci;
    }

    public static EcoOpeningLine? IdentifyEcoOpening(
        IReadOnlyList<string> movesUci,
        IReadOnlyList<EcoOpeningLine>? extraLines = null) =>
        EcoDatabase.Instance.IdentifyOpening(movesUci, extraLines);

    private sealed record BookLine(IReadOnlyList<string> Moves, int Weight);

    private static IReadOnlyDictionary<string, IReadOnlyList<BookMoveOption>> BuildBook()
    {
        List<BookLine> lines =
        [
            // Core first moves & Open Games (e4 e5)
            new(["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "a7a6", "b5a4", "g8f6", "e1g1", "f8e7"], 40), // Ruy Lopez Morphy
            new(["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "g8f6", "e1g1", "f6e4"], 22), // Berlin
            new(["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "c2c3", "g8f6", "d2d3", "d7d6"], 36), // Italian Giuoco Piano
            new(["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "d2d3", "f8e7"], 26), // Two Knights solid
            new(["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "f3g5", "d7d5", "e4d5", "c6a5"], 18), // Fried Liver defense
            new(["e2e4", "e7e5", "g1f3", "b8c6", "d2d4", "e5d4", "f3d4", "f8c5"], 20), // Scotch
            new(["e2e4", "e7e5", "g1f3", "g8f6", "f3e5", "d7d6", "e5f3", "f6e4", "d2d4", "d6d5"], 20), // Petrov
            new(["e2e4", "e7e5", "g1f3", "d7d6", "d2d4", "e5d4", "f3d4", "g8f6", "b1c3"], 12), // Philidor
            new(["e2e4", "e7e5", "b1c3", "g8f6", "f1c4", "f6e4"], 14), // Vienna

            // Sicilian Defense (e4 c5)
            new(["e2e4", "c7c5", "g1f3", "d7d6", "d2d4", "c5d4", "f3d4", "g8f6", "b1c3", "a7a6"], 38), // Najdorf
            new(["e2e4", "c7c5", "g1f3", "d7d6", "d2d4", "c5d4", "f3d4", "g8f6", "b1c3", "g7g6"], 22), // Dragon
            new(["e2e4", "c7c5", "g1f3", "b8c6", "d2d4", "c5d4", "f3d4", "e7e6"], 22), // Taimanov
            new(["e2e4", "c7c5", "g1f3", "e7e6", "d2d4", "c5d4", "f3d4", "a7a6"], 16), // Kan
            new(["e2e4", "c7c5", "c2c3", "d7d5", "e4d5", "d8d5", "d2d4", "g8f6"], 18), // Alapin
            new(["e2e4", "c7c5", "b1c3", "b8c6", "g2g3", "g7g6", "f1g2", "f8g7"], 14), // Closed Sicilian

            // French & Caro-Kann & Scandinavian
            new(["e2e4", "e7e6", "d2d4", "d7d5", "b1c3", "g8f6", "c1g5", "f8e7"], 22), // French Classical
            new(["e2e4", "e7e6", "d2d4", "d7d5", "e4e5", "c7c5", "c2c3", "b8c6"], 22), // French Advance
            new(["e2e4", "e7e6", "d2d4", "d7d5", "b1d2", "g8f6", "e4e5", "f6d7"], 16), // French Tarrasch
            new(["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "c8f5"], 26), // Caro-Kann Classical
            new(["e2e4", "c7c6", "d2d4", "d7d5", "e4e5", "c8f5", "g1f3", "e7e6"], 24), // Caro-Kann Advance
            new(["e2e4", "d7d5", "e4d5", "d8d5", "b1c3", "d5a5", "d2d4", "g8f6"], 14), // Scandinavian
            new(["e2e4", "d7d6", "d2d4", "g8f6", "b1c3", "g7g6", "g1f3", "f8g7"], 14), // Pirc

            // Queen's Pawn Openings (d4 d5 / d4 Nf6)
            new(["d2d4", "d7d5", "c2c4", "e7e6", "b1c3", "g8f6", "c1g5", "f8e7"], 34), // QGD
            new(["d2d4", "d7d5", "c2c4", "c7c6", "g1f3", "g8f6", "b1c3", "d5c4"], 28), // Slav
            new(["d2d4", "d7d5", "c1f4", "g8f6", "e2e3", "e7e6", "g1f3", "f8d6"], 30), // London System
            new(["d2d4", "g8f6", "c1f4", "d7d5", "e2e3", "c7c5", "c2c3", "b8c6"], 24), // London vs Nf6
            new(["d2d4", "g8f6", "c2c4", "g7g6", "b1c3", "f8g7", "e2e4", "d7d6", "g1f3", "e8g8"], 30), // King's Indian
            new(["d2d4", "g8f6", "c2c4", "e7e6", "b1c3", "f8b4", "e2e3", "e8g8"], 26), // Nimzo-Indian
            new(["d2d4", "g8f6", "c2c4", "e7e6", "g1f3", "b7b6", "g2g3", "c8b7"], 18), // Queen's Indian
            new(["d2d4", "g8f6", "c2c4", "g7g6", "b1c3", "d7d5", "c4d5", "f6d5"], 18), // Grunfeld

            // English & Reti
            new(["c2c4", "e7e5", "b1c3", "g8f6", "g1f3", "b8c6", "g2g3"], 18),
            new(["c2c4", "g8f6", "b1c3", "e7e6", "g1f3", "d7d5", "d2d4"], 16),
            new(["g1f3", "d7d5", "d2d4", "g8f6", "c2c4", "e7e6", "g2g3"], 16)
        ];

        foreach (EcoOpeningLine eco in EcoOpeningsData.All)
        {
            if (eco.MovesUci.Count > 0)
                lines.Add(new BookLine(eco.MovesUci, 18));
        }

        foreach (OpeningCourse course in OpeningsData.All)
        {
            foreach (OpeningLine line in course.Lines)
            {
                if (line.Steps.Count > 0)
                    lines.Add(new BookLine(line.Steps.Select(s => s.Uci).ToArray(), 24));
            }
        }

        Dictionary<string, Dictionary<string, int>> map = new(StringComparer.Ordinal);
        foreach (BookLine line in lines)
        {
            ChessPosition pos = ChessPosition.Initial();
            foreach (string uci in line.Moves)
            {
                if (!ChessMove.TryParseUci(uci, out ChessMove move) || !pos.IsLegal(move))
                    break;

                string key = PositionKey(pos.ToFen());
                if (!map.TryGetValue(key, out Dictionary<string, int>? weights))
                {
                    weights = new Dictionary<string, int>(StringComparer.Ordinal);
                    map[key] = weights;
                }

                weights[uci] = weights.TryGetValue(uci, out int existing)
                    ? existing + line.Weight
                    : line.Weight;

                pos = pos.PlayUnchecked(move);
            }
        }

        Dictionary<string, IReadOnlyList<BookMoveOption>> frozen = new(map.Count, StringComparer.Ordinal);
        foreach ((string key, Dictionary<string, int> weights) in map)
        {
            List<BookMoveOption> list = new(weights.Count);
            foreach ((string uci, int weight) in weights)
                list.Add(new BookMoveOption(uci, weight));

            list.Sort((a, b) => b.Weight.CompareTo(a.Weight));
            frozen[key] = list;
        }

        return frozen;
    }
}
