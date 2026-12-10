<#
.SYNOPSIS
    Safely cleans accumulated Flutter, Gradle, and E2E build caches in the ChessMind workspace
    without touching assets, reference files, Rust sources, or source code.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$chessmindDir = Join-Path $repoRoot 'chessmind'

function Get-TotalBytes([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return 0L }
    $sum = (Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue |
        Measure-Object -Property Length -Sum).Sum
    if ($null -eq $sum) { return 0L }
    return [int64]$sum
}

function Format-Size([int64]$Bytes) {
    if ($Bytes -ge 1GB) {
        return ('{0:N2} GB ({1:N2} MB)' -f ($Bytes / 1GB), ($Bytes / 1MB))
    }
    return ('{0:N2} MB' -f ($Bytes / 1MB))
}

$beforeBytes = Get-TotalBytes $repoRoot
Write-Host ("Workspace size before cleanup: {0}" -f (Format-Size $beforeBytes))

Push-Location $chessmindDir
try {
    Write-Host 'Running flutter clean...'
    flutter clean
    if ($LASTEXITCODE -ne 0) {
        throw "flutter clean failed with exit code $LASTEXITCODE"
    }
}
finally {
    Pop-Location
}

$cachePaths = @(
    (Join-Path $chessmindDir 'build\test_cache'),
    (Join-Path $chessmindDir 'build'),
    (Join-Path $chessmindDir '.dart_tool'),
    (Join-Path $chessmindDir 'android\.gradle'),
    (Join-Path $repoRoot 'e2e_tests\flutter_e2e\build'),
    (Join-Path $repoRoot 'e2e_tests\flutter_e2e\.dart_tool')
)

foreach ($path in $cachePaths) {
    if (Test-Path -LiteralPath $path) {
        Write-Host ("Removing {0}..." -f $path)
        Remove-Item -LiteralPath $path -Recurse -Force
    }
}

foreach ($pubDir in @($chessmindDir, (Join-Path $repoRoot 'e2e_tests\flutter_e2e'))) {
    if (Test-Path -LiteralPath (Join-Path $pubDir 'pubspec.yaml')) {
        Push-Location $pubDir
        try {
            Write-Host ("Restoring Dart packages in {0} (offline first)..." -f $pubDir)
            flutter pub get --offline
            if ($LASTEXITCODE -ne 0) {
                Write-Host 'Offline pub get failed; retrying online...'
                flutter pub get
                if ($LASTEXITCODE -ne 0) {
                    throw "flutter pub get failed in $pubDir with exit code $LASTEXITCODE"
                }
            }
        }
        finally {
            Pop-Location
        }
    }
}

$afterBytes = Get-TotalBytes $repoRoot
$freedBytes = [math]::Max(0L, $beforeBytes - $afterBytes)
Write-Host ("Workspace size after cleanup:  {0}" -f (Format-Size $afterBytes))
Write-Host ("Space reclaimed:               {0}" -f (Format-Size $freedBytes))
