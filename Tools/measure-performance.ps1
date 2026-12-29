#Requires -Version 5.1
<#
.SYNOPSIS
    Misst Linting und Tests unter Windows PowerShell 5.1 und PowerShell 7.

.DESCRIPTION
    Werkzeug ausserhalb des Moduls. Erzeugt eine kleinteilige Zeitanalyse der
    Entwicklungspruefungen: Prozessstart je Engine, Modulimport,
    Manifestpruefung, PSScriptAnalyzer (gesamt und je Datei), Pester je
    Testdatei und je Testfall sowie den vollstaendigen Testlauf. Zusaetzlich
    wird das Kopieren des Modulordners gemessen, weil der Integrationstest
    diesen Schritt je Kindprozess ausfuehrt.

    Jede Testdatei laeuft in einem eigenen Prozess, damit die Einzelwerte
    isoliert bleiben. Der normale Test-Runner nutzt dagegen Pester
    'Run.Parallel' mit einem Runspace je Datei; die Summe der Einzeldateien
    ist deshalb nur als Vergleich brauchbar.

    Das Skript startet sich fuer jede Engine selbst neu (Kindmodus -Child) und
    schreibt je Engine eine JSON-Datei. Der Elternlauf fasst die Ergebnisse zu
    einer CSV zusammen (Spalten Engine, Phase, Bereich, Datei, Test, Sekunden,
    Ergebnis) und legt eine Zusammenfassung als JSON daneben.

    Die Messung ist fuer die Wiederholung gedacht; Hintergrund und Auswertung
    stehen im lokalen Messbericht unter Reports\ (nicht im Repository).

.PARAMETER Engine
    All (Standard), PS51 oder PS7.

.PARAMETER OutputDirectory
    Zielordner fuer CSV und JSON. Standard ist Reports\Performance-<Datum>.

.PARAMETER SkipPerFileAnalyzer
    Laesst die Analyse je Einzeldatei aus (spart etwa eine Minute je Engine).

.PARAMETER SkipCachedAnalyzer
    Laesst den zweiten, cachegestuetzten Lint-Lauf aus. Der kalte Lauf wird
    immer gemessen.

.PARAMETER SkipFullSuite
    Laesst den vollstaendigen Pester-Lauf aus.

.PARAMETER Child
    Intern: Kindmodus. Misst die eigene Engine und schreibt -ChildOutputJson.

.PARAMETER ChildOutputJson
    Intern: Zieldatei im Kindmodus.

.PARAMETER FileChild
    Intern: fuehrt genau eine Testdatei aus (-TestFilePath) und schreibt deren
    Ergebnisse nach -TestFileJson.

.EXAMPLE
    Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
    .\Tools\measure-performance.ps1

.EXAMPLE
    .\Tools\measure-performance.ps1 -Engine PS7 -SkipPerFileAnalyzer
