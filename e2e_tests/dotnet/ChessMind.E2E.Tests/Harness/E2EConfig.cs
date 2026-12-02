using System.Net.Http.Headers;
using System.Text.Json;

namespace ChessMind.E2E.Tests.Harness;

public sealed class E2EConfig
{
    public string Mode { get; init; } = "selftest";
    public string BaseUrl { get; init; } = "";
    public string AuthHeaderName { get; init; } = "X-ChessMind-Key";
    public IReadOnlyDictionary<string, string> Keys { get; init; } = new Dictionary<string, string>();
    public string SshHost { get; init; } = "fares";
    public string RemoteStackDir { get; init; } = "/home/fares/stacks/chessmind";
    public int RemoteContainerPort { get; init; } = 8090;
    public string TunnelDomain { get; init; } = "chess.digitbox.tech";
    public string RepoRoot { get; init; } = "";
    public E2EPaths Paths { get; init; } = new();
    public E2EThresholds Thresholds { get; init; } = new();

    public bool IsLive => string.Equals(Mode, "live", StringComparison.OrdinalIgnoreCase);
    public bool IsPredeploy => string.Equals(Mode, "predeploy", StringComparison.OrdinalIgnoreCase);
    public bool IsSelfTest => string.Equals(Mode, "selftest", StringComparison.OrdinalIgnoreCase);

    public string KeyU1 => Keys.TryGetValue("u1", out var k) ? k : "";
    public string KeyU2 => Keys.TryGetValue("u2", out var k) ? k : "";
    public string KeyU3 => Keys.TryGetValue("u3", out var k) ? k : "";

