[CmdletBinding()]
param(
    [ValidateSet('predeploy', 'live', 'selftest')]
    [string]$Mode = 'predeploy',

    [string]$ConfigPath = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$e2eRoot = Split-Path -Parent $scriptDir
if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    if ($Mode -eq 'live') {
        $ConfigPath = Join-Path $e2eRoot 'config\e2e.live.example.json'
    } else {
        $ConfigPath = Join-Path $e2eRoot 'config\e2e.predeploy.json'
    }
}

$cfg = Get-Content -Path $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
$repoRoot = [System.IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $ConfigPath) $cfg.paths.repoRoot))
$composePath = Join-Path $repoRoot ($cfg.paths.serverComposeFile -replace '/', '\')

$sshHost = $cfg.sshHost
$remoteStackDir = $cfg.remoteStackDir
$remotePort = [int]$cfg.remoteContainerPort
$tunnelDomain = $cfg.tunnelDomain
$memLimitMb = [int]$cfg.thresholds.containerMemLimitMb
$minPuzzles = [int]$cfg.thresholds.minPuzzlesCount
$minOpenings = [int]$cfg.thresholds.minOpeningsCount

$errors = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]

function Invoke-SshReadOnly {
    param([string]$RemoteCommand)
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $unixCmd = $RemoteCommand -replace "`r`n", "`n"
        $b64 = [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($unixCmd))
        $wrapper = "echo $b64 | base64 -d | bash"
        $out = & ssh -T -o BatchMode=yes -o ConnectTimeout=8 $sshHost $wrapper 2>&1
        $code = $LASTEXITCODE
        return @{
            ExitCode = $code
            Output   = ($out | Out-String).Trim()
        }
    } finally {
        $ErrorActionPreference = $prevPref
    }
}

function Validate-ComposeFile {
    param([string]$Path)
    $raw = Get-Content -Path $Path -Raw -Encoding UTF8
    $composeErrors = New-Object System.Collections.Generic.List[string]

    if ($raw -match '(?m)^\s*network_mode\s*:\s*host\b') {
        $composeErrors.Add('docker-compose.yml must not use network_mode: host.')
    }
    if ($raw -match '(?m)^\s*privileged\s*:\s*true\b') {
        $composeErrors.Add('docker-compose.yml must not set privileged: true.')
    }
    if ($raw -match '0\.0\.0\.0:8090' -or ($raw -match '"8090:' -and $raw -notmatch '127\.0\.0\.1:8090')) {
        $composeErrors.Add('docker-compose.yml must bind port 8090 exclusively to 127.0.0.1:8090.')
    }
    if ($raw -notmatch '127\.0\.0\.1:8090') {
        $composeErrors.Add('docker-compose.yml missing 127.0.0.1:8090 port binding.')
    }
    if ($raw -notmatch 'chessmind_default') {
        $composeErrors.Add('docker-compose.yml must define/use isolated network chessmind_default.')
    }
    if ($raw -match '(frappe_docker|vaultwarden|ohda)') {
        $composeErrors.Add('docker-compose.yml must not reference frappe_docker, vaultwarden, or ohda.')
    }
    if ($raw -match '(?:mem_limit|memory)\s*:\s*(\d+)\s*([mMgG])') {
        $val = [int]$Matches[1]
        $unit = $Matches[2].ToLowerInvariant()
        $mb = if ($unit -eq 'g') { $val * 1024 } else { $val }
        if ($mb -gt 1536) {
            $composeErrors.Add("docker-compose.yml memory limit ${mb}m exceeds 1536m safety ceiling.")
        }
    } else {
        $composeErrors.Add('docker-compose.yml missing explicit mem_limit / memory constraint.')
    }

    return $composeErrors
}

$composeInfo = [ordered]@{
    path    = $composePath
    exists  = (Test-Path $composePath)
    checked = $false
}

if ($composeInfo.exists) {
    $composeInfo.checked = $true
    $cErrs = Validate-ComposeFile -Path $composePath
    foreach ($ce in $cErrs) { $errors.Add($ce) }
} elseif ($Mode -eq 'predeploy' -or $Mode -eq 'live') {
    $errors.Add("server/docker-compose.yml not found at '$composePath'.")
} else {
    $warnings.Add("server/docker-compose.yml not present yet (expected in selftest before M2 creates server/).")
}

$remoteInfo = [ordered]@{
    sshReachable       = $false
    existingContainers = @()
    cloudflaredActive  = $false
    chessmindRunning   = $false
    port8090Loopback   = $false
    networkIsolated    = $false
    tunnelConfigured   = $false
    puzzlesCount       = $null
    openingsCount      = $null
    hostAvailMemMb     = $null
}

