[CmdletBinding()]
param(
    [ValidateSet('predeploy', 'live', 'selftest')]
    [string]$Mode = 'predeploy',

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

$lotusApkPath = Join-Path $repoRoot ($cfg.paths.lotusApk -replace '/', '\')
$contractsDir = Join-Path $repoRoot ($cfg.paths.sharedContractsDir -replace '/', '\')
$etlDir = Join-Path $repoRoot ($cfg.paths.sharedEtlDir -replace '/', '\')
$contentDir = Join-Path $repoRoot ($cfg.paths.sharedContentDir -replace '/', '\')

$errors = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]

function Read-ZipEntryAutoDecompressText {
    param(
        [System.IO.Compression.ZipArchive]$Zip,
        [string]$EntryPath
    )
    $entry = $Zip.GetEntry($EntryPath)
    if ($null -eq $entry) {
        return $null
    }
    $stream = $entry.Open()
    $ms = New-Object System.IO.MemoryStream
    try {
        $stream.CopyTo($ms)
        $bytes = $ms.ToArray()
    } finally {
        $stream.Dispose()
        $ms.Dispose()
    }
    if ($bytes.Length -ge 2 -and $bytes[0] -eq 0x1F -and $bytes[1] -eq 0x8B) {
        $gms = New-Object System.IO.MemoryStream(, $bytes)
        $gz = New-Object System.IO.Compression.GZipStream($gms, [System.IO.Compression.CompressionMode]::Decompress)
        $sr = New-Object System.IO.StreamReader($gz, [System.Text.Encoding]::UTF8)
        try {
            return $sr.ReadToEnd()
        } finally {
            $sr.Dispose()
            $gz.Dispose()
            $gms.Dispose()
        }
    }
    return [System.Text.Encoding]::UTF8.GetString($bytes)
}

function Read-FileAutoDecompressText {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -ge 2 -and $bytes[0] -eq 0x1F -and $bytes[1] -eq 0x8B) {
        $gms = New-Object System.IO.MemoryStream(, $bytes)
        $gz = New-Object System.IO.Compression.GZipStream($gms, [System.IO.Compression.CompressionMode]::Decompress)
        $sr = New-Object System.IO.StreamReader($gz, [System.Text.Encoding]::UTF8)
        try {
            return $sr.ReadToEnd()
        } finally {
            $sr.Dispose()
            $gz.Dispose()
            $gms.Dispose()
        }
    }
    return [System.Text.Encoding]::UTF8.GetString($bytes)
}

# 1. Validate Lotus 4.0.6 Reference APK layout
$lotusInfo = [ordered]@{
    exists           = (Test-Path $lotusApkPath)
    chapters         = 0
    sections         = 0
    lessons          = 0
    snippets         = 0
    quizzes          = 0
    arrowSnippets    = 0
    circleSnippets   = 0
    beginner3Absent  = $false
    debugSeparated   = $false
    puzzleCsvCount   = 0
    locArKeys        = 0
    openingArKeys    = 0
    endgameArKeys    = 0
}

if (-not $lotusInfo.exists) {
    $errors.Add("Lotus reference APK not found at '$lotusApkPath'.")
} else {
    $zip = [System.IO.Compression.ZipFile]::OpenRead($lotusApkPath)
    try {
        $idxText = Read-ZipEntryAutoDecompressText -Zip $zip -EntryPath 'assets/flutter_assets/assets/course/index.json'
        if ([string]::IsNullOrWhiteSpace($idxText)) {
            $errors.Add('Lotus APK missing assets/flutter_assets/assets/course/index.json.')
        } else {
            $idxObj = $idxText | ConvertFrom-Json
            $chapters = @($idxObj.chapters)
            $lotusInfo.chapters = $chapters.Count
            $lotusInfo.beginner3Absent = ($null -eq $zip.GetEntry('assets/flutter_assets/assets/course/chapters/beginner_3.json'))
            $lotusInfo.debugSeparated = ($null -ne $zip.GetEntry('assets/flutter_assets/assets/course_debug/endgame_8.json'))

            if ($lotusInfo.chapters -ne [int]$cfg.thresholds.expectedChapters) {
                $errors.Add("Lotus APK chapters=$($lotusInfo.chapters), expected $($cfg.thresholds.expectedChapters).")
            }
            if (-not $lotusInfo.beginner3Absent) {
                $errors.Add('Unexpected beginner_3.json found in Lotus APK.')
            }
            if (-not $lotusInfo.debugSeparated) {
                $errors.Add('Expected course_debug/endgame_8.json in Lotus APK.')
            }

            foreach ($ch in $chapters) {
                $chText = Read-ZipEntryAutoDecompressText -Zip $zip -EntryPath ("assets/flutter_assets/assets/course/chapters/" + $ch.chapter + ".json")
                if ([string]::IsNullOrWhiteSpace($chText)) {
                    $errors.Add("Lotus APK missing chapter '$($ch.chapter)'.")
                    continue
                }
                $chObj = $chText | ConvertFrom-Json
                foreach ($sec in @($chObj.sections)) {
                    $lotusInfo.sections++
                    foreach ($el in @($sec.elements)) {
                        $lotusInfo.lessons++
                        foreach ($sn in @($el.data.snippets)) {
                            $lotusInfo.snippets++
                            if ($sn.PSObject.Properties['quiz'] -and $null -ne $sn.quiz) { $lotusInfo.quizzes++ }
                            if ($sn.PSObject.Properties['arrows'] -and $null -ne $sn.arrows) { $lotusInfo.arrowSnippets++ }
                            if ($sn.PSObject.Properties['circles'] -and $null -ne $sn.circles) { $lotusInfo.circleSnippets++ }
                        }
                    }
                }
            }

            if ($lotusInfo.sections -ne [int]$cfg.thresholds.expectedSections) {
                $errors.Add("Lotus APK sections=$($lotusInfo.sections), expected $($cfg.thresholds.expectedSections).")
            }
            if ($lotusInfo.lessons -ne [int]$cfg.thresholds.expectedLessons) {
                $errors.Add("Lotus APK lessons=$($lotusInfo.lessons), expected $($cfg.thresholds.expectedLessons).")
            }
            if ($lotusInfo.snippets -ne [int]$cfg.thresholds.expectedSnippets) {
                $errors.Add("Lotus APK snippets=$($lotusInfo.snippets), expected $($cfg.thresholds.expectedSnippets).")
            }
            if ($lotusInfo.quizzes -ne [int]$cfg.thresholds.expectedQuizzes) {
                $errors.Add("Lotus APK quizzes=$($lotusInfo.quizzes), expected $($cfg.thresholds.expectedQuizzes).")
            }
            if ($lotusInfo.arrowSnippets -ne [int]$cfg.thresholds.expectedArrows) {
                $errors.Add("Lotus APK arrows=$($lotusInfo.arrowSnippets), expected $($cfg.thresholds.expectedArrows).")
            }
            if ($lotusInfo.circleSnippets -ne [int]$cfg.thresholds.expectedCircles) {
                $errors.Add("Lotus APK circles=$($lotusInfo.circleSnippets), expected $($cfg.thresholds.expectedCircles).")
            }
        }

        $puzCsvs = @($zip.Entries | Where-Object { $_.FullName -like 'assets/flutter_assets/assets/puzzles/*.csv' })
        $lotusInfo.puzzleCsvCount = $puzCsvs.Count
        if ($lotusInfo.puzzleCsvCount -lt 24) {
            $errors.Add("Lotus APK puzzle CSV count=$($lotusInfo.puzzleCsvCount) < 24.")
        }

        $locText = Read-ZipEntryAutoDecompressText -Zip $zip -EntryPath 'assets/flutter_assets/assets/localizations/ar.json'
        $opText = Read-ZipEntryAutoDecompressText -Zip $zip -EntryPath 'assets/flutter_assets/assets/databases/opening_name_translations/ar.json'
        $egText = Read-ZipEntryAutoDecompressText -Zip $zip -EntryPath 'assets/flutter_assets/assets/endgames/translations/ar.json'
        if ($locText) { $lotusInfo.locArKeys = (@(($locText | ConvertFrom-Json) | Get-Member -MemberType NoteProperty)).Count }
        if ($opText) { $lotusInfo.openingArKeys = (@(($opText | ConvertFrom-Json) | Get-Member -MemberType NoteProperty)).Count }
        if ($egText) { $lotusInfo.endgameArKeys = (@(($egText | ConvertFrom-Json) | Get-Member -MemberType NoteProperty)).Count }

        if ($lotusInfo.locArKeys -lt [int]$cfg.thresholds.minArabicUiKeys) {
            $errors.Add("Lotus APK localizations/ar.json keys=$($lotusInfo.locArKeys) < $($cfg.thresholds.minArabicUiKeys).")
        }
        if ($lotusInfo.openingArKeys -lt [int]$cfg.thresholds.minArabicOpeningNames) {
            $errors.Add("Lotus APK opening_name_translations/ar.json keys=$($lotusInfo.openingArKeys) < $($cfg.thresholds.minArabicOpeningNames).")
        }
        if ($lotusInfo.endgameArKeys -lt [int]$cfg.thresholds.minArabicEndgameKeys) {
            $errors.Add("Lotus APK endgames/translations/ar.json keys=$($lotusInfo.endgameArKeys) < $($cfg.thresholds.minArabicEndgameKeys).")
        }
    } finally {
        $zip.Dispose()
    }
}

# 2. Validate shared/ contracts, ETL, and generated content
$sharedInfo = [ordered]@{
    contractsPresent = (Test-Path $contractsDir)
    etlPresent       = (Test-Path $etlDir)
    contentPresent   = (Test-Path $contentDir)
    openapiValid     = $false
    openapiRoutes    = @()
    contentFiles     = @()
}

$contractMdPath = Join-Path $contractsDir 'BACKEND_API_CONTRACT.md'
$openapiPath = Join-Path $contractsDir 'openapi.json'

if ($Mode -ne 'selftest') {
    if (-not (Test-Path $contractMdPath)) { $errors.Add("Missing '$contractMdPath'.") }
    if (-not (Test-Path $openapiPath)) { $errors.Add("Missing '$openapiPath'.") }
    if (-not $sharedInfo.etlPresent) { $errors.Add("Missing '$etlDir'.") }
    if (-not $sharedInfo.contentPresent) { $errors.Add("Missing '$contentDir'.") }
} else {
    if (-not $sharedInfo.contractsPresent -or -not $sharedInfo.contentPresent) {
        $warnings.Add('shared/ contracts or content not generated yet (expected in selftest before M1 finishes).')
    }
}

if (Test-Path $openapiPath) {
    try {
        $oa = Get-Content -Path $openapiPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $pathProps = @($oa.paths | Get-Member -MemberType NoteProperty | ForEach-Object { $_.Name })
        $sharedInfo.openapiRoutes = $pathProps
        $requiredRoutes = @(
            '/v1/health',
            '/v1/engine/analyze',
            '/v1/engine/game',
            '/v1/engine/playout',
            '/v1/engine/bot',
            '/v1/puzzles/query',
            '/v1/puzzles/daily',
            '/v1/openings/search',
            '/v1/syzygy/probe',
            '/v1/sync'
        )
        $missingRoutes = New-Object System.Collections.Generic.List[string]
        foreach ($r in $requiredRoutes) {
            if ($pathProps -notcontains $r) {
                $missingRoutes.Add($r)
            }
        }
        if ($missingRoutes.Count -gt 0) {
            $errors.Add("openapi.json missing required /v1 routes: $($missingRoutes -join ', ')")
        } else {
            $sharedInfo.openapiValid = $true
        }
    } catch {
        $errors.Add("Failed to parse openapi.json: $($_.Exception.Message)")
    }
}

if ($sharedInfo.contentPresent) {
    $cFiles = @(Get-ChildItem -Path $contentDir -Recurse -File)
    $sharedInfo.contentFiles = @($cFiles | ForEach-Object { $_.Name })
    if ($Mode -ne 'selftest' -and $cFiles.Count -eq 0) {
        $errors.Add("shared/content directory '$contentDir' is empty.")
    }

    # If structured JSON/gzip bundles exist in shared/content, validate counts & Arabic dicts
    $courseBundle = $cFiles | Where-Object { $_.Name -match 'course|curriculum' -and $_.Name -match '\.json(\.gz)?$' } | Select-Object -First 1
    if ($null -ne $courseBundle) {
        try {
            $cbText = Read-FileAutoDecompressText -Path $courseBundle.FullName
            $cbJson = $cbText | ConvertFrom-Json
            if ($cbJson.PSObject.Properties['chapters']) {
                $chCount = @($cbJson.chapters).Count
                if ($chCount -ne [int]$cfg.thresholds.expectedChapters) {
                    $errors.Add("shared/content course bundle chapters=$chCount, expected $($cfg.thresholds.expectedChapters).")
                }
            }
        } catch {
            $errors.Add("Failed to inspect course bundle '$($courseBundle.Name)': $($_.Exception.Message)")
        }
    }

    $endgameBundle = $cFiles | Where-Object { $_.Name -match 'endgame' -and $_.Name -notmatch 'translat|ar\.json' -and $_.Name -match '\.json(\.gz)?$' } | Select-Object -First 1
    if ($null -ne $endgameBundle) {
        try {
            $egText = Read-FileAutoDecompressText -Path $endgameBundle.FullName
            $egJson = $egText | ConvertFrom-Json
            $egItems = if ($egJson -is [System.Array]) { $egJson } elseif ($egJson.PSObject.Properties['items']) { @($egJson.items) } elseif ($egJson.PSObject.Properties['endgames']) { @($egJson.endgames) } else { @($egJson) }
            if ($egItems.Count -lt [int]$cfg.thresholds.minEndgames) {
                $errors.Add("shared/content endgames count=$($egItems.Count) < $($cfg.thresholds.minEndgames).")
            }
        } catch {
            $errors.Add("Failed to inspect endgames bundle '$($endgameBundle.Name)': $($_.Exception.Message)")
        }
    }

    $mgBundle = $cFiles | Where-Object { $_.Name -match 'master.*game|sample.*game' -and $_.Name -match '\.json(\.gz)?$' } | Select-Object -First 1
    if ($null -ne $mgBundle) {
        try {
            $mgText = Read-FileAutoDecompressText -Path $mgBundle.FullName
            $mgJson = $mgText | ConvertFrom-Json
            $mgItems = if ($mgJson -is [System.Array]) { $mgJson } elseif ($mgJson.PSObject.Properties['items']) { @($mgJson.items) } elseif ($mgJson.PSObject.Properties['games']) { @($mgJson.games) } else { @($mgJson) }
            if ($mgItems.Count -lt [int]$cfg.thresholds.minMasterGames) {
                $errors.Add("shared/content master games count=$($mgItems.Count) < $($cfg.thresholds.minMasterGames).")
            }
        } catch {
            $errors.Add("Failed to inspect master games bundle '$($mgBundle.Name)': $($_.Exception.Message)")
        }
    }
}

$status = 'PASS'
if ($errors.Count -gt 0) {
    $status = 'FAIL'
} elseif ($Mode -eq 'selftest' -and (-not $sharedInfo.contractsPresent -or -not $sharedInfo.contentPresent)) {
    $status = 'SELFTEST_BASELINE_OK'
}

$result = [ordered]@{
    script   = 'verify_shared_content.ps1'
    mode     = $Mode
    status   = $status
    lotusApk = $lotusInfo
    shared   = $sharedInfo
    warnings = $warnings.ToArray()
    errors   = $errors.ToArray()
}

$result | ConvertTo-Json -Depth 6
if ($errors.Count -gt 0) {
    exit 1
}
exit 0
