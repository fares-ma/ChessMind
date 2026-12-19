<#
.SYNOPSIS
  One-command ChessMind server for personal use (Windows).

.DESCRIPTION
  Creates server\.venv on first run, installs requirements-local.txt, finds
  Stockfish, seeds the puzzle table from the app's bundled content DB on first
  run, then starts uvicorn so phones on the same Wi-Fi or on your Tailscale
  network can connect.

  Everything lives in server\data\ (git-ignored): chessmind.db, logs, and an
  optional stockfish\ folder.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File server\run_local.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File server\run_local.ps1 -Port 8095 -StockfishPath C:\tools\stockfish.exe
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File server\run_local.ps1 -LocalOnly   # only this PC can connect
#>
[CmdletBinding()]
param(
    [int]$Port = 8090,
    [switch]$LocalOnly,
    [string]$StockfishPath = "",
    [string]$DataDir = "",
    [switch]$SkipInstall,
    [switch]$NoPuzzleImport
)

$ErrorActionPreference = "Stop"
$ServerDir = $PSScriptRoot
if (-not $DataDir) { $DataDir = Join-Path $ServerDir "data" }
New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
$DbPath = Join-Path $DataDir "chessmind.db"

function Write-Step([string]$msg) { Write-Host "==> $msg" -ForegroundColor Cyan }

# --- 1. Python virtualenv ----------------------------------------------------
$VenvPy = Join-Path $ServerDir ".venv\Scripts\python.exe"
if (-not (Test-Path $VenvPy)) {
    Write-Step "Creating virtualenv in server\.venv"
    $VenvDir = Join-Path $ServerDir ".venv"
    if (Get-Command py -ErrorAction SilentlyContinue) { & py -3 -m venv $VenvDir }
    elseif (Get-Command python -ErrorAction SilentlyContinue) { & python -m venv $VenvDir }
    else { throw "Python 3.11+ was not found. Install it from https://www.python.org/downloads/ and re-run." }
    if ($LASTEXITCODE -ne 0) { throw "python -m venv failed." }
}

$ReqFile = Join-Path $ServerDir "requirements-local.txt"
$Marker = Join-Path $ServerDir ".venv\.chessmind-req-hash"
$ReqHash = (Get-FileHash $ReqFile -Algorithm SHA256).Hash
$Installed = if (Test-Path $Marker) { (Get-Content $Marker -Raw).Trim() } else { "" }
if (-not $SkipInstall -and $Installed -ne $ReqHash) {
    Write-Step "Installing server dependencies (first run only)"
    & $VenvPy -m pip install --disable-pip-version-check -q -r $ReqFile
    if ($LASTEXITCODE -ne 0) { throw "pip install failed (see output above)." }
    Set-Content -Path $Marker -Value $ReqHash -Encoding ascii
}

# --- 2. Optional secrets from server\.env (never printed) ---------------------
$EnvFile = Join-Path $ServerDir ".env"
if (Test-Path $EnvFile) {
    foreach ($line in Get-Content $EnvFile) {
        $t = $line.Trim()
        if (-not $t -or $t.StartsWith("#") -or -not $t.Contains("=")) { continue }
        $k, $v = $t.Split("=", 2)
        $k = $k.Trim()
        # Docker-style container paths in .env do not apply on Windows.
        if ($k -in @("CHESSMIND_DB_PATH", "STOCKFISH_PATH", "CHESSMIND_APK_PATH", "CHESSMIND_APK_FULL_PATH",
                     "CHESSMIND_APK_LITE_PATH", "CHESSMIND_RELEASE_META", "CHESSMIND_NNUE_PATH")) { continue }
        if ($v.Trim()) { Set-Item -Path "Env:$k" -Value $v.Trim() }
    }
    Write-Host "    loaded settings from server\.env"
}

# --- 3. Stockfish -------------------------------------------------------------
if (-not $StockfishPath) {
    $candidate = Get-ChildItem -Path (Join-Path $DataDir "stockfish") -Recurse -Filter "stockfish*.exe" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($candidate) { $StockfishPath = $candidate.FullName }
    elseif (Get-Command stockfish -ErrorAction SilentlyContinue) { $StockfishPath = (Get-Command stockfish).Source }
}
if ($StockfishPath -and (Test-Path $StockfishPath)) {
    Write-Host "    Stockfish: $StockfishPath"
} else {
    Write-Warning ("Stockfish not found: cloud analysis/bot endpoints will report 'degraded'. Download " +
        "stockfish-windows-x86-64-*.zip from https://github.com/official-stockfish/Stockfish/releases, " +
        "unzip it into server\data\stockfish\ and re-run (or pass -StockfishPath).")
    $StockfishPath = Join-Path $DataDir "stockfish\missing-stockfish.exe"
}