    public static E2EConfig Load()
    {
        string mode = (Environment.GetEnvironmentVariable("CHESSMIND_E2E_MODE") ?? "selftest").Trim().ToLowerInvariant();
        string repoRoot = ResolveRepoRoot();
        string? explicitConfigPath = Environment.GetEnvironmentVariable("CHESSMIND_E2E_CONFIG");
        string configPath = !string.IsNullOrWhiteSpace(explicitConfigPath)
            ? explicitConfigPath
            : Path.Combine(
                repoRoot,
                "e2e_tests",
                "config",
                mode == "live" ? "e2e.live.example.json" : "e2e.predeploy.json");

        if (!File.Exists(configPath))
        {
            throw new FileNotFoundException($"E2E config file not found at '{configPath}'.");
        }

        using var doc = JsonDocument.Parse(File.ReadAllText(configPath));
        var root = doc.RootElement;

        string authHeader = root.TryGetProperty("authHeaderName", out var ah) && ah.ValueKind == JsonValueKind.String
            ? ah.GetString() ?? "X-ChessMind-Key"
            : "X-ChessMind-Key";

        string baseUrl = root.TryGetProperty("baseUrl", out var bu) && bu.ValueKind == JsonValueKind.String
            ? bu.GetString() ?? ""
            : "";

        string? envBaseUrl = Environment.GetEnvironmentVariable("CHESSMIND_BASE_URL");
        if (!string.IsNullOrWhiteSpace(envBaseUrl))
        {
            baseUrl = envBaseUrl.Trim().TrimEnd('/');
        }
        else if (mode != "live")
        {
            // In selftest/predeploy, empty baseUrl triggers in-process Kestrel MockChessMindServer
            baseUrl = baseUrl.Trim().TrimEnd('/');
        }

        var keys = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (mode == "live")
        {
            string u1Env = "CHESSMIND_KEY_1";
            string u2Env = "CHESSMIND_KEY_2";
            string u3Env = "CHESSMIND_KEY_3";
            if (root.TryGetProperty("keyEnvVars", out var kev) && kev.ValueKind == JsonValueKind.Object)
            {
                if (kev.TryGetProperty("u1", out var v1) && v1.GetString() is { Length: > 0 } s1) u1Env = s1;
                if (kev.TryGetProperty("u2", out var v2) && v2.GetString() is { Length: > 0 } s2) u2Env = s2;
                if (kev.TryGetProperty("u3", out var v3) && v3.GetString() is { Length: > 0 } s3) u3Env = s3;
            }
            keys["u1"] = Environment.GetEnvironmentVariable(u1Env) ?? "";
            keys["u2"] = Environment.GetEnvironmentVariable(u2Env) ?? "";
            keys["u3"] = Environment.GetEnvironmentVariable(u3Env) ?? "";
            if (string.IsNullOrWhiteSpace(keys["u1"]) || string.IsNullOrWhiteSpace(keys["u2"]) || string.IsNullOrWhiteSpace(keys["u3"]))
            {
                throw new InvalidOperationException(
                    $"Live mode requires non-empty environment variables '{u1Env}', '{u2Env}', '{u3Env}'.");
            }
        }
        else
        {
            if (root.TryGetProperty("mockKeys", out var mk) && mk.ValueKind == JsonValueKind.Object)
            {
                foreach (var prop in mk.EnumerateObject())
                {
                    keys[prop.Name] = prop.Value.GetString() ?? "";
                }
            }
            if (keys.Count == 0)
            {
                keys["u1"] = "test-key-u1-predeploy";
                keys["u2"] = "test-key-u2-predeploy";
                keys["u3"] = "test-key-u3-predeploy";
            }
        }

        var pathsEl = root.GetProperty("paths");
        var paths = new E2EPaths
        {
            SharedContractsDir = ResolveRel(repoRoot, pathsEl.GetProperty("sharedContractsDir").GetString()!),
            SharedEtlDir = ResolveRel(repoRoot, pathsEl.GetProperty("sharedEtlDir").GetString()!),
            SharedContentDir = ResolveRel(repoRoot, pathsEl.GetProperty("sharedContentDir").GetString()!),
            ServerDir = ResolveRel(repoRoot, pathsEl.GetProperty("serverDir").GetString()!),
            ServerComposeFile = ResolveRel(repoRoot, pathsEl.GetProperty("serverComposeFile").GetString()!),
            MauiApk = ResolveRel(repoRoot, pathsEl.GetProperty("mauiApk").GetString()!),
            FlutterApk = ResolveRel(repoRoot, pathsEl.GetProperty("flutterApk").GetString()!),
            LotusApk = ResolveRel(repoRoot, pathsEl.GetProperty("lotusApk").GetString()!)
        };

        var thEl = root.GetProperty("thresholds");
        var thresholds = new E2EThresholds
        {
            MinPuzzlesCount = thEl.GetProperty("minPuzzlesCount").GetInt32(),
            MinOpeningsCount = thEl.GetProperty("minOpeningsCount").GetInt32(),
            ExpectedChapters = thEl.GetProperty("expectedChapters").GetInt32(),
            ExpectedSections = thEl.GetProperty("expectedSections").GetInt32(),
            ExpectedLessons = thEl.GetProperty("expectedLessons").GetInt32(),
            ExpectedSnippets = thEl.GetProperty("expectedSnippets").GetInt32(),
            ExpectedLessonSnippets = thEl.GetProperty("expectedLessonSnippets").GetInt32(),
            ExpectedKeyPositionSnippets = thEl.GetProperty("expectedKeyPositionSnippets").GetInt32(),
            ExpectedPlayableExerciseSnippets = thEl.GetProperty("expectedPlayableExerciseSnippets").GetInt32(),
            ExpectedPuzzleSnippets = thEl.GetProperty("expectedPuzzleSnippets").GetInt32(),
            ExpectedMoveToPlaySnippets = thEl.GetProperty("expectedMoveToPlaySnippets").GetInt32(),
            ExpectedMoveToSquareSnippets = thEl.GetProperty("expectedMoveToSquareSnippets").GetInt32(),
            ExpectedMoveFourTimesSnippets = thEl.GetProperty("expectedMoveFourTimesSnippets").GetInt32(),
            ExpectedQuizzes = thEl.GetProperty("expectedQuizzes").GetInt32(),
            ExpectedArrows = thEl.GetProperty("expectedArrows").GetInt32(),
            ExpectedCircles = thEl.GetProperty("expectedCircles").GetInt32(),
            MinArabicUiKeys = thEl.GetProperty("minArabicUiKeys").GetInt32(),
            MinArabicOpeningNames = thEl.GetProperty("minArabicOpeningNames").GetInt32(),
            MinArabicEndgameKeys = thEl.GetProperty("minArabicEndgameKeys").GetInt32(),
            MinEndgames = thEl.GetProperty("minEndgames").GetInt32(),
            MinMasterGames = thEl.GetProperty("minMasterGames").GetInt32(),
            MaxConcurrentAnalyses = thEl.GetProperty("maxConcurrentAnalyses").GetInt32(),
            ContainerMemLimitMb = thEl.GetProperty("containerMemLimitMb").GetInt32()
        };

        return new E2EConfig
        {
            Mode = mode,
            BaseUrl = baseUrl,
            AuthHeaderName = authHeader,
            Keys = keys,
            SshHost = root.TryGetProperty("sshHost", out var sh) ? sh.GetString() ?? "fares" : "fares",
            RemoteStackDir = root.TryGetProperty("remoteStackDir", out var rs) ? rs.GetString() ?? "/home/fares/stacks/chessmind" : "/home/fares/stacks/chessmind",
            RemoteContainerPort = root.TryGetProperty("remoteContainerPort", out var rp) ? rp.GetInt32() : 8090,
            TunnelDomain = root.TryGetProperty("tunnelDomain", out var td) ? td.GetString() ?? "chess.digitbox.tech" : "chess.digitbox.tech",
            RepoRoot = repoRoot,
            Paths = paths,
            Thresholds = thresholds
        };
    }

