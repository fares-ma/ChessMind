using System.Diagnostics;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace ChessMind.E2E.Tests.Harness;

public sealed class E2ETargetScope : IAsyncDisposable
{
    public E2EConfig Config { get; }
    public MockChessMindServer? MockServer { get; }
    public Uri BaseUri { get; }

    private E2ETargetScope(E2EConfig config, MockChessMindServer? mockServer, Uri baseUri)
    {
        Config = config;
        MockServer = mockServer;
        BaseUri = baseUri;
    }

    public static async Task<E2ETargetScope> CreateAsync(int maxConcurrentAnalyses = 2)
    {
        var cfg = E2EConfig.Load();
        if (cfg.IsLive || !string.IsNullOrWhiteSpace(cfg.BaseUrl))
        {
            string url = string.IsNullOrWhiteSpace(cfg.BaseUrl)
                ? "https://chess.digitbox.tech"
                : cfg.BaseUrl;
            var uri = new Uri(url.EndsWith('/') ? url : url + "/");
            return new E2ETargetScope(cfg, null, uri);
        }

        var mock = await MockChessMindServer.StartAsync(cfg.Keys, maxConcurrentAnalyses);
        return new E2ETargetScope(cfg, mock, mock.BaseUri);
    }

    public HttpClient CreateClient(string? userOrKey = "u1", TimeSpan? timeout = null) =>
        Config.CreateHttpClient(userOrKey, BaseUri, timeout);

    private static readonly SemaphoreSlim SshGate = new(1, 1);

    public static async Task<(int ExitCode, string StdOut, string StdErr)> RunSshAsync(
        string sshHost,
        string remoteCommand,
        int timeoutSeconds = 30)
    {
        await SshGate.WaitAsync();
        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = "ssh",
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            psi.ArgumentList.Add("-T");
            psi.ArgumentList.Add("-n");
            psi.ArgumentList.Add("-o");
            psi.ArgumentList.Add("BatchMode=yes");
            psi.ArgumentList.Add("-o");
            psi.ArgumentList.Add("ConnectTimeout=8");
            psi.ArgumentList.Add(sshHost);
            psi.ArgumentList.Add(remoteCommand);

            using var proc = Process.Start(psi) ?? throw new InvalidOperationException("Failed to start ssh process.");
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(timeoutSeconds));
            try
            {
                var stdOutTask = proc.StandardOutput.ReadToEndAsync(cts.Token);
                var stdErrTask = proc.StandardError.ReadToEndAsync(cts.Token);
                await proc.WaitForExitAsync(cts.Token);
                return (proc.ExitCode, await stdOutTask, await stdErrTask);
            }
            catch
            {
                try
                {
                    if (!proc.HasExited)
                    {
                        proc.Kill(entireProcessTree: true);
                    }
                }
                catch
                {
                    // Ignore cleanup errors on timeout.
                }
                throw;
            }
        }
        finally
        {
            SshGate.Release();
        }
    }

    public async ValueTask DisposeAsync()
    {
        if (MockServer is not null)
        {
            await MockServer.DisposeAsync();
        }
    }
}

public sealed class OfflineSyncQueue
{
    private readonly Queue<Func<JsonObject, JsonObject>> _pending = new();

    public int PendingCount => _pending.Count;

    public void Enqueue(Func<JsonObject, JsonObject> mutator) => _pending.Enqueue(mutator);

    public async Task<(bool FlushedAll, JsonObject? LatestServerState)> FlushAsync(
        HttpClient client,
        string clientApp,
        string deviceId,
        string platform,
        JsonObject? currentSeedState = null)
    {
        if (_pending.Count == 0) return (true, currentSeedState);

        // Fetch baseline server state first if not provided
        JsonObject workingState;
        if (currentSeedState is not null)
        {
            workingState = (JsonObject)currentSeedState.DeepClone();
        }
        else
        {
            var getResp = await client.GetAsync("/v1/sync");
            if (!getResp.IsSuccessStatusCode) return (false, null);
            using var getDoc = JsonDocument.Parse(await getResp.Content.ReadAsStringAsync());
            workingState = JsonNode.Parse(getDoc.RootElement.GetProperty("state").GetRawText())!.AsObject();
        }

        while (_pending.Count > 0)
        {
            var mutator = _pending.Peek();
            var mutated = mutator((JsonObject)workingState.DeepClone());
            var payload = new JsonObject
            {
                ["schema_version"] = 1,
                ["client_app"] = clientApp,
                ["device_id"] = deviceId,
                ["platform"] = platform,
                ["client_updated_at"] = DateTimeOffset.UtcNow.ToString("O"),
                ["state"] = mutated
            };

            HttpResponseMessage resp;
            try
            {
                resp = await client.PostAsJsonAsync("/v1/sync", payload);
            }
            catch
            {
                return (false, null);
            }

            if (!resp.IsSuccessStatusCode)
            {
                return (false, null);
            }

            using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
            workingState = JsonNode.Parse(doc.RootElement.GetProperty("state").GetRawText())!.AsObject();
            _pending.Dequeue();
        }

        return (true, workingState);
    }
}
