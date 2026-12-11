$ErrorActionPreference = "Stop"

$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $Root

$FlutterBin = (Get-Command flutter).Source
$FlutterSdk = Split-Path (Split-Path $FlutterBin)
$WebSdk = Join-Path $FlutterSdk "bin\cache\flutter_web_sdk"

Write-Host "[1/4] Syncing Flutter web bundle & assets..."
flutter build bundle --release --no-pub
if ($LASTEXITCODE -ne 0) { throw "flutter build bundle failed" }

Write-Host "[2/4] Compiling Release Wasm via Flutter dart2wasm..."
$PrevEA = $ErrorActionPreference
$ErrorActionPreference = "Continue"
$buildOut = flutter build web --wasm --no-pub 2>&1
$buildExit = $LASTEXITCODE
$ErrorActionPreference = $PrevEA

$CacheDirs = Get-ChildItem (Join-Path $Root ".dart_tool\flutter_build") -Directory |
    Sort-Object LastWriteTime -Descending

$WasmDir = $null
foreach ($d in $CacheDirs) {
    $wasm = Join-Path $d.FullName "main.dart.wasm"
    $mjs = Join-Path $d.FullName "main.dart.mjs"
    if ((Test-Path $wasm) -and (Test-Path $mjs)) {
        # Release dart2wasm output is compact (< 10 MB), whereas debug Wasm is ~18 MB.
        if ((Get-Item $wasm).Length -lt 10485760) {
            $WasmDir = $d.FullName
            break
        }
    }
}

if (-not $WasmDir) {
    $buildOut | Write-Host
    throw "Release main.dart.wasm not produced (exit $buildExit)."
}

Write-Host "  Found Release Wasm build in: $WasmDir"

$OutDir = Join-Path $Root "build\web"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

Write-Host "[3/4] Assembling Wasm-only production build/web..."
# Copy static web assets (index.html, manifest, icons, favicon)
Copy-Item -Path (Join-Path $Root "web\*") -Destination $OutDir -Recurse -Force

# Copy compiled flutter_assets into build/web/assets
$AssetsOut = Join-Path $OutDir "assets"
if (Test-Path $AssetsOut) { Remove-Item $AssetsOut -Recurse -Force }
Copy-Item -Path (Join-Path $Root "build\flutter_assets") -Destination $AssetsOut -Recurse -Force

# Flutter Web looks up assets through AssetManifest.bin.json (the base64 of
# AssetManifest.bin as a JSON string). `flutter build bundle` does not emit it,
# and without it every asset lookup fails — e.g. chessboard pieces render blank.
$ManifestBin = Join-Path $AssetsOut "AssetManifest.bin"
$ManifestJson = Join-Path $AssetsOut "AssetManifest.bin.json"
if ((Test-Path $ManifestBin) -and -not (Test-Path $ManifestJson)) {
    $b64 = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($ManifestBin))
    [System.IO.File]::WriteAllText($ManifestJson, ('"' + $b64 + '"'), [System.Text.UTF8Encoding]::new($false))
}

# Copy canvaskit + skwasm runtime from Flutter Web SDK
$CanvasKitOut = Join-Path $OutDir "canvaskit"
New-Item -ItemType Directory -Force -Path $CanvasKitOut | Out-Null
Copy-Item -Path (Join-Path $WebSdk "canvaskit\*") -Destination $CanvasKitOut -Recurse -Force

# Copy flutter.js & Wasm artifacts (remove stale debug source map)
Copy-Item -Path (Join-Path $WebSdk "flutter_js\flutter.js") -Destination (Join-Path $OutDir "flutter.js") -Force
Copy-Item -Path (Join-Path $WasmDir "main.dart.wasm") -Destination (Join-Path $OutDir "main.dart.wasm") -Force
Copy-Item -Path (Join-Path $WasmDir "main.dart.mjs") -Destination (Join-Path $OutDir "main.dart.mjs") -Force
if (Test-Path (Join-Path $WasmDir "main.dart.support.js")) {
    Copy-Item -Path (Join-Path $WasmDir "main.dart.support.js") -Destination (Join-Path $OutDir "main.dart.support.js") -Force
}
Remove-Item -Path (Join-Path $OutDir "main.dart.js") -ErrorAction SilentlyContinue

# Strip ALL debug sourcemaps (*.map) and native-only compressed bulk assets from build/web
$strippedCount = 0
Get-ChildItem -Path $OutDir -Recurse -Filter "*.map" -File -ErrorAction SilentlyContinue | ForEach-Object {
    Remove-Item -LiteralPath $_.FullName -Force
    $strippedCount++
}
foreach ($bulkAssetName in @("chessmind_local.db.gz", "chessmind_opening_book.bin.gz")) {
    Get-ChildItem -Path $AssetsOut -Recurse -Filter $bulkAssetName -File -ErrorAction SilentlyContinue | ForEach-Object {
        Remove-Item -LiteralPath $_.FullName -Force
        $strippedCount++
    }
}
Write-Host "  Stripped $strippedCount sourcemap/native-only bulk files."

