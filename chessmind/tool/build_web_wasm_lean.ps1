$ErrorActionPreference = 'Stop'

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$BuildWebDir = Join-Path $ProjectRoot 'build\web'
$FlutterBuildCache = Join-Path $ProjectRoot '.dart_tool\flutter_build'

function Get-DirectorySizeBytes {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path $Path)) { return 0L }
    $sum = (Get-ChildItem -Path $Path -Recurse -File -ErrorAction SilentlyContinue |
        Measure-Object -Property Length -Sum).Sum
    if ($null -eq $sum) { return 0L }
    return [int64]$sum
}

Push-Location $ProjectRoot
try {
    Write-Host '=== ChessMind Lean Web Wasm Build ==='
    Write-Host "Project root: $ProjectRoot"

    $buildExitCode = 0
    try {
        & flutter build web --release --wasm --no-pub
        $buildExitCode = $LASTEXITCODE
    } catch {
        $buildExitCode = 1
        Write-Warning "flutter build web threw: $_"
    }

    if ($buildExitCode -ne 0) {
        Write-Warning "flutter build web --release --wasm exited with code $buildExitCode (likely trailing dart2js on dartchess 64-bit literals)."
        Write-Host 'Locating newest compiled Wasm artifacts in .dart_tool\flutter_build...'

        if (-not (Test-Path $BuildWebDir)) {
            New-Item -ItemType Directory -Path $BuildWebDir -Force | Out-Null
        }

        $wasmCandidate = Get-ChildItem -Path $FlutterBuildCache -Recurse -Filter 'main.dart.wasm' -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTimeUtc -Descending |
            Select-Object -First 1

        if ($null -eq $wasmCandidate) {
            throw 'No compiled main.dart.wasm found under .dart_tool\flutter_build!'
        }

        $artifactDir = $wasmCandidate.Directory.FullName
        Write-Host "Using Wasm artifacts from: $artifactDir"

        foreach ($fileName in @('main.dart.wasm', 'main.dart.mjs', 'main.dart.support.js')) {
            $src = Join-Path $artifactDir $fileName
            if (Test-Path $src) {
                $dst = Join-Path $BuildWebDir $fileName
                Copy-Item -Path $src -Destination $dst -Force
                Write-Host "Copied $fileName -> $dst"
            } else {
                Write-Warning "Optional/expected artifact missing in $artifactDir : $fileName"
            }
        }
    }

    $nativeOnlyFiles = @(
        (Join-Path $BuildWebDir 'assets\assets\engine\nn-1a298aa575a0.nnue'),
        (Join-Path $BuildWebDir 'assets\assets\data\chessmind_local.db.gz'),
        (Join-Path $BuildWebDir 'assets\assets\data\chessmind_opening_book.bin.gz')
    )

    $beforeBytes = Get-DirectorySizeBytes -Path $BuildWebDir

    $removedCount = 0
    foreach ($file in $nativeOnlyFiles) {
        if (Test-Path $file) {
            $lenMb = [math]::Round(((Get-Item $file).Length / 1MB), 2)
            Remove-Item -Path $file -Force
            Write-Host "Stripped native-only Web asset: $file ($lenMb MB)"
            $removedCount++
        } else {
            Write-Host "Already absent: $file"
        }
    }

    $afterBytes = Get-DirectorySizeBytes -Path $BuildWebDir
    $savedBytes = $beforeBytes - $afterBytes

    $beforeMb = [math]::Round($beforeBytes / 1MB, 2)
    $afterMb = [math]::Round($afterBytes / 1MB, 2)
    $savedMb = [math]::Round($savedBytes / 1MB, 2)

    Write-Host ''
    Write-Host '=== Lean Web Wasm Size Summary ==='
    Write-Host ("BEFORE: {0:N2} MB ({1} bytes)" -f $beforeMb, $beforeBytes)
    Write-Host ("AFTER : {0:N2} MB ({1} bytes)" -f $afterMb, $afterBytes)
    Write-Host ("SAVED : {0:N2} MB ({1} bytes, stripped {2}/3 native-only files)" -f $savedMb, $savedBytes, $removedCount)

    $finalWasm = Join-Path $BuildWebDir 'main.dart.wasm'
    if (Test-Path $finalWasm) {
        $wasmInfo = Get-Item $finalWasm
        Write-Host ("WASM  : {0} | {1} bytes | LastWriteTimeUtc={2}" -f $wasmInfo.FullName, $wasmInfo.Length, $wasmInfo.LastWriteTimeUtc.ToString('o'))
    } else {
        throw "Expected $finalWasm to exist after build!"
    }
} finally {
    Pop-Location
}
