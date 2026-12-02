<#
.SYNOPSIS
    Reproducible PowerShell orchestration wrapper for ChessMind M1.2 & M1.3 ETL pipelines.
.DESCRIPTION
    Packages required scripts and assets, executes M1.2 content pack ETL
    (etl_courses.py, etl_arabic_dicts.py, etl_endgames_master_games.py) and
    M1.3 puzzle/opening/SQLite-FTS5 ETL (etl_puzzles.py, etl_openings.py,
    build_sqlite_db.py) on ssh fares under /var/tmp (never /tmp tmpfs),
    collects generated packs & OpenAPI validation fixtures, and cleans up staging.
#>
[CmdletBinding()]
param(
    [string]$SshHost = "fares",
    [string]$RemoteStageDir = "/var/tmp/chessmind_etl_run",
    [string]$RemoteDbOut = "",
    [int]$LichessPuzzleLimit = 35000,
    [int]$OpeningMaxGames = 300000,
    [int]$OpeningMinGames = 240000,
    [int]$OpeningTargetRows = 340000,
    [switch]$SkipM12,
    [switch]$OfflineOnly,
    [switch]$ExportFixtures,
    [switch]$KeepRemoteArtifacts
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$ContentDir = Join-Path $RepoRoot "shared\content"
$FixturesDir = Join-Path $ContentDir "fixtures"
$LocalTempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("chessmind_etl_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Force -Path $LocalTempDir | Out-Null

try {
    Write-Host "[run_etl] RepoRoot: $RepoRoot"
    Write-Host "[run_etl] Packaging ETL scripts and input assets..."
    $TarPath = Join-Path $LocalTempDir "etl_stage.tar"

    $TarArgs = @(
        "-cf", $TarPath, "-C", $RepoRoot,
        "shared/etl/chess_validator.py",
        "shared/etl/etl_courses.py",
        "shared/etl/etl_arabic_dicts.py",
        "shared/etl/etl_endgames_master_games.py",
        "shared/etl/etl_puzzles.py",
        "shared/etl/etl_openings.py",
        "shared/etl/build_sqlite_db.py",
        "shared/content/arabic_openings.json.gz",
        "reference/Lotus+Chess+–+Trainer_4.0.6_APKPure/com.lotuschess.app.apk",
        "chessmind/assets/data/puzzles",
        "chessmind/assets/data/puzzles_cc0.tsv.gz",
        "chessmind/assets/data/eco_openings.tsv.gz",
        "chessmind/assets/data/opening_stats_cc0.tsv.gz",
        "chessmind/assets/data/opening_shards",
        "ChessMindMaui/src/ChessMind.Core/Resources/puzzles_cc0.tsv.gz",
        "ChessMindMaui/src/ChessMind.Core/Resources/opening_stats_cc0.tsv.gz",
        "chessmind/lib/data/endgames_data.dart",
        "ChessMindMaui/src/ChessMind.Core/Data/EndgamesData.cs",
        "chessmind/lib/data/sample_games_data.dart",
        "ChessMindMaui/src/ChessMind.Core/Data/SampleGamesData.cs"
    )
    & tar.exe @TarArgs
    if ($LASTEXITCODE -ne 0) {
        throw "tar.exe failed with exit code $LASTEXITCODE"
    }

    Write-Host "[run_etl] Uploading staging archive to ${SshHost}:${RemoteStageDir}..."
    ssh -o BatchMode=yes $SshHost "rm -rf '$RemoteStageDir' && mkdir -p '$RemoteStageDir/repo' '$RemoteStageDir/out/fixtures'"
    if ($LASTEXITCODE -ne 0) { throw "Failed to prepare remote stage dir" }

    scp -q $TarPath "${SshHost}:${RemoteStageDir}/etl_stage.tar"
    if ($LASTEXITCODE -ne 0) { throw "scp upload failed" }

    ssh -o BatchMode=yes $SshHost "tar -xf '$RemoteStageDir/etl_stage.tar' -C '$RemoteStageDir/repo' && rm -f '$RemoteStageDir/etl_stage.tar'"
    if ($LASTEXITCODE -ne 0) { throw "Remote tar extract failed" }

    $OfflineFlag = if ($OfflineOnly) { "--offline-only" } else { "" }
    $FixturesFlag = if ($ExportFixtures) { "--export-fixtures '$RemoteStageDir/out/fixtures'" } else { "" }
    $DbOutTarget = if ($RemoteDbOut) { $RemoteDbOut } else { "$RemoteStageDir/out/chessmind.db" }

    if (-not $SkipM12) {
        Write-Host "[run_etl] Running M1.2 content ETL on $SshHost..."
        $M12Cmd = @"
set -euo pipefail
cd '$RemoteStageDir/repo'
python3 shared/etl/etl_arabic_dicts.py --out-dir '$RemoteStageDir/out/content'
python3 shared/etl/etl_courses.py --out '$RemoteStageDir/out/content/courses_14ch.json.gz'
python3 shared/etl/etl_endgames_master_games.py --out-dir '$RemoteStageDir/out/content'
cp '$RemoteStageDir/out/content/arabic_openings.json.gz' '$RemoteStageDir/repo/shared/content/arabic_openings.json.gz'
"@
        ssh -o BatchMode=yes $SshHost ($M12Cmd -replace "`r`n", "`n")
        if ($LASTEXITCODE -ne 0) { throw "M1.2 ETL failed on $SshHost" }
    }

    Write-Host "[run_etl] Running M1.3 puzzles + openings + SQLite/FTS5 build & verify on $SshHost..."
    $M13Cmd = @"
set -euo pipefail
cd '$RemoteStageDir/repo'
python3 shared/etl/etl_puzzles.py \
  --lichess-limit $LichessPuzzleLimit \
  $OfflineFlag \
  --out '$RemoteStageDir/out/puzzles.jsonl.gz' \
  --summary-out '$RemoteStageDir/out/puzzles_summary.json'

python3 shared/etl/etl_openings.py \
  --max-games $OpeningMaxGames \
  --min-games $OpeningMinGames \
  --target-rows $OpeningTargetRows \
  $OfflineFlag \
  --out '$RemoteStageDir/out/openings.jsonl.gz' \
  --summary-out '$RemoteStageDir/out/openings_summary.json'

python3 shared/etl/build_sqlite_db.py \
  --puzzles '$RemoteStageDir/out/puzzles.jsonl.gz' \
  --openings '$RemoteStageDir/out/openings.jsonl.gz' \
  --out '$DbOutTarget' \
  --verify \
  $FixturesFlag
"@
    ssh -o BatchMode=yes $SshHost ($M13Cmd -replace "`r`n", "`n")
    if ($LASTEXITCODE -ne 0) { throw "M1.3 ETL / SQLite build failed on $SshHost" }

    if ($ExportFixtures) {
        Write-Host "[run_etl] Downloading exported fixtures to $FixturesDir..."
        New-Item -ItemType Directory -Force -Path $FixturesDir | Out-Null
        scp -q "${SshHost}:${RemoteStageDir}/out/fixtures/*.json" "$FixturesDir/"
        if ($LASTEXITCODE -ne 0) { throw "Failed to download fixtures" }
    }

    Write-Host "[run_etl] Completed successfully."
}
finally {
    if (Test-Path $LocalTempDir) {
        Remove-Item -Recurse -Force $LocalTempDir
    }
    if (-not $KeepRemoteArtifacts) {
        Write-Host "[run_etl] Cleaning remote stage directory ${RemoteStageDir}..."
        ssh -o BatchMode=yes $SshHost "rm -rf '$RemoteStageDir'" | Out-Null
    }
}
