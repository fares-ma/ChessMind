[CmdletBinding()]
param(
    [ValidateSet('predeploy', 'live', 'selftest')]
    [string]$Mode = 'predeploy',

    [ValidateSet('1', '2', '3', '4', 'all')]
    [string]$Tier = 'all',

    [switch]$StopOnFail
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$e2eRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$scriptsDir = Join-Path $e2eRoot 'scripts'
$artifactsDir = Join-Path $e2eRoot 'artifacts'
$slnPath = Join-Path $e2eRoot 'dotnet\ChessMind.E2E.sln'
$flutterE2eDir = Join-Path $e2eRoot 'flutter_e2e'

if (-not (Test-Path $artifactsDir)) {
    [void](New-Item -ItemType Directory -Path $artifactsDir -Force)
}

$configPath = if ($Mode -eq 'live') {
    Join-Path $e2eRoot 'config\e2e.live.example.json'
} else {
    Join-Path $e2eRoot 'config\e2e.predeploy.json'
}

if (-not (Test-Path $configPath)) {
    [Console]::Error.WriteLine("Config file not found at '$configPath'.")
    exit 2
}

# Fail-fast live secrets check
if ($Mode -eq 'live') {
    $missingKeys = New-Object System.Collections.Generic.List[string]
    foreach ($kName in @('CHESSMIND_KEY_1', 'CHESSMIND_KEY_2', 'CHESSMIND_KEY_3')) {
        $kVal = [Environment]::GetEnvironmentVariable($kName)
        if ([string]::IsNullOrWhiteSpace($kVal)) {
            $missingKeys.Add($kName)
        }
    }
    if ($missingKeys.Count -gt 0) {
        [Console]::Error.WriteLine("Live mode requires environment variables: " + ($missingKeys -join ', '))
        exit 2
    }
}

$selectedTiers = if ($Tier -eq 'all') { @('1', '2', '3', '4') } else { @($Tier) }
$startedUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

$summary = [ordered]@{
    timestampUtc = $startedUtc
    mode         = $Mode
    tierScope    = $Tier
    stopOnFail   = $StopOnFail.IsPresent
    syntaxChecks = @()
    scripts      = @()
    dotnetBuild  = $null
    tiers        = @()
    flutterE2E   = [ordered]@{
        present     = (Test-Path (Join-Path $flutterE2eDir 'pubspec.yaml'))
        status      = 'NOT_YET_CREATED'
        passed      = 0
        failed      = 0
        skipped     = 0
        executed    = 0
        tiers       = @()
        note        = 'E2E-M2 has not created e2e_tests/flutter_e2e yet.'
    }
    totals       = [ordered]@{
        passed           = 0
        failed           = 0
        skippedSelftest  = 0
        skippedPredeploy = 0
        skippedOther     = 0
        scriptFailures   = 0
        flutterPassed    = 0
        flutterFailed    = 0
        flutterSkipped   = 0
    }
    success      = $false
}

function Write-SummaryReports {
    param([System.Collections.Specialized.OrderedDictionary]$Data)

    $jsonPath = Join-Path $artifactsDir 'e2e_summary.json'
    $mdPath = Join-Path $artifactsDir 'e2e_summary.md'

    $Data | ConvertTo-Json -Depth 10 | Set-Content -Path $jsonPath -Encoding UTF8

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('# ChessMind E2E Summary Report')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine("- **Timestamp (UTC)**: $($Data.timestampUtc)")
    [void]$sb.AppendLine("- **Mode**: ``$($Data.mode)``")
    [void]$sb.AppendLine("- **Tier Scope**: ``$($Data.tierScope)``")
    $overallStr = if ($Data.success) { 'PASS' } else { 'FAIL' }
    [void]$sb.AppendLine("- **Overall Result**: **$overallStr**")
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('## Totals')
    [void]$sb.AppendLine("| Metric | Count |")
    [void]$sb.AppendLine("|---|---:|")
    [void]$sb.AppendLine("| Passed (.NET Tests) | $($Data.totals.passed) |")
    [void]$sb.AppendLine("| Passed (Flutter E2E) | $($Data.totals.flutterPassed) |")
    [void]$sb.AppendLine("| Failed (Flutter E2E) | $($Data.totals.flutterFailed) |")
    [void]$sb.AppendLine("| Failed (Total) | $($Data.totals.failed) |")
    [void]$sb.AppendLine("| Skipped (``SKIPPED_SELFTEST``) | $($Data.totals.skippedSelftest) |")
    [void]$sb.AppendLine("| Skipped (``SKIPPED_PREDEPLOY``) | $($Data.totals.skippedPredeploy) |")
    [void]$sb.AppendLine("| Script Failures | $($Data.totals.scriptFailures) |")
    [void]$sb.AppendLine('')

    if (@($Data.syntaxChecks).Count -gt 0) {
        [void]$sb.AppendLine('## PowerShell 5.1 Syntax Checks')
        [void]$sb.AppendLine('| File | Parse Errors | Status |')
        [void]$sb.AppendLine('|---|---:|---|')
        foreach ($sc in @($Data.syntaxChecks)) {
            [void]$sb.AppendLine("| ``$($sc.file)`` | $($sc.errorCount) | $($sc.status) |")
        }
        [void]$sb.AppendLine('')
    }

    if (@($Data.scripts).Count -gt 0) {
        [void]$sb.AppendLine('## Verification Scripts')
        [void]$sb.AppendLine('| Script | Exit Code | Status |')
        [void]$sb.AppendLine('|---|---:|---|')
        foreach ($sr in @($Data.scripts)) {
            [void]$sb.AppendLine("| ``$($sr.name)`` | $($sr.exitCode) | $($sr.status) |")
        }
        [void]$sb.AppendLine('')
    }

    if (@($Data.tiers).Count -gt 0) {
        [void]$sb.AppendLine('## .NET E2E Tiers')
        [void]$sb.AppendLine('| Tier | Executed | Passed | Failed | Skipped (Mode) | Status |')
        [void]$sb.AppendLine('|---|---:|---:|---:|---:|---|')
        foreach ($tr in @($Data.tiers)) {
            [void]$sb.AppendLine("| Tier $($tr.tier) | $($tr.executed) | $($tr.passed) | $($tr.failed) | $($tr.skippedModeCount) ($($tr.skipReason)) | $($tr.status) |")
        }
        [void]$sb.AppendLine('')
    }

    [void]$sb.AppendLine("## Flutter E2E")
    [void]$sb.AppendLine("- **Present**: $($Data.flutterE2E.present)")
    [void]$sb.AppendLine("- **Status**: ``$($Data.flutterE2E.status)`` - $($Data.flutterE2E.note)")
    if (@($Data.flutterE2E.tiers).Count -gt 0) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('| Tier | Tag Expr | Executed | Passed | Failed | Skipped | Status |')
        [void]$sb.AppendLine('|---|---|---:|---:|---:|---:|---|')
        foreach ($ft in @($Data.flutterE2E.tiers)) {
            [void]$sb.AppendLine("| Tier $($ft.tier) | ``$($ft.tagExpr)`` | $($ft.executed) | $($ft.passed) | $($ft.failed) | $($ft.skipped) | $($ft.status) |")
        }
    }

    $sb.ToString() | Set-Content -Path $mdPath -Encoding UTF8
}