# --- 4. Puzzles (first run) ---------------------------------------------------
$BundledDb = Join-Path $ServerDir "..\chessmind\assets\data\chessmind_local.db.gz"
if (-not $NoPuzzleImport -and -not (Test-Path $DbPath) -and (Test-Path $BundledDb)) {
    Write-Step "Seeding puzzles from the app's bundled content (one time, ~15 s)"
    Push-Location $ServerDir
    try { & $VenvPy (Join-Path $ServerDir "scripts\import_local_content.py") --src $BundledDb --dst $DbPath }
    finally { Pop-Location }
}

# --- 5. Addresses the phone can use -------------------------------------------
$BindHost = if ($LocalOnly) { "127.0.0.1" } else { "0.0.0.0" }
$TailscaleIp = $null
if (Get-Command tailscale -ErrorAction SilentlyContinue) {
    try { $TailscaleIp = (& tailscale ip -4 2>$null | Select-Object -First 1) } catch { $TailscaleIp = $null }
}
$LanIps = @()
try {
    $LanIps = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop |
        Where-Object { $_.IPAddress -notmatch '^(127\.|169\.254\.|100\.)' -and $_.PrefixOrigin -ne 'WellKnown' } |
        Select-Object -ExpandProperty IPAddress
} catch { $LanIps = @() }
$PublicHost = if ($TailscaleIp) { $TailscaleIp } elseif ($LanIps.Count -gt 0) { $LanIps[0] } else { "127.0.0.1" }
if ($LocalOnly) { $PublicHost = "127.0.0.1" }

# --- 6. Environment for app.main ----------------------------------------------
$env:PYTHONPATH = $ServerDir
$env:CHESSMIND_DB_PATH = $DbPath
$env:STOCKFISH_PATH = $StockfishPath
$env:CHESSMIND_PUBLIC_ORIGIN = "http://${PublicHost}:$Port"        # links in "share game"
$env:CHESSMIND_RELEASE_META = (Join-Path $ServerDir "release_meta.json")
$env:CHESSMIND_APK_PATH = (Join-Path $DataDir "ChessMind-latest.apk")
$env:CHESSMIND_APK_LITE_PATH = (Join-Path $DataDir "ChessMind-lite-latest.apk")
$env:CHESSMIND_NNUE_PATH = (Join-Path $DataDir "nn-1a298aa575a0.nnue")
$env:CHESSMIND_TRUSTED_PROXIES = "127.0.0.1,::1"
if (-not $env:CHESSMIND_ALLOW_LOCALHOST_CORS) { $env:CHESSMIND_ALLOW_LOCALHOST_CORS = "true" }
if (-not $env:MAX_CONCURRENT_ANALYSES) { $env:MAX_CONCURRENT_ANALYSES = "2" }
if (-not $env:STOCKFISH_HASH_MB) { $env:STOCKFISH_HASH_MB = "64" }

Write-Host ""
Write-Host "ChessMind server" -ForegroundColor Green
Write-Host "  This PC:    http://127.0.0.1:$Port/v1/health"
if (-not $LocalOnly) {
    foreach ($ip in $LanIps) { Write-Host "  Same Wi-Fi: http://${ip}:$Port" }
    if ($TailscaleIp) { Write-Host "  Tailscale:  http://${TailscaleIp}:$Port   (works anywhere both devices run Tailscale)" }
    Write-Host "  In the app: Settings -> Server URL -> one of the addresses above."
    Write-Host "  If the phone cannot connect, allow the port once in an *admin* PowerShell:" -ForegroundColor DarkGray
    Write-Host "    New-NetFirewallRule -DisplayName 'ChessMind $Port' -Direction Inbound -Protocol TCP -LocalPort $Port -Action Allow -Profile Private" -ForegroundColor DarkGray
}
Write-Host "  DB: $DbPath"
Write-Host "  Stop with Ctrl+C."
Write-Host ""

Push-Location $ServerDir
try {
    & $VenvPy -m uvicorn app.main:app --host $BindHost --port $Port --workers 1 `
        --ws-ping-interval 25 --ws-ping-timeout 30 --timeout-graceful-shutdown 5
} finally {
    Pop-Location
}
