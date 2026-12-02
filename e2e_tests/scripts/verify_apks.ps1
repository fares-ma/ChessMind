[CmdletBinding()]
param(
    [ValidateSet('predeploy', 'live', 'selftest')]
    [string]$Mode = 'predeploy',

    [switch]$AllowBaselineFlutterGaps,

    [string]$ConfigPath = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.IO.Compression.FileSystem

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

$aapt2 = $cfg.paths.aapt2Path
$apksigner = $cfg.paths.apksignerPath
$mauiApkPath = Join-Path $repoRoot ($cfg.paths.mauiApk -replace '/', '\')
$flutterApkPath = Join-Path $repoRoot ($cfg.paths.flutterApk -replace '/', '\')

$allowGaps = $AllowBaselineFlutterGaps.IsPresent
$errors = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]

function Invoke-NativeCapture {
    param(
        [string]$ExePath,
        [string[]]$Arguments
    )
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & $ExePath @Arguments 2>&1
        $code = $LASTEXITCODE
        return @{
            ExitCode = $code
            Output   = ($output | Out-String).Trim()
        }
    } finally {
        $ErrorActionPreference = $prevPref
    }
}

function Inspect-Apk {
    param(
        [string]$Name,
        [string]$ApkPath,
        [string]$ExpectedPackage,
        [double]$MinMb,
        [double]$MaxMb,
        [double]$MaxAssetEntryMb,
        [string[]]$RequiredPermissions,
        [string[]]$RequiredEntries,
        [string[]]$ForbiddenPrefixes,
        [bool]$RequireReleaseCert,
        [bool]$AllowMissingPermsAndDebugCert,
        [int]$MinSdkFloor,
        [int]$MinTargetSdkFloor
    )

    $info = [ordered]@{
        name         = $Name
        path         = $ApkPath
        exists       = (Test-Path $ApkPath)
        sizeBytes    = 0
        sizeMb       = 0.0
        packageName  = $null
        versionCode  = $null
        versionName  = $null
        minSdk       = $null
        targetSdk    = $null
        permissions  = @()
        signerDn     = $null
        isDebugCert  = $false
        verified     = $false
        bloatedItems = @()
        passed       = $false
    }

    if (-not $info.exists) {
        $errors.Add("${Name}: APK not found at '$ApkPath'.")
        return $info
    }

    $fileItem = Get-Item -Path $ApkPath
    $info.sizeBytes = [long]$fileItem.Length
    $info.sizeMb = [Math]::Round($fileItem.Length / 1MB, 2)

    if ($info.sizeMb -gt $MaxMb) {
        $errors.Add("${Name}: APK size $($info.sizeMb) MB exceeds ceiling $MaxMb MB.")
    }
    if ($info.sizeMb -lt $MinMb) {
        $warnings.Add("${Name}: APK size $($info.sizeMb) MB is below expected floor $MinMb MB.")
    }

    # aapt2 dump badging
    $badgingRes = Invoke-NativeCapture -ExePath $aapt2 -Arguments @('dump', 'badging', $ApkPath)
    if ($badgingRes.ExitCode -ne 0) {
        $errors.Add("${Name}: aapt2 dump badging failed (exit $($badgingRes.ExitCode)).")
    } else {
        if ($badgingRes.Output -match "package:\s+name='([^']+)'\s+versionCode='([^']+)'\s+versionName='([^']+)'") {
            $info.packageName = $Matches[1]
            $info.versionCode = $Matches[2]
            $info.versionName = $Matches[3]
            if ($info.packageName -ne $ExpectedPackage) {
                $errors.Add("${Name}: expected package '$ExpectedPackage', got '$($info.packageName)'.")
            }
        } else {
            $errors.Add("${Name}: could not parse package metadata from aapt2 dump badging.")
        }

        if ($badgingRes.Output -match "sdkVersion:'(\d+)'") {
            $info.minSdk = [int]$Matches[1]
            if ($info.minSdk -lt $MinSdkFloor) {
                $errors.Add("${Name}: minSdkVersion $($info.minSdk) < $MinSdkFloor.")
            }
        }
        if ($badgingRes.Output -match "targetSdkVersion:'(\d+)'") {
            $info.targetSdk = [int]$Matches[1]
            if ($info.targetSdk -lt $MinTargetSdkFloor) {
                $errors.Add("${Name}: targetSdkVersion $($info.targetSdk) < $MinTargetSdkFloor.")
            }
        }
    }

    # aapt2 dump permissions
    $permRes = Invoke-NativeCapture -ExePath $aapt2 -Arguments @('dump', 'permissions', $ApkPath)
    if ($permRes.ExitCode -ne 0) {
        $errors.Add("${Name}: aapt2 dump permissions failed (exit $($permRes.ExitCode)).")
    } else {
        $perms = New-Object System.Collections.Generic.List[string]
        foreach ($line in ($permRes.Output -split "`r?`n")) {
            if ($line -match "uses-permission:\s+name='([^']+)'") {
                $perms.Add($Matches[1])
            }
        }
        $info.permissions = $perms.ToArray()
        foreach ($reqPerm in $RequiredPermissions) {
            if ($perms -notcontains $reqPerm) {
                if ($AllowMissingPermsAndDebugCert) {
                    $warnings.Add("${Name}: baseline APK missing permission '$reqPerm' (allowed under -AllowBaselineFlutterGaps).")
                } else {
                    $errors.Add("${Name}: missing required permission '$reqPerm'.")
                }
            }
        }
    }

    # ZIP inspection
    $zip = [System.IO.Compression.ZipFile]::OpenRead($ApkPath)
    try {
        $entryNames = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
        $bloatList = New-Object System.Collections.Generic.List[string]
        $maxEntryBytes = [long]($MaxAssetEntryMb * 1MB)

        foreach ($entry in $zip.Entries) {
            [void]$entryNames.Add($entry.FullName)
            $isAssetOrDb = ($entry.FullName -like 'assets/*' -or $entry.FullName -match '\.(db|sqlite|sqlite3|csv|tsv|bin|json\.gz)$')
            if ($isAssetOrDb -and $entry.Length -gt $maxEntryBytes) {
                $mb = [Math]::Round($entry.Length / 1MB, 2)
                $bloatList.Add("$($entry.FullName) ($mb MB)")
            }
        }
        $info.bloatedItems = $bloatList.ToArray()
        if ($bloatList.Count -gt 0) {
            $errors.Add("${Name}: detected >$MaxAssetEntryMb MB DB/asset bloat: $($bloatList -join ', ')")
        }

        foreach ($reqEntry in $RequiredEntries) {
            if (-not $entryNames.Contains($reqEntry)) {
                $errors.Add("${Name}: missing required APK entry '$reqEntry'.")
            }
        }

        foreach ($badPrefix in $ForbiddenPrefixes) {
            $hasBad = $false
            foreach ($en in $entryNames) {
                if ($en.StartsWith($badPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $hasBad = $true
                    break
                }
            }
            if ($hasBad) {
                $errors.Add("${Name}: forbidden architecture/prefix '$badPrefix' present in APK.")
            }
        }
    } finally {
        $zip.Dispose()
    }

    # apksigner verify
    if (Test-Path $apksigner) {
        $sigRes = Invoke-NativeCapture -ExePath $apksigner -Arguments @('verify', '--print-certs', $ApkPath)
        if ($sigRes.ExitCode -ne 0) {
            $errors.Add("${Name}: apksigner verify failed (exit $($sigRes.ExitCode)): $($sigRes.Output)")
        } else {
            $info.verified = $true
            if ($sigRes.Output -match 'Signer #1 certificate DN:\s*(.+)') {
                $info.signerDn = $Matches[1].Trim()
                if ($info.signerDn -match 'CN=Android Debug') {
                    $info.isDebugCert = $true
                    if ($RequireReleaseCert) {
                        if ($AllowMissingPermsAndDebugCert) {
                            $warnings.Add("${Name}: baseline APK signed with Android Debug cert '$($info.signerDn)' (allowed under -AllowBaselineFlutterGaps).")
                        } else {
                            $errors.Add("${Name}: APK is signed with Android Debug cert instead of release keystore.")
                        }
                    }
                }
            }
        }
    } else {
        $errors.Add("${Name}: apksigner.bat not found at '$apksigner'.")
    }

    $info.passed = ($errors.Count -eq 0)
    return $info
}

if (-not (Test-Path $aapt2)) {
    $errors.Add("aapt2.exe not found at '$aapt2'.")
}

$mauiPreErrors = $errors.Count
$mauiInfo = Inspect-Apk `
    -Name 'MAUI' `
    -ApkPath $mauiApkPath `
    -ExpectedPackage 'com.fares.chessmind' `
    -MinMb ([double]$cfg.thresholds.mauiApkMinMb) `
    -MaxMb ([double]$cfg.thresholds.mauiApkMaxMb) `
    -MaxAssetEntryMb ([double]$cfg.thresholds.maxAssetEntryMb) `
    -RequiredPermissions @('android.permission.INTERNET', 'android.permission.POST_NOTIFICATIONS') `
    -RequiredEntries @('lib/arm64-v8a/libmonodroid.so') `
    -ForbiddenPrefixes @() `
    -RequireReleaseCert $true `
    -AllowMissingPermsAndDebugCert $false `
    -MinSdkFloor 21 `
    -MinTargetSdkFloor 35
$mauiInfo.passed = ($errors.Count -eq $mauiPreErrors)

$flutterPreErrors = $errors.Count
$flutterInfo = Inspect-Apk `
    -Name 'Flutter' `
    -ApkPath $flutterApkPath `
    -ExpectedPackage 'com.chessmind.chessmind' `
    -MinMb ([double]$cfg.thresholds.flutterApkMinMb) `
    -MaxMb ([double]$cfg.thresholds.flutterApkMaxMb) `
    -MaxAssetEntryMb ([double]$cfg.thresholds.maxAssetEntryMb) `
    -RequiredPermissions @('android.permission.INTERNET') `
    -RequiredEntries @('lib/arm64-v8a/libmultistockfish_light.so', 'lib/arm64-v8a/libflutter.so', 'lib/arm64-v8a/libapp.so') `
    -ForbiddenPrefixes @('lib/x86_64/', 'lib/armeabi-v7a/') `
    -RequireReleaseCert $true `
    -AllowMissingPermsAndDebugCert $allowGaps `
    -MinSdkFloor 24 `
    -MinTargetSdkFloor 35
$flutterInfo.passed = ($errors.Count -eq $flutterPreErrors)

$status = 'PASS'
if ($errors.Count -gt 0) {
    $status = 'FAIL'
} elseif ($warnings.Count -gt 0) {
    $status = 'PASS_WITH_BASELINE_WARNINGS'
}

$result = [ordered]@{
    script                   = 'verify_apks.ps1'
    mode                     = $Mode
    allowBaselineFlutterGaps = $allowGaps
    status                   = $status
    maui                     = $mauiInfo
    flutter                  = $flutterInfo
    warnings                 = $warnings.ToArray()
    errors                   = $errors.ToArray()
}

$result | ConvertTo-Json -Depth 6
if ($errors.Count -gt 0) {
    exit 1
}
exit 0