    public HttpClient CreateHttpClient(string? userOrKey = "u1", Uri? overrideBaseUri = null, TimeSpan? timeout = null)
    {
        var baseUri = overrideBaseUri ?? (string.IsNullOrWhiteSpace(BaseUrl)
            ? throw new InvalidOperationException("BaseUrl is empty and no overrideBaseUri was supplied.")
            : new Uri(BaseUrl.EndsWith('/') ? BaseUrl : BaseUrl + "/"));

        var client = new HttpClient
        {
            BaseAddress = baseUri,
            Timeout = timeout ?? TimeSpan.FromSeconds(30)
        };
        client.DefaultRequestHeaders.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));

        if (!string.IsNullOrEmpty(userOrKey))
        {
            string resolvedKey = Keys.TryGetValue(userOrKey, out var mapped) ? mapped : userOrKey;
            client.DefaultRequestHeaders.TryAddWithoutValidation(AuthHeaderName, resolvedKey);
        }

        return client;
    }

    private static string ResolveRepoRoot()
    {
        string? dir = AppContext.BaseDirectory;
        while (!string.IsNullOrEmpty(dir))
        {
            if (Directory.Exists(Path.Combine(dir, "e2e_tests")) &&
                Directory.Exists(Path.Combine(dir, "ChessMindMaui")))
            {
                return dir;
            }
            dir = Directory.GetParent(dir)?.FullName;
        }
        throw new DirectoryNotFoundException("Could not locate Chess repository root from AppContext.BaseDirectory.");
    }

    private static string ResolveRel(string root, string rel) =>
        Path.GetFullPath(Path.Combine(root, rel.Replace('/', Path.DirectorySeparatorChar)));
}

public sealed class E2EPaths
{
    public string SharedContractsDir { get; init; } = "";
    public string SharedEtlDir { get; init; } = "";
    public string SharedContentDir { get; init; } = "";
    public string ServerDir { get; init; } = "";
    public string ServerComposeFile { get; init; } = "";
    public string MauiApk { get; init; } = "";
    public string FlutterApk { get; init; } = "";
    public string LotusApk { get; init; } = "";
}

public sealed class E2EThresholds
{
    public int MinPuzzlesCount { get; init; } = 150000;
    public int MinOpeningsCount { get; init; } = 250000;
    public int ExpectedChapters { get; init; } = 14;
    public int ExpectedSections { get; init; } = 42;
    public int ExpectedLessons { get; init; } = 162;
    public int ExpectedSnippets { get; init; } = 5297;
    public int ExpectedLessonSnippets { get; init; } = 4435;
    public int ExpectedKeyPositionSnippets { get; init; } = 381;
    public int ExpectedPlayableExerciseSnippets { get; init; } = 206;
    public int ExpectedPuzzleSnippets { get; init; } = 188;
    public int ExpectedMoveToPlaySnippets { get; init; } = 60;
    public int ExpectedMoveToSquareSnippets { get; init; } = 22;
    public int ExpectedMoveFourTimesSnippets { get; init; } = 5;
    public int ExpectedQuizzes { get; init; } = 148;
    public int ExpectedArrows { get; init; } = 3889;
    public int ExpectedCircles { get; init; } = 325;
    public int MinArabicUiKeys { get; init; } = 1365;
    public int MinArabicOpeningNames { get; init; } = 1767;
    public int MinArabicEndgameKeys { get; init; } = 3005;
    public int MinEndgames { get; init; } = 60;
    public int MinMasterGames { get; init; } = 17;
    public int MaxConcurrentAnalyses { get; init; } = 2;
    public int ContainerMemLimitMb { get; init; } = 1280;
}