function Invoke-PsSyntaxChecks {
    $filesToCheck = @((Join-Path $e2eRoot 'run_e2e.ps1'))
    $psScripts = Get-ChildItem -Path $scriptsDir -Filter '*.ps1' -File | Sort-Object Name
    foreach ($ps in $psScripts) { $filesToCheck += $ps.FullName }

    $results = New-Object System.Collections.Generic.List[object]
    $hasError = $false
    foreach ($f in $filesToCheck) {
        $raw = Get-Content -Path $f -Raw -Encoding UTF8
        $parseErrors = $null
        [void][System.Management.Automation.PSParser]::Tokenize($raw, [ref]$parseErrors)
        $errCount = if ($null -eq $parseErrors) { 0 } else { $parseErrors.Count }
        $status = 'PASS'
        if ($errCount -ne 0) {
            $status = 'FAIL'
            $hasError = $true
        }
        $results.Add([ordered]@{
            file       = (Split-Path -Leaf $f)
            errorCount = $errCount
            status     = $status
        })
    }
    $summary.syntaxChecks = $results.ToArray()
    return (-not $hasError)
}

function Invoke-VerificationScript {
    param(
        [string]$ScriptName,
        [string[]]$ExtraArgs
    )
    $scriptPath = Join-Path $scriptsDir $ScriptName
    $allArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $scriptPath, '-Mode', $Mode, '-ConfigPath', $configPath) + $ExtraArgs
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $rawOut = & powershell.exe @allArgs 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevPref
    }
    $outText = ($rawOut | Out-String).Trim()
    $parsedJson = $null
    $status = if ($exitCode -eq 0) { 'PASS' } else { 'FAIL' }
    try {
        $parsedJson = $outText | ConvertFrom-Json
        if ($parsedJson.PSObject.Properties['status']) {
            $status = [string]$parsedJson.status
        }
    } catch {
        # Keep raw text if JSON parse failed
    }

    if ($exitCode -ne 0) {
        $summary.totals.scriptFailures++
    }

    $rawText = if ($null -eq $parsedJson) { $outText } else { $null }
    return [ordered]@{
        name     = $ScriptName
        exitCode = $exitCode
        status   = $status
        details  = $parsedJson
        raw      = $rawText
    }
}

