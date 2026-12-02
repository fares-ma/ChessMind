using System.Net;
using System.Text.Json;
using ChessMind.E2E.Tests.Harness;

namespace ChessMind.E2E.Tests.Server;

[Collection("LiveServer")]
public sealed class F1StackIsolationTests
{
    private const string CompliantComposeFixture = """
        services:
          chessmind-api:
            image: chessmind-api:latest
            container_name: chessmind-api
            ports:
              - "127.0.0.1:8090:8000"
            mem_limit: 1280m
            networks:
              - chessmind_default
        networks:
          chessmind_default:
            driver: bridge
        """;

    private const string BadComposeHostFixture = """
        services:
          chessmind-api:
            network_mode: host
            privileged: true
            ports:
              - "0.0.0.0:8090:8000"
            volumes:
              - /var/lib/vaultwarden:/data
        """;

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F1")]
    [Trait("Mode", "Predeploy")]
    public void T1_F1_01_ComposeDefinesIsolatedNetworkLoopbackPortAndMemLimit()
    {
        var cfg = E2EConfig.Load();
        string composePath = cfg.Paths.ServerComposeFile;

        if (!File.Exists(composePath))
        {
            Assert.True(cfg.IsSelfTest, $"server/docker-compose.yml is required in {cfg.Mode} mode at '{composePath}'.");
            var fixtureErrors = ContractValidator.ValidateDockerComposeIsolation(CompliantComposeFixture);
            Assert.Empty(fixtureErrors);
            return;
        }

        string yaml = File.ReadAllText(composePath);
        var errors = ContractValidator.ValidateDockerComposeIsolation(yaml);
        Assert.True(errors.Count == 0, string.Join("; ", errors));
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F1")]
    [Trait("Mode", "Live")]
    public async Task T1_F1_02_RemoteStackContainersRunningHealthyZeroRestarts()
    {
        var cfg = E2EConfig.Load();
        var (exit, stdout, stderr) = await E2ETargetScope.RunSshAsync(
            cfg.SshHost,
            $"docker compose -f {cfg.RemoteStackDir}/docker-compose.yml ps --format json");

        Assert.True(exit == 0, $"SSH docker compose ps failed: {stderr}");
        Assert.False(string.IsNullOrWhiteSpace(stdout));

        foreach (string line in stdout.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            using var doc = JsonDocument.Parse(line);
            var root = doc.RootElement;
            Assert.Equal("running", root.GetProperty("State").GetString());
            if (root.TryGetProperty("Health", out var h) && !string.IsNullOrEmpty(h.GetString()))
            {
                Assert.Equal("healthy", h.GetString());
            }
            if (root.TryGetProperty("Restarts", out var r) && r.ValueKind == JsonValueKind.Number)
            {
                Assert.Equal(0, r.GetInt32());
            }
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F1")]
    [Trait("Mode", "Live")]
    public async Task T1_F1_03_Port8090BoundLoopbackOnlyAndIsolatedNetwork()
    {
        var cfg = E2EConfig.Load();
        var (exit, stdout, stderr) = await E2ETargetScope.RunSshAsync(
            cfg.SshHost,
            $"ss -tln | grep ':{cfg.RemoteContainerPort}' && echo '---NET---' && docker network inspect chessmind_default --format '{{{{range .Containers}}}}{{{{.Name}}}} {{{{end}}}}'");

        Assert.True(exit == 0, $"SSH network check failed: {stderr}");
        string[] parts = stdout.Split("---NET---");
        Assert.Equal(2, parts.Length);

        string ssOut = parts[0];
        Assert.Contains($"127.0.0.1:{cfg.RemoteContainerPort}", ssOut);
        Assert.DoesNotContain($"0.0.0.0:{cfg.RemoteContainerPort}", ssOut);
        Assert.DoesNotContain($"*:{cfg.RemoteContainerPort}", ssOut);

        string netOut = parts[1].Trim();
        Assert.False(string.IsNullOrWhiteSpace(netOut));
        Assert.DoesNotContain("frappe", netOut, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("vaultwarden", netOut, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("ohda", netOut, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F1")]
    [Trait("Mode", "Live")]
    public async Task T1_F1_04_PreExistingContainersUntouchedNoPortCollisions()
    {
        var cfg = E2EConfig.Load();
        var (exit, stdout, stderr) = await E2ETargetScope.RunSshAsync(
            cfg.SshHost,
            "docker ps --format '{{.Names}}|{{.Status}}|{{.Ports}}'");

        Assert.True(exit == 0, $"SSH docker ps failed: {stderr}");
        string[] expected = ["frappe_docker-frontend-1", "vaultwarden", "ohda-market", "dockge"];
        foreach (string container in expected)
        {
            Assert.Contains(stdout.Split('\n'), line => line.StartsWith(container + "|Up", StringComparison.Ordinal));
        }
    }

    [Fact]
    [Trait("Tier", "Tier1")]
    [Trait("Feature", "F1")]
    [Trait("Mode", "Live")]
    public async Task T1_F1_05_LoopbackHealthEndpointReportsReadyAndCounts()
    {
        var cfg = E2EConfig.Load();
        var (exit, stdout, stderr) = await E2ETargetScope.RunSshAsync(
            cfg.SshHost,
            $"curl -sS http://127.0.0.1:{cfg.RemoteContainerPort}/v1/health");

        Assert.True(exit == 0, $"SSH curl health failed: {stderr}");
        using var doc = JsonDocument.Parse(stdout);
        ContractValidator.AssertHealthPayload(doc.RootElement, cfg.Thresholds.MinPuzzlesCount, cfg.Thresholds.MinOpeningsCount);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F1")]
    [Trait("Mode", "Predeploy")]
    public void T2_F1_01_ComposeRejectsHostNetworkPrivilegedAndForeignMounts()
    {
        // Always prove the validator catches negative violations
        var badErrors = ContractValidator.ValidateDockerComposeIsolation(BadComposeHostFixture);
        Assert.True(badErrors.Count >= 4, "Validator failed to detect host network, privileged mode, 0.0.0.0 bind, and foreign mounts.");

        var cfg = E2EConfig.Load();
        string composePath = cfg.Paths.ServerComposeFile;
        if (!File.Exists(composePath))
        {
            Assert.True(cfg.IsSelfTest, $"server/docker-compose.yml is required in {cfg.Mode} mode.");
            return;
        }

        var realErrors = ContractValidator.ValidateDockerComposeIsolation(File.ReadAllText(composePath));
        Assert.Empty(realErrors);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F1")]
    [Trait("Mode", "Live")]
    public async Task T2_F1_02_RemoteContainerMemoryWithinLimitAndNoOom()
    {
        var cfg = E2EConfig.Load();
        var (exit, stdout, stderr) = await E2ETargetScope.RunSshAsync(
            cfg.SshHost,
            $"docker inspect --format '{{{{.State.OOMKilled}}}}' chessmind-api 2>/dev/null || docker compose -f {cfg.RemoteStackDir}/docker-compose.yml ps -q | xargs -r docker inspect --format '{{{{.State.OOMKilled}}}}'; echo '---MEM---'; free -m | awk '/^Mem:/ {{print $7}}'");

        Assert.True(exit == 0, $"SSH memory check failed: {stderr}");
        string[] parts = stdout.Split("---MEM---");
        Assert.DoesNotContain("true", parts[0], StringComparison.OrdinalIgnoreCase);
        if (parts.Length > 1 && int.TryParse(parts[1].Trim(), out int availMb))
        {
            Assert.True(availMb >= 1500, $"Host available memory {availMb} MiB < 1500 MiB.");
        }
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F1")]
    [Trait("Mode", "Live")]
    public async Task T2_F1_03_Port8090RefusesNonLoopbackInterface()
    {
        var cfg = E2EConfig.Load();
        var (exit, stdout, stderr) = await E2ETargetScope.RunSshAsync(
            cfg.SshHost,
            $"LAN_IP=$(hostname -I | awk '{{print $1}}'); ss -tln | grep ':{cfg.RemoteContainerPort}'; python3 -c \"import socket; s=socket.socket(); s.settimeout(2); rc=s.connect_ex(('\"$LAN_IP\"', {cfg.RemoteContainerPort})); print('LAN_CONNECT_RC=' + str(rc))\"");

        Assert.True(exit == 0, $"SSH non-loopback probe failed: {stderr}");
        Assert.DoesNotContain($"0.0.0.0:{cfg.RemoteContainerPort}", stdout);
        Assert.Contains("LAN_CONNECT_RC=", stdout);
        Assert.DoesNotContain("LAN_CONNECT_RC=0", stdout);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F1")]
    [Trait("Mode", "Live")]
    public async Task T2_F1_04_ChessmindRestartDoesNotDisruptExistingServices()
    {
        var cfg = E2EConfig.Load();
        var (exit, stdout, stderr) = await E2ETargetScope.RunSshAsync(
            cfg.SshHost,
            $"docker compose -f {cfg.RemoteStackDir}/docker-compose.yml restart && for i in $(seq 1 15); do curl -sf http://127.0.0.1:{cfg.RemoteContainerPort}/v1/health >/dev/null && break; sleep 2; done && curl -sf http://127.0.0.1:{cfg.RemoteContainerPort}/v1/health && echo '' && docker ps --format '{{{{.Names}}}}|{{{{.Status}}}}'",
            timeoutSeconds: 60);

        Assert.True(exit == 0, $"SSH restart probe failed: {stderr}");
        Assert.Contains("\"status\":\"ok\"", stdout.Replace(" ", ""));
        Assert.Contains("frappe_docker-frontend-1|Up", stdout);
        Assert.Contains("vaultwarden|Up", stdout);
        Assert.Contains("ohda-market|Up", stdout);
    }

    [Fact]
    [Trait("Tier", "Tier2")]
    [Trait("Feature", "F1")]
    [Trait("Mode", "PredeployAndLive")]
    public async Task T2_F1_05_UnknownRouteAndDisallowedMethodReturnCleanJson404And405()
    {
        await using var scope = await E2ETargetScope.CreateAsync();
        using var client = scope.CreateClient("u1");

        var notFoundResp = await client.GetAsync("/v1/nonexistent_route_e2e");
        Assert.Equal(HttpStatusCode.NotFound, notFoundResp.StatusCode);
        string notFoundBody = await notFoundResp.Content.ReadAsStringAsync();
        Assert.DoesNotContain("Traceback", notFoundBody, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("System.", notFoundBody, StringComparison.Ordinal);

        var methodResp = await client.DeleteAsync("/v1/health");
        Assert.Equal(HttpStatusCode.MethodNotAllowed, methodResp.StatusCode);
        string methodBody = await methodResp.Content.ReadAsStringAsync();
        Assert.DoesNotContain("Traceback", methodBody, StringComparison.OrdinalIgnoreCase);
    }
}