if ($Mode -eq 'selftest') {
    $cmd = "docker ps --format '{{.Names}}|{{.Status}}' && echo '---CF---' && systemctl is-active cloudflared && echo '---MEM---' && free -m | awk '/^Mem:/ {print `$7}'"
    $sshRes = Invoke-SshReadOnly -RemoteCommand $cmd
    if ($sshRes.ExitCode -ne 0) {
        $errors.Add("SSH read-only probe to '$sshHost' failed (exit $($sshRes.ExitCode)): $($sshRes.Output)")
    } else {
        $remoteInfo.sshReachable = $true
        $parts = $sshRes.Output -split '---CF---|---MEM---'
        $psLines = @()
        if ($parts.Count -ge 1) {
            $psLines = @($parts[0].Trim() -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $remoteInfo.existingContainers = $psLines
        }
        $requiredExisting = @('frappe_docker-frontend-1', 'vaultwarden', 'ohda-market', 'dockge')
        foreach ($reqC in $requiredExisting) {
            $found = $false
            foreach ($line in $psLines) {
                if ($line -match ("^" + [regex]::Escape($reqC) + "\|Up\b")) {
                    $found = $true
                    break
                }
            }
            if (-not $found) {
                $errors.Add("Expected existing container '$reqC' not Up on '$sshHost'.")
            }
        }
        if ($parts.Count -ge 2) {
            $cfState = $parts[1].Trim()
            $remoteInfo.cloudflaredActive = ($cfState -eq 'active')
            if (-not $remoteInfo.cloudflaredActive) {
                $errors.Add("cloudflared service state is '$cfState' (expected 'active').")
            }
        }
        if ($parts.Count -ge 3 -and $parts[2].Trim() -match '^\d+$') {
            $remoteInfo.hostAvailMemMb = [int]$parts[2].Trim()
        }
    }
} elseif ($Mode -eq 'live') {
    $remoteScript = @'
set -e
echo "===PS_ALL==="
docker ps --format '{{.Names}}|{{.Status}}'
echo "===COMPOSE_PS==="
docker compose -f __REMOTE_STACK_DIR__/docker-compose.yml ps --format json
echo "===SS==="
ss -tln | grep ':__REMOTE_PORT__' || true
echo "===NET==="
docker network inspect chessmind_default --format '{{range .Containers}}{{.Name}} {{end}}'
echo "===STATS==="
docker stats --no-stream --format '{{.Name}}|{{.MemUsage}}' | grep -i chessmind || true
echo "===MEM==="
free -m | awk '/^Mem:/ {print $7}'
echo "===CF==="
systemctl is-active cloudflared
grep -E "__TUNNEL_DOMAIN__|127\.0\.0\.1:__REMOTE_PORT__" /etc/cloudflared/config.yml || true
echo "===HEALTH==="
curl -sS http://127.0.0.1:__REMOTE_PORT__/v1/health
echo ""
echo "===SQLITE==="
DB_PATH=$(find __REMOTE_STACK_DIR__ -maxdepth 3 \( -name '*.db' -o -name '*.sqlite*' \) | head -n 1)
if [ -n "$DB_PATH" ]; then
  python3 -c "import sqlite3; c=sqlite3.connect('$DB_PATH'); p=c.execute('SELECT COUNT(*) FROM puzzles').fetchone()[0]; o=c.execute('SELECT COUNT(*) FROM openings').fetchone()[0]; print(f'{p}|{o}')"
fi
'@
    $remoteScript = $remoteScript.Replace('__REMOTE_STACK_DIR__', $remoteStackDir).Replace('__REMOTE_PORT__', [string]$remotePort).Replace('__TUNNEL_DOMAIN__', $tunnelDomain)
    $sshRes = Invoke-SshReadOnly -RemoteCommand $remoteScript
    if ($sshRes.ExitCode -ne 0) {
        $errors.Add("Live SSH check on '$sshHost' failed (exit $($sshRes.ExitCode)): $($sshRes.Output)")
    } else {
        $remoteInfo.sshReachable = $true
        $out = $sshRes.Output

        # Parse existing containers
        if ($out -match '(?s)===PS_ALL===(.*?)===COMPOSE_PS===') {
            $psLines = @($Matches[1].Trim() -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $remoteInfo.existingContainers = $psLines
            foreach ($reqC in @('frappe_docker-frontend-1', 'vaultwarden', 'ohda-market', 'dockge')) {
                $up = $false
                foreach ($line in $psLines) {
                    if ($line -match ("^" + [regex]::Escape($reqC) + "\|Up\b")) { $up = $true; break }
                }
                if (-not $up) { $errors.Add("Existing container '$reqC' is not Up after deploy.") }
            }
        }

        if ($out -match '(?s)===COMPOSE_PS===(.*?)===SS===') {
            $cps = $Matches[1].Trim()
            if ($cps -match '"State"\s*:\s*"running"' -and $cps -notmatch '"Health"\s*:\s*"unhealthy"') {
                $remoteInfo.chessmindRunning = $true
            } else {
                $errors.Add("ChessMind compose stack is not running/healthy: $cps")
            }
        }

        if ($out -match '(?s)===SS===(.*?)===NET===') {
            $ss = $Matches[1].Trim()
            if ($ss -match "127\.0\.0\.1:$remotePort" -and $ss -notmatch "0\.0\.0\.0:$remotePort" -and $ss -notmatch "\*:$remotePort") {
                $remoteInfo.port8090Loopback = $true
            } else {
                $errors.Add("Port $remotePort is not strictly bound to 127.0.0.1:${remotePort}: $ss")
            }
        }

        if ($out -match '(?s)===NET===(.*?)===STATS===') {
            $net = $Matches[1].Trim()
            if (-not [string]::IsNullOrWhiteSpace($net) -and $net -notmatch '(frappe|vaultwarden|ohda)') {
                $remoteInfo.networkIsolated = $true
            } else {
                $errors.Add("chessmind_default network isolation check failed: '$net'")
            }
        }

        if ($out -match '(?s)===MEM===(.*?)===CF===') {
            $mStr = $Matches[1].Trim()
            if ($mStr -match '^\d+$') {
                $remoteInfo.hostAvailMemMb = [int]$mStr
                if ($remoteInfo.hostAvailMemMb -lt 1500) {
                    $errors.Add("Host available RAM $($remoteInfo.hostAvailMemMb) MiB < 1500 MiB.")
                }
            }
        }

        if ($out -match '(?s)===CF===(.*?)===HEALTH===') {
            $cfBlock = $Matches[1].Trim()
            $remoteInfo.cloudflaredActive = ($cfBlock -match '(?m)^active\r?$')
            $remoteInfo.tunnelConfigured = ($cfBlock -match [regex]::Escape($tunnelDomain) -and $cfBlock -match "127\.0\.0\.1:$remotePort")
            if (-not $remoteInfo.cloudflaredActive) { $errors.Add('cloudflared is not active.') }
            if (-not $remoteInfo.tunnelConfigured) { $errors.Add("/etc/cloudflared/config.yml missing $tunnelDomain -> 127.0.0.1:$remotePort.") }
        }

        if ($out -match '(?s)===HEALTH===(.*?)===SQLITE===') {
            $hRaw = $Matches[1].Trim()
            try {
                $hObj = $hRaw | ConvertFrom-Json
                if ($hObj.status -ne 'ok' -or -not $hObj.stockfish_ready) {
                    $errors.Add("Health endpoint not ready: $hRaw")
                }
                if ([int]$hObj.puzzles_count -lt $minPuzzles) {
                    $errors.Add("Health puzzles_count=$($hObj.puzzles_count) < $minPuzzles.")
                }
                if ([int]$hObj.openings_count -lt $minOpenings) {
                    $errors.Add("Health openings_count=$($hObj.openings_count) < $minOpenings.")
                }
            } catch {
                $errors.Add("Failed to parse /v1/health JSON: $hRaw")
            }
        }

        if ($out -match '(?s)===SQLITE===(.*)$') {
            $sq = $Matches[1].Trim()
            if ($sq -match '(\d+)\|(\d+)') {
                $remoteInfo.puzzlesCount = [int]$Matches[1]
                $remoteInfo.openingsCount = [int]$Matches[2]
                if ($remoteInfo.puzzlesCount -lt $minPuzzles) {
                    $errors.Add("SQLite puzzles=$($remoteInfo.puzzlesCount) < $minPuzzles.")
                }
                if ($remoteInfo.openingsCount -lt $minOpenings) {
                    $errors.Add("SQLite openings=$($remoteInfo.openingsCount) < $minOpenings.")
                }
            } else {
                $errors.Add("SQLite count check failed: '$sq'")
            }
        }
    }
}

$status = 'PASS'
if ($errors.Count -gt 0) {
    $status = 'FAIL'
} elseif ($Mode -eq 'selftest' -and -not $composeInfo.exists) {
    $status = 'SELFTEST_HOST_OK'
}

$result = [ordered]@{
    script   = 'verify_server_host.ps1'
    mode     = $Mode
    status   = $status
    compose  = $composeInfo
    remote   = $remoteInfo
    warnings = $warnings.ToArray()
    errors   = $errors.ToArray()
}

$result | ConvertTo-Json -Depth 6
if ($errors.Count -gt 0) {
    exit 1
}
exit 0