#>
[CmdletBinding()]
param(
    [ValidateSet('All', 'PS51', 'PS7')]
    [string]$Engine = 'All',

    [string]$OutputDirectory,

    [switch]$SkipPerFileAnalyzer,

    [switch]$SkipCachedAnalyzer,

    [switch]$SkipFullSuite,

    [switch]$SkipPerFileTests,

    [switch]$Child,

    [string]$ChildOutputJson,

    [switch]$FileChild,

    [string]$TestFilePath,

    [string]$TestFileJson
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$manifestPath = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'
$analyzerSettings = Join-Path $repoRoot 'PSScriptAnalyzerSettings.psd1'

. (Join-Path $PSScriptRoot 'ToolEnvironment.ps1')
$pesterVersion = Get-ToolPesterVersion -ManifestPath $manifestPath
Initialize-ToolEnvironment -RepositoryRoot $repoRoot

function ConvertTo-SecondValue {
    param($Value)
    if ($null -eq $Value) { return 0 }
    return [Math]::Round(([TimeSpan]$Value).TotalSeconds, 3)
}

function Initialize-DesktopModulePath {
    # Wird der Prozess per Start-Process aus PowerShell 7 gestartet, erbt
    # Windows PowerShell 5.1 den PSModulePath von PowerShell 7 und laedt
    # inkompatible Core-Module. Auf die Vorgaben von Machine und Benutzer
    # zuruecksetzen.
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        $modulePaths = @(
            [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine')
            [Environment]::GetEnvironmentVariable('PSModulePath', 'User')
            Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WindowsPowerShell\Modules'
        ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        if ($modulePaths.Count -gt 0) {
            $env:PSModulePath = ($modulePaths -join ';')
        }
    }
}

function Get-PowerShellSourceFile {
    $extensions = @('*.ps1', '*.psm1', '*.psd1')
    $files = @()
    foreach ($extension in $extensions) {
        $files += Get-ChildItem -LiteralPath $repoRoot -Recurse -File -Filter $extension |
            Where-Object { $_.FullName -notmatch '[\\/](\.git|Deploy|Reports)[\\/]' }
    }
    return @($files | Sort-Object FullName -Unique)
}

function ConvertTo-MeasurementRecord {
    param(
        [string]$Phase,
        [string]$Area,
        [string]$File,
        [string]$Test,
        [double]$Seconds,
        [string]$Result,
        [string]$Message = ''
    )
    return [pscustomobject]@{
        Engine = $script:engineName
        Phase = $Phase
        Area = $Area
        File = $File
        Test = $Test
        Seconds = [Math]::Round($Seconds, 3)
        Result = $Result
        Message = $Message
    }
}

function Get-TestFailureMessage {
    param($Test)

    $resultText = [string]$Test.Result
    if ($resultText -in @('Passed', 'Skipped')) { return '' }

    $messages = New-Object System.Collections.Generic.List[string]
    foreach ($item in @($Test.ErrorRecord)) {
        if ($null -eq $item) { continue }
        $message = ''
        if ($item -is [System.Management.Automation.ErrorRecord] -and $null -ne $item.Exception) {
            $message = [string]$item.Exception.Message
        }
        elseif ($null -ne $item.PSObject.Properties['Exception'] -and $null -ne $item.Exception) {
            $message = [string]$item.Exception.Message
        }
        elseif ($null -ne $item.PSObject.Properties['Message']) {
            $message = [string]$item.Message
        }
        else {
            $message = [string]$item
        }
        if (-not [string]::IsNullOrWhiteSpace($message)) {
            $messages.Add($message.Trim())
        }
    }

    if ($messages.Count -eq 0 -and $null -ne $Test.PSObject.Properties['Reason'] -and -not [string]::IsNullOrWhiteSpace([string]$Test.Reason)) {
        $messages.Add(([string]$Test.Reason).Trim())
    }

    $text = ($messages -join ' | ') -replace '\s+', ' '
    $text = $text.Trim()
    if ($text.Length -gt 2000) {
        $text = $text.Substring(0, 2000) + '...'
    }
    return $text
}

function Get-TestResultRecord {
    param(
        [string]$Phase,
        [string]$File,
        $Test
    )
    $describe = if ($Test.Block) { $Test.Block.Name } else { '' }
    $failureMessage = Get-TestFailureMessage -Test $Test
    return ConvertTo-MeasurementRecord -Phase $Phase -Area 'test' -File $File `
        -Test ('{0} > {1}' -f $describe, $Test.Name) `
        -Seconds ([TimeSpan]$Test.Duration).TotalSeconds -Result ([string]$Test.Result) -Message $failureMessage
}

function Invoke-FileChild {
    Initialize-DesktopModulePath
    $script:engineName = if ($PSVersionTable.PSVersion.Major -eq 5) { 'PS51' } else { 'PS7' }

    Import-Module Pester -RequiredVersion $pesterVersion -ErrorAction Stop
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $result = Invoke-Pester -Path $TestFilePath -PassThru -Output None
    $watch.Stop()

    $records = New-Object System.Collections.Generic.List[object]
    $status = 'ok'
    if ($result.FailedCount -gt 0) { $status = ('{0} fehlgeschlagen' -f $result.FailedCount) }
    $records.Add((ConvertTo-MeasurementRecord -Phase 'pester-file' -Area 'test' -File (Split-Path -Leaf $TestFilePath) `
                -Test ('{0} Tests' -f $result.TotalCount) -Seconds $watch.Elapsed.TotalSeconds -Result $status))
    foreach ($test in @($result.Tests)) {
        $records.Add((Get-TestResultRecord -Phase 'pester-test' -File (Split-Path -Leaf $TestFilePath) -Test $test))
    }

    [pscustomobject]@{
        File = $TestFilePath
        Records = $records.ToArray()
    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $TestFileJson -Encoding UTF8
}

function Invoke-ChildMeasurement {
    param([string]$JsonPath)

    $script:engineName = if ($PSVersionTable.PSVersion.Major -eq 5) { 'PS51' } else { 'PS7' }
    $records = New-Object System.Collections.Generic.List[object]

    $records.Add((ConvertTo-MeasurementRecord -Phase 'engine' -Area 'version' -File $null -Test $PSVersionTable.PSVersion.ToString() -Seconds 0 -Result 'info'))

    # Modulimport (kalt in diesem Prozess).
    $importWatch = [System.Diagnostics.Stopwatch]::StartNew()
    Import-Module $manifestPath -Force
    $importWatch.Stop()
    $records.Add((ConvertTo-MeasurementRecord -Phase 'import' -Area 'module' -File $manifestPath -Test 'Import-Module -Force' -Seconds $importWatch.Elapsed.TotalSeconds -Result 'ok'))

    # Manifestpruefung.
    $manifestWatch = [System.Diagnostics.Stopwatch]::StartNew()
    $manifestInfo = Test-ModuleManifest -Path $manifestPath
    $manifestWatch.Stop()
    $records.Add((ConvertTo-MeasurementRecord -Phase 'manifest' -Area 'module' -File $manifestPath -Test ('Version ' + $manifestInfo.Version) -Seconds $manifestWatch.Elapsed.TotalSeconds -Result 'ok'))

    # PSScriptAnalyzer ueber das gesamte Repository. Fehlt das Modul in einer
    # Engine, wird der Schritt als uebersprungen erfasst, damit die Messung
    # vollstaendig bleibt.
    $analyzerAvailable = $null -ne (Get-Command Invoke-ScriptAnalyzer -ErrorAction SilentlyContinue)
    if ($analyzerAvailable) {
        $lintScript = Join-Path $repoRoot 'Tools\Invoke-Lint.ps1'

        # Kalter Lauf: Cache ignorieren, damit die Messung die vollstaendige
        # Analyse zeigt.
        $analyzerTotalWatch = [System.Diagnostics.Stopwatch]::StartNew()
        $analyzerFindings = @(& $lintScript -Path $repoRoot -Settings $analyzerSettings -PassThru -NoCache)
        $analyzerTotalWatch.Stop()
        $records.Add((ConvertTo-MeasurementRecord -Phase 'analyzer-total' -Area 'lint' -File $repoRoot -Test ('Befunde: ' + $analyzerFindings.Count) -Seconds $analyzerTotalWatch.Elapsed.TotalSeconds -Result 'ok'))

        if (-not $SkipCachedAnalyzer) {
            # Warmer Lauf: derselbe Prozess, Cache aus dem kalten Lauf.
            $analyzerCachedWatch = [System.Diagnostics.Stopwatch]::StartNew()
            $cachedFindings = @(& $lintScript -Path $repoRoot -Settings $analyzerSettings -PassThru)
            $analyzerCachedWatch.Stop()
            $records.Add((ConvertTo-MeasurementRecord -Phase 'analyzer-cached' -Area 'lint' -File $repoRoot -Test ('Befunde: ' + $cachedFindings.Count) -Seconds $analyzerCachedWatch.Elapsed.TotalSeconds -Result 'ok'))
        }
    }
    else {
        $records.Add((ConvertTo-MeasurementRecord -Phase 'analyzer-total' -Area 'lint' -File $repoRoot -Test 'PSScriptAnalyzer nicht installiert' -Seconds 0 -Result 'uebersprungen'))
    }

    if ($analyzerAvailable -and -not $SkipPerFileAnalyzer) {
        foreach ($file in Get-PowerShellSourceFile) {
            $relative = $file.FullName.Substring($repoRoot.Length).TrimStart('\', '/')
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                $findings = @(Invoke-ScriptAnalyzer -Path $file.FullName -Settings $analyzerSettings)
                $result = 'ok'
                if ($findings.Count -gt 0) { $result = ('Befunde: ' + $findings.Count) }
            }
            catch {
                $result = 'Fehler'
            }
            $watch.Stop()
            $records.Add((ConvertTo-MeasurementRecord -Phase 'analyzer-file' -Area 'lint' -File $relative -Test $null -Seconds $watch.Elapsed.TotalSeconds -Result $result))
        }
    }

    # Kopieren des Modulordners (der Integrationstest macht das je Kindprozess).
    $copySeconds = @()
    for ($run = 1; $run -le 3; $run++) {
        $copyTarget = Join-Path ([IO.Path]::GetTempPath()) ('wmint_perf_' + [guid]::NewGuid().ToString('N'))
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        Copy-Item -LiteralPath (Join-Path $repoRoot 'WinMaintenance') -Destination $copyTarget -Recurse -Force
        $watch.Stop()
        $copySeconds += $watch.Elapsed.TotalSeconds
        Remove-Item -LiteralPath $copyTarget -Recurse -Force -ErrorAction SilentlyContinue
    }
    $moduleFiles = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'WinMaintenance') -Recurse -File)
    $moduleBytes = ($moduleFiles | Measure-Object -Property Length -Sum).Sum
    $records.Add((ConvertTo-MeasurementRecord -Phase 'copy-module' -Area 'integration' -File 'WinMaintenance' -Test ('{0} Dateien, {1:N0} KiB, Mittel aus 3 Laeufen' -f $moduleFiles.Count, ($moduleBytes / 1KB)) -Seconds (($copySeconds | Measure-Object -Average).Average) -Result 'ok'))

    # Pester je Testdatei in einem eigenen Prozess (isolierte Messung).
    $engineSource = (Get-Process -Id $PID).Path
    $testFiles = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'Tests') -File -Filter '*.Tests.ps1' | Sort-Object Name)
    foreach ($file in $testFiles) {
        if ($SkipPerFileTests) { break }
        $fileJson = Join-Path ([IO.Path]::GetTempPath()) ('wmint_perf_file_' + [guid]::NewGuid().ToString('N') + '.json')
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            & $engineSource -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath `
                -FileChild -TestFilePath $file.FullName -TestFileJson $fileJson | Out-Null
            $watch.Stop()
            if (Test-Path -LiteralPath $fileJson) {
                $payload = Get-Content -LiteralPath $fileJson -Raw | ConvertFrom-Json
                foreach ($record in @($payload.Records)) { $records.Add($record) }
            }
            else {
                $records.Add((ConvertTo-MeasurementRecord -Phase 'pester-file' -Area 'test' -File $file.Name -Test 'kein Ergebnis' -Seconds $watch.Elapsed.TotalSeconds -Result 'Fehler'))
            }
        }
        catch {
            $watch.Stop()
            $records.Add((ConvertTo-MeasurementRecord -Phase 'pester-file' -Area 'test' -File $file.Name -Test $_.Exception.Message -Seconds $watch.Elapsed.TotalSeconds -Result 'Fehler'))
        }
        finally {
            Remove-Item -LiteralPath $fileJson -Force -ErrorAction SilentlyContinue
        }

        Write-Host ("  {0}: {1:N1} s" -f $file.Name, $watch.Elapsed.TotalSeconds)
    }

    # Vollstaendiger Lauf als Gegenprobe zur Summe der Einzeldateien.
    if (-not $SkipFullSuite) {
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        Import-Module Pester -RequiredVersion $pesterVersion -ErrorAction Stop
        $full = Invoke-Pester -Path (Join-Path $repoRoot 'Tests') -PassThru -Output None
        $watch.Stop()
        $status = ('{0} bestanden, {1} fehlgeschlagen' -f $full.PassedCount, $full.FailedCount)
        $records.Add((ConvertTo-MeasurementRecord -Phase 'pester-full' -Area 'test' -File 'Tests' -Test ('{0} Tests' -f $full.TotalCount) -Seconds $watch.Elapsed.TotalSeconds -Result $status))
        foreach ($test in @($full.Tests)) {
            $records.Add((Get-TestResultRecord -Phase 'pester-full-test' -File 'Tests' -Test $test))
        }
    }

    $payload = [pscustomobject]@{
        Engine = $script:engineName
        Version = $PSVersionTable.PSVersion.ToString()
        StartedAt = (Get-Date).ToString('o')
        FinishedAt = (Get-Date).ToString('o')
        Records = $records.ToArray()
    }
    $payload | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $JsonPath -Encoding UTF8
}

if ($FileChild) {
    Initialize-DesktopModulePath
    if ([string]::IsNullOrWhiteSpace($TestFilePath) -or [string]::IsNullOrWhiteSpace($TestFileJson)) {
        throw 'TestFilePath und TestFileJson sind im Dateimodus erforderlich.'
    }
    Invoke-FileChild
    Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
    return
}

if ($Child) {
    if ([string]::IsNullOrWhiteSpace($ChildOutputJson)) { throw 'ChildOutputJson fehlt.' }
    Invoke-ChildMeasurement -JsonPath $ChildOutputJson
    Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
    return
}

if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $repoRoot ('Reports\Performance-' + (Get-Date -Format 'yyyy-MM-dd'))
}
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null

$engines = @()
if ($Engine -in @('All', 'PS51')) {
    $engines += [pscustomobject]@{
        Name = 'PS51'
        Source = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        Args = @('-NoProfile', '-ExecutionPolicy', 'Bypass')
    }
}
if ($Engine -in @('All', 'PS7')) {
    $pwshCommand = Get-Command pwsh -ErrorAction SilentlyContinue
    if ($null -eq $pwshCommand) { throw 'pwsh (PowerShell 7) wurde nicht gefunden.' }
    $engines += [pscustomobject]@{
        Name = 'PS7'
        Source = $pwshCommand.Source
        Args = @('-NoProfile', '-ExecutionPolicy', 'Bypass')
    }
}

$allRecords = @()
$engineSummaries = @()
$invariant = [Globalization.CultureInfo]::InvariantCulture

foreach ($engineInfo in $engines) {
    Write-Host ("=== {0} ({1}) ===" -f $engineInfo.Name, $engineInfo.Source)

    # Reine Startzeit der Engine (drei Laeufe).
    $startupSeconds = @()
    for ($run = 1; $run -le 3; $run++) {
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        & $engineInfo.Source @($engineInfo.Args + @('-Command', 'exit')) | Out-Null
        $watch.Stop()
        $startupSeconds += $watch.Elapsed.TotalSeconds
    }
    $startupAverage = ($startupSeconds | Measure-Object -Average).Average

    $jsonPath = Join-Path $OutputDirectory ('performance-{0}.json' -f $engineInfo.Name)
    $childArguments = @(
        $engineInfo.Args
        @('-File', $PSCommandPath, '-Child', '-ChildOutputJson', $jsonPath)
    )
    if ($SkipPerFileAnalyzer) { $childArguments += '-SkipPerFileAnalyzer' }
    if ($SkipCachedAnalyzer) { $childArguments += '-SkipCachedAnalyzer' }
    if ($SkipFullSuite) { $childArguments += '-SkipFullSuite' }
    if ($SkipPerFileTests) { $childArguments += '-SkipPerFileTests' }

    $childWatch = [System.Diagnostics.Stopwatch]::StartNew()
    & $engineInfo.Source $childArguments
    $childWatch.Stop()

    if (-not (Test-Path -LiteralPath $jsonPath)) {
        throw ("Kindlauf {0} hat keine Ergebnisdatei erzeugt." -f $engineInfo.Name)
    }
    $childPayload = Get-Content -LiteralPath $jsonPath -Raw | ConvertFrom-Json
    $allRecords += @($childPayload.Records)

    $engineSummaries += [pscustomobject]@{
        Engine = $engineInfo.Name
        Version = $childPayload.Version
        StartupAverage = [Math]::Round($startupAverage, 3)
        WallSeconds = [Math]::Round($childWatch.Elapsed.TotalSeconds, 3)
    }

    $allRecords += [pscustomobject]@{
        Engine = $engineInfo.Name
        Phase = 'engine-startup'
        Area = 'engine'
        File = $engineInfo.Source
        Test = 'Mittel aus 3 Aufrufen (-Command exit)'
        Seconds = [Math]::Round($startupAverage, 3)
        Result = 'ok'
    }

    Write-Host ("  Wandzeit: {0:N1} s" -f $childWatch.Elapsed.TotalSeconds)
}

$stamp = Get-Date -Format 'yyyy-MM-dd'
$csvPath = Join-Path $OutputDirectory ('Performance-Messung-{0}.csv' -f $stamp)
$jsonSummaryPath = Join-Path $OutputDirectory ('Performance-Zusammenfassung-{0}.json' -f $stamp)

# Sekunden mit Punkt als Dezimaltrennzeichen exportieren, damit die CSV
# unabhaengig von der Systemkultur eindeutig bleibt.
$exportRows = foreach ($record in $allRecords) {
    [pscustomobject]@{
        Engine = $record.Engine
        Phase = $record.Phase
        Area = $record.Area
        File = $record.File
        Test = $record.Test
        Seconds = ([double]$record.Seconds).ToString('0.000', $invariant)
        Result = $record.Result
        Message = [string]$record.Message
    }
}
$csvParameters = @{
    LiteralPath = $csvPath
    Encoding = 'UTF8'
    Delimiter = ','
}
if ($PSVersionTable.PSVersion.Major -lt 6) {
    # Windows PowerShell 5.1 schreibt sonst eine #TYPE-Zeile.
    $csvParameters.NoTypeInformation = $true
}
$exportRows |
    Sort-Object Engine, Phase, File, Test |
    Export-Csv @csvParameters

[pscustomobject]@{
    GeneratedAt = (Get-Date).ToString('o')
    RepoRoot = $repoRoot
    Engines = $engineSummaries
    Csv = $csvPath
} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $jsonSummaryPath -Encoding UTF8

Write-Host ''
Write-Host ("CSV:  {0}" -f $csvPath)
Write-Host ("JSON: {0}" -f $jsonSummaryPath)
Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