Write-Host "[4/4] Generating flutter_bootstrap.js with live SHA-256 Wasm hashes..."
$PubspecText = Get-Content (Join-Path $Root "pubspec.yaml") -Raw
$VersionLine = ([regex]::Match($PubspecText, '(?m)^version:\s*([^\s+]+)(?:\+(\d+))?')).Groups
$AppVersion = if ($VersionLine[1].Success) { $VersionLine[1].Value } else { "8.9.0" }
$BuildNumber = if ($VersionLine[2].Success) { $VersionLine[2].Value } else { "17" }

$EngineRevFile = Join-Path $FlutterSdk "bin\internal\engine.version"
$EngineRev = if (Test-Path $EngineRevFile) { (Get-Content $EngineRevFile -Raw).Trim() } else { "4d35714800b9266b6693a58e1225ecd7e9e45ed7" }

function Get-LowerSha256($path) {
    (Get-FileHash -Path $path -Algorithm SHA256).Hash.ToLowerInvariant()
}

$Hashes = @{
    "main.dart.wasm" = Get-LowerSha256 (Join-Path $OutDir "main.dart.wasm")
    "canvaskit.wasm" = Get-LowerSha256 (Join-Path $CanvasKitOut "canvaskit.wasm")
    "chromium/canvaskit.wasm" = Get-LowerSha256 (Join-Path $CanvasKitOut "chromium\canvaskit.wasm")
    "skwasm.wasm" = Get-LowerSha256 (Join-Path $CanvasKitOut "skwasm.wasm")
    "skwasm_heavy.wasm" = Get-LowerSha256 (Join-Path $CanvasKitOut "skwasm_heavy.wasm")
    "webparagraph/canvaskit.wasm" = Get-LowerSha256 (Join-Path $CanvasKitOut "webparagraph\canvaskit.wasm")
    "wimp.wasm" = Get-LowerSha256 (Join-Path $CanvasKitOut "wimp.wasm")
}

$BuildConfigJson = @{
    engineRevision = $EngineRev
    wasmHashes = $Hashes
    builds = @(
        @{
            compileTarget = "dart2wasm"
            renderer = "skwasm"
            mainWasmPath = "main.dart.wasm"
            jsSupportRuntimePath = "main.dart.mjs"
        }
    )
} | ConvertTo-Json -Compress -Depth 6

$FlutterJs = Get-Content (Join-Path $OutDir "flutter.js") -Raw
$Bootstrap = @"
$FlutterJs
if (!window._flutter) {
  window._flutter = {};
}
_flutter.buildConfig = $BuildConfigJson;
// Load the renderer (skwasm/canvaskit) bundled in canvaskit/ instead of the
// gstatic CDN: offline-first, and the CDN request is blocked under the
// cross-origin isolation headers (COEP) that multi-threaded Wasm needs.
_flutter.loader.load({ config: { canvasKitBaseUrl: "canvaskit/" } });
"@
[System.IO.File]::WriteAllText((Join-Path $OutDir "flutter_bootstrap.js"), $Bootstrap, [System.Text.UTF8Encoding]::new($false))

$VersionJson = @{
    app_name = "chessmind"
    version = $AppVersion
    build_number = $BuildNumber
    package_name = "chessmind"
} | ConvertTo-Json -Compress
[System.IO.File]::WriteAllText((Join-Path $OutDir "version.json"), $VersionJson, [System.Text.UTF8Encoding]::new($false))

# Replace template placeholders inside index.html if present
$IndexPath = Join-Path $OutDir "index.html"
# Read as UTF-8 explicitly: Windows PowerShell 5.1 otherwise decodes BOM-less
# files as ANSI and re-encoding them double-encodes the Arabic title/description.
# The Flutter template uses $FLUTTER_BASE_HREF; leaving it unreplaced makes every
# asset URL resolve against "$FLUTTER_BASE_HREF/..." and the app loads blank.
$IndexHtml = (Get-Content $IndexPath -Raw -Encoding UTF8).
    Replace("{{flutter_service_worker_version}}", $BuildNumber).
    Replace("{{base_href}}", "/").
    Replace('$FLUTTER_BASE_HREF', "/")
[System.IO.File]::WriteAllText($IndexPath, $IndexHtml, [System.Text.UTF8Encoding]::new($false))

$WasmMb = [math]::Round((Get-Item (Join-Path $OutDir "main.dart.wasm")).Length / 1MB, 2)
Write-Host "SUCCESS: Production Wasm Release built -> $OutDir (main.dart.wasm: ${WasmMb} MB, v$AppVersion+$BuildNumber)"