function Get-DotnetTestCount {
    param([string]$FilterExpr)
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & dotnet test $slnPath --no-build -c Release --list-tests --filter "$FilterExpr" 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevPref
    }
    if ($code -ne 0) { return 0 }
    $count = 0
    $inList = $false
    foreach ($line in $out) {
        $s = [string]$line
        if ($s -match 'The following Tests are available:') {
            $inList = $true
            continue
        }
        if ($inList -and $s -match '^\s{4}\S') {
            $count++
        }
    }
    return $count
}

$prevE2eMode = $env:CHESSMIND_E2E_MODE
$prevE2eCfg = $env:CHESSMIND_E2E_CONFIG
$env:CHESSMIND_E2E_MODE = $Mode
$env:CHESSMIND_E2E_CONFIG = $configPath

try {
    # 1. PS 5.1 Syntax Checks (always fast; explicitly required in selftest)
    $syntaxOk = Invoke-PsSyntaxChecks
    if (-not $syntaxOk) {
        $summary.totals.scriptFailures++
        $summary.success = $false
        Write-SummaryReports -Data $summary
        Write-Error 'PowerShell 5.1 syntax check failed.'
        exit 1
    }

    # 2. Verification scripts
    $scriptRuns = New-Object System.Collections.Generic.List[object]
    $apkArgs = if ($Mode -eq 'selftest') { @('-AllowBaselineFlutterGaps') } else { @() }

    $scriptSequence = @(
        @{ Name = 'verify_shared_content.ps1'; Args = @() },
        @{ Name = 'verify_apks.ps1'; Args = $apkArgs },
        @{ Name = 'verify_server_host.ps1'; Args = @() }
    )

    foreach ($sc in $scriptSequence) {
        $res = Invoke-VerificationScript -ScriptName $sc.Name -ExtraArgs $sc.Args
        $scriptRuns.Add($res)
        $summary.scripts = $scriptRuns.ToArray()
        if ($res.exitCode -ne 0 -and $StopOnFail.IsPresent) {
            $summary.success = $false
            Write-SummaryReports -Data $summary
            Write-Output ($summary | ConvertTo-Json -Depth 8)
            exit 1
        }
    }

    # 3. Build .NET E2E Solution
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $buildOut = & dotnet build $slnPath -c Release --verbosity minimal 2>&1
    $buildExit = $LASTEXITCODE
    $ErrorActionPreference = $prevPref

    $buildStatus = if ($buildExit -eq 0) { 'PASS' } else { 'FAIL' }
    $summary.dotnetBuild = [ordered]@{
        exitCode = $buildExit
        status   = $buildStatus
    }
    if ($buildExit -ne 0) {
        $summary.totals.failed++
        $summary.success = $false
        Write-SummaryReports -Data $summary
        Write-Error ("dotnet build failed:`n" + ($buildOut | Out-String))
        exit 1
    }

    # 4. Execute .NET tests per tier using TRX XML parsing
    $tierResults = New-Object System.Collections.Generic.List[object]
    foreach ($t in $selectedTiers) {
        $trxName = "tier${t}_${Mode}.trx"
        $trxPath = Join-Path $artifactsDir $trxName
        if (Test-Path $trxPath) { Remove-Item -Path $trxPath -Force }

        $runFilter = if ($Mode -eq 'live') {
            "Tier=Tier$t&(Mode=Live|Mode=PredeployAndLive|Mode=Predeploy)"
        } else {
            "Tier=Tier$t&(Mode=Predeploy|Mode=PredeployAndLive)"
        }

        $skippedModeCount = 0
        $skipReason = 'NONE'
        if ($Mode -eq 'selftest') {
            $skippedModeCount = Get-DotnetTestCount -FilterExpr "Tier=Tier$t&Mode=Live"
            $skipReason = 'SKIPPED_SELFTEST'
            $summary.totals.skippedSelftest += $skippedModeCount
        } elseif ($Mode -eq 'predeploy') {
            $skippedModeCount = Get-DotnetTestCount -FilterExpr "Tier=Tier$t&Mode=Live"
            $skipReason = 'SKIPPED_PREDEPLOY'
            $summary.totals.skippedPredeploy += $skippedModeCount
        }

        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $testOut = & dotnet test $slnPath --no-build -c Release --filter "$runFilter" --results-directory $artifactsDir --logger "trx;LogFileName=$trxName" --verbosity minimal 2>&1
        $testExit = $LASTEXITCODE
        $ErrorActionPreference = $prevPref

        $executed = 0
        $passed = 0
        $failed = 0
        $notExecuted = 0

        if (Test-Path $trxPath) {
            [xml]$trxXml = Get-Content -Path $trxPath -Encoding UTF8
            $counters = $trxXml.TestRun.ResultSummary.Counters
            if ($null -ne $counters) {
                $executed = [int]$counters.executed
                $passed = [int]$counters.passed
                $failed = [int]$counters.failed
                $notExecuted = [int]$counters.notExecuted
            }
        }

        $summary.totals.passed += $passed
        $summary.totals.failed += $failed
        $summary.totals.skippedOther += $notExecuted

        $tierStatus = 'PASS'
        if ($testExit -ne 0 -or $failed -gt 0) {
            $tierStatus = 'FAIL'
        } elseif ($Mode -eq 'live' -and ($notExecuted -gt 0 -or $skippedModeCount -gt 0)) {
            $tierStatus = 'FAIL_LIVE_SKIP'
            $summary.totals.failed++
        } elseif ($executed -eq 0) {
            $tierStatus = 'FAIL_ZERO_EXECUTED'
            $summary.totals.failed++
        }

        $tierObj = [ordered]@{
            tier             = $t
            filter           = $runFilter
            exitCode         = $testExit
            executed         = $executed
            passed           = $passed
            failed           = $failed
            notExecuted      = $notExecuted
            skippedModeCount = $skippedModeCount
            skipReason       = $skipReason
            status           = $tierStatus
            trxPath          = $trxPath
        }
        $tierResults.Add($tierObj)
        $summary.tiers = $tierResults.ToArray()

        if (($tierStatus -like 'FAIL*') -and $StopOnFail.IsPresent) {
            $summary.success = $false
            Write-SummaryReports -Data $summary
            Write-Output ($summary | ConvertTo-Json -Depth 8)
            exit 1
        }
    }

    # 5. Flutter E2E (if E2E-M2 has created flutter_e2e/pubspec.yaml)
    if (Test-Path (Join-Path $flutterE2eDir 'pubspec.yaml')) {
        $flutterTierResults = New-Object System.Collections.Generic.List[object]
        $flutterTotalPassed = 0
        $flutterTotalFailed = 0
        $flutterTotalSkipped = 0
        $flutterTotalExecuted = 0
        $flutterOverallStatus = 'PASS'
        $flutterNotes = New-Object System.Collections.Generic.List[string]

        Push-Location $flutterE2eDir
        try {
            $pkgCfgPath = Join-Path $flutterE2eDir '.dart_tool\package_config.json'
            if (-not (Test-Path $pkgCfgPath)) {
                $prevPref = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                $pubOut = & flutter pub get --offline 2>&1
                $pubExit = $LASTEXITCODE
                if ($pubExit -ne 0) {
                    $pubOut = & flutter pub get 2>&1
                    $pubExit = $LASTEXITCODE
                }
                $ErrorActionPreference = $prevPref
                if ($pubExit -ne 0) {
                    $flutterOverallStatus = 'FAIL'
                    $summary.totals.failed++
                    $flutterNotes.Add("flutter pub get failed: " + (($pubOut | Out-String).Trim()))
                }
            }

            if ($flutterOverallStatus -eq 'PASS') {
                foreach ($t in $selectedTiers) {
                    $tagExpr = if ($Mode -eq 'live') {
                        "tier$t && live"
                    } else {
                        "tier$t && predeploy"
                    }
                    $flJsonName = "flutter_tier${t}_${Mode}.json"
                    $flJsonPath = Join-Path $artifactsDir $flJsonName
                    if (Test-Path $flJsonPath) { Remove-Item -Path $flJsonPath -Force }

                    $flArgs = @(
                        'test',
                        '--no-pub',
                        '-t', $tagExpr,
                        "--dart-define=CHESSMIND_E2E_MODE=$Mode"
                    )
                    if (-not [string]::IsNullOrWhiteSpace($env:CHESSMIND_BASE_URL)) {
                        $flArgs += "--dart-define=CHESSMIND_BASE_URL=$($env:CHESSMIND_BASE_URL)"
                    }
                    $flArgs += @('--file-reporter', "json:$flJsonPath")

                    $prevPref = $ErrorActionPreference
                    $ErrorActionPreference = 'Continue'
                    $flOut = & flutter @flArgs 2>&1
                    $flExit = $LASTEXITCODE
                    $ErrorActionPreference = $prevPref
                    $flOutStr = ($flOut | Out-String).Trim()

                    $flPassed = 0
                    $flFailed = 0
                    $flSkipped = 0
                    $flExecuted = 0

                    if (Test-Path $flJsonPath) {
                        $testMetaById = @{}
                        $jsonLines = Get-Content -Path $flJsonPath -Encoding UTF8
                        foreach ($line in $jsonLines) {
                            if ([string]::IsNullOrWhiteSpace($line)) { continue }
                            try {
                                $evt = $line | ConvertFrom-Json
                            } catch {
                                continue
                            }
                            $evtType = ''
                            if ($evt.PSObject.Properties['type']) {
                                $evtType = [string]$evt.type
                            }
                            if ($evtType -eq 'testStart' -and $evt.PSObject.Properties['test']) {
                                $tObj = $evt.test
                                $tId = [string]$tObj.id
                                $metaSkipped = $false
                                if ($tObj.PSObject.Properties['metadata'] -and $null -ne $tObj.metadata -and $tObj.metadata.PSObject.Properties['skip']) {
                                    $metaSkipped = [bool]$tObj.metadata.skip
                                }
                                $testMetaById[$tId] = @{
                                    name    = [string]$tObj.name
                                    skipped = $metaSkipped
                                }
                            } elseif ($evtType -eq 'testDone') {
                                $isHidden = $false
                                if ($evt.PSObject.Properties['hidden']) {
                                    $isHidden = [bool]$evt.hidden
                                }
                                if ($isHidden) { continue }

                                $tId = [string]$evt.testID
                                $isSkipped = $false
                                if ($evt.PSObject.Properties['skipped']) {
                                    $isSkipped = [bool]$evt.skipped
                                } elseif ($testMetaById.ContainsKey($tId)) {
                                    $isSkipped = [bool]$testMetaById[$tId].skipped
                                }

                                $resVal = ''
                                if ($evt.PSObject.Properties['result']) {
                                    $resVal = [string]$evt.result
                                }

                                $flExecuted++
                                if ($isSkipped) {
                                    $flSkipped++
                                } elseif ($resVal -eq 'success') {
                                    $flPassed++
                                } else {
                                    $flFailed++
                                }
                            }
                        }
                    }

                    $flTierStatus = 'PASS'
                    $noTestsMatched = ($flExecuted -eq 0) -and ($flExit -eq 79 -or $flOutStr -match 'No tests ran')
                    if ($noTestsMatched) {
                        $flTierStatus = 'FAIL_ZERO_EXECUTED'
                        $summary.totals.failed++
                        $flutterOverallStatus = 'FAIL'
                    } elseif ($flExit -ne 0 -or $flFailed -gt 0) {
                        $flTierStatus = 'FAIL'
                        $summary.totals.failed += [Math]::Max(1, $flFailed)
                        $flutterOverallStatus = 'FAIL'
                    } elseif ($Mode -eq 'live' -and $flSkipped -gt 0) {
                        $flTierStatus = 'FAIL_LIVE_SKIP'
                        $summary.totals.failed++
                        $flutterOverallStatus = 'FAIL'
                    } elseif ($flExecuted -eq 0) {
                        $flTierStatus = 'FAIL_ZERO_EXECUTED'
                        $summary.totals.failed++
                        $flutterOverallStatus = 'FAIL'
                    }

                    $flutterTotalExecuted += $flExecuted
                    $flutterTotalPassed += $flPassed
                    $flutterTotalFailed += $flFailed
                    $flutterTotalSkipped += $flSkipped
                    $summary.totals.flutterPassed += $flPassed
                    $summary.totals.flutterFailed += $flFailed
                    $summary.totals.flutterSkipped += $flSkipped
                    if ($Mode -eq 'live' -and $flSkipped -gt 0) {
                        $summary.totals.skippedOther += $flSkipped
                    }

                    $flutterNotes.Add("Tier ${t}: ${flTierStatus} (passed=${flPassed}, failed=${flFailed}, skipped=${flSkipped})")
                    $flutterTierResults.Add([ordered]@{
                        tier       = $t
                        tagExpr    = $tagExpr
                        exitCode   = $flExit
                        executed   = $flExecuted
                        passed     = $flPassed
                        failed     = $flFailed
                        skipped    = $flSkipped
                        status     = $flTierStatus
                        reportPath = $flJsonPath
                    })

                    $summary.flutterE2E = [ordered]@{
                        present  = $true
                        status   = $flutterOverallStatus
                        passed   = $flutterTotalPassed
                        failed   = $flutterTotalFailed
                        skipped  = $flutterTotalSkipped
                        executed = $flutterTotalExecuted
                        tiers    = $flutterTierResults.ToArray()
                        note     = ($flutterNotes.ToArray() -join '; ')
                    }

                    if (($flTierStatus -like 'FAIL*') -and $StopOnFail.IsPresent) {
                        $summary.success = $false
                        Write-SummaryReports -Data $summary
                        Write-Output ($summary | ConvertTo-Json -Depth 8)
                        exit 1
                    }
                }
            } else {
                $summary.flutterE2E = [ordered]@{
                    present  = $true
                    status   = $flutterOverallStatus
                    passed   = 0
                    failed   = 1
                    skipped  = 0
                    executed = 0
                    tiers    = @()
                    note     = ($flutterNotes.ToArray() -join '; ')
                }
            }
        } finally {
            Pop-Location
        }
    }

    $allOk = ($summary.totals.failed -eq 0) -and ($summary.totals.scriptFailures -eq 0)
    if ($Mode -eq 'live' -and ($summary.totals.skippedOther -gt 0 -or $summary.totals.skippedPredeploy -gt 0 -or $summary.totals.skippedSelftest -gt 0)) {
        $allOk = $false
    }
    $summary.success = $allOk

    Write-SummaryReports -Data $summary
    Write-Output ($summary | ConvertTo-Json -Depth 8)

    if ($allOk) {
        exit 0
    }
    exit 1
} finally {
    $env:CHESSMIND_E2E_MODE = $prevE2eMode
    $env:CHESSMIND_E2E_CONFIG = $prevE2eCfg
}
