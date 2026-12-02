$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

$root = $PSScriptRoot
$exe = Join-Path $root 'src\ChessMind.Maui\bin\Release\net10.0-windows10.0.19041.0\win-x64\ChessMind.Maui.exe'

if (Test-Path $exe) {
    Start-Process -FilePath $exe
    exit 0
}

Write-Host '=== Preparing WinUI Desktop packages (resumable TLS 1.2) ===' -ForegroundColor Cyan
$feed = 'C:\Users\Fares\.nuget\win_local_feed'
New-Item -ItemType Directory -Force -Path $feed | Out-Null

$pkgs = @(
    @('microsoft.graphics.win2d', '1.3.2'),
    @('microsoft.io.recyclablememorystream', '3.0.1'),
    @('microsoft.windows.sdk.buildtools', '10.0.22621.756'),
    @('microsoft.web.webview2', '1.0.3179.45'),
    @('microsoft.windowsappsdk', '1.7.250909003')
)

foreach ($pkg in $pkgs) {
    $id = $pkg[0]; $ver = $pkg[1]
    $out = Join-Path $feed "$id.$ver.nupkg"
    $valid = $false
    if (Test-Path $out) {
        try {
            if ((Get-Item $out).Length -gt 10000) {
                $z = [System.IO.Compression.ZipFile]::OpenRead($out); $z.Dispose()
                $valid = $true
            }
        } catch { $valid = $false }
    }
    if ($valid) {
        Write-Host "OK cached: $id $ver"
        continue
    }

    $url = "https://api.nuget.org/v3-flatcontainer/$id/$ver/$id.$ver.nupkg"
    Write-Host "Downloading $id ($ver)..." -ForegroundColor Yellow
    & curl.exe --tlsv1.2 --tls-max 1.2 --ssl-no-revoke -4 --http1.1 -C - --retry 10 --retry-delay 3 --retry-all-errors -# -L $url -o $out
    if ($LASTEXITCODE -ne 0) { throw "Download failed for $id $ver" }
    $z = [System.IO.Compression.ZipFile]::OpenRead($out); $z.Dispose()
}

$cfg = Join-Path $root 'win_desktop_offline.nuget.config'
@"
<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <clear />
    <add key="dotnet-packs" value="C:\Program Files\dotnet\library-packs" />
    <add key="vs-offline" value="C:\Program Files (x86)\Microsoft SDKs\NuGetPackages" />
    <add key="user-cache" value="C:\Users\Fares\.nuget\packages" />
    <add key="win-feed" value="$feed" />
  </packageSources>
</configuration>
"@ | Set-Content -Path $cfg -Encoding UTF8

try {
    Write-Host '=== Restoring & Building Windows Desktop ===' -ForegroundColor Cyan
    $csproj = Join-Path $root 'src\ChessMind.Maui\ChessMind.Maui.csproj'
    dotnet restore $csproj -p:TargetFramework=net10.0-windows10.0.19041.0 -r win-x64 --configfile $cfg --ignore-failed-sources --no-dependencies -v minimal
    if ($LASTEXITCODE -ne 0) { throw 'Windows restore failed' }

    dotnet build $csproj -f net10.0-windows10.0.19041.0 -c Release -r win-x64 --no-restore -m:1 -v minimal
    if ($LASTEXITCODE -ne 0) { throw 'Windows build failed' }
} finally {
    Remove-Item $cfg -Force -ErrorAction SilentlyContinue
}

if (Test-Path $exe) {
    Start-Process -FilePath $exe
}
