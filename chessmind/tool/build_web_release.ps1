# Builds ChessMind Web Release and strips debug sourcemaps and mobile-only compressed DB/book assets
# so no source maps or unneeded bulk binary assets leak into public hosting output.
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    flutter build web --release
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build web --release failed with exit code $LASTEXITCODE"
    }

    $webDir = Join-Path $repoRoot 'build\web'
    $removed = 0

    # Strip all JS/WASM source maps (including flutter.js.map and canvaskit maps)
    Get-ChildItem -Path $webDir -Recurse -Filter '*.map' -File -ErrorAction SilentlyContinue | ForEach-Object {
        Remove-Item -LiteralPath $_.FullName -Force
        Write-Host "Stripped sourcemap: $($_.FullName)"
        $removed++
    }

    # Strip native-only compressed databases not used by Web target
    $bulkAssetNames = @(
        'chessmind_local.db.gz',
        'chessmind_opening_book.bin.gz'
    )
    foreach ($assetName in $bulkAssetNames) {
        Get-ChildItem -Path $webDir -Recurse -Filter $assetName -File -ErrorAction SilentlyContinue | ForEach-Object {
            Remove-Item -LiteralPath $_.FullName -Force
            Write-Host "Stripped bulk asset: $($_.FullName)"
            $removed++
        }
    }

    Write-Host "Web release hygiene complete ($removed files stripped)."
} finally {
    Pop-Location
}
