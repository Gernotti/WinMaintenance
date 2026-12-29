#Requires -Version 5.1
<#
.SYNOPSIS
    Fuehrt den wiederkehrenden Performance-Benchmark fuer Tests, Linting und Deploy aus.

.DESCRIPTION
    Werkzeug ausserhalb des Moduls. Sammelt Messwerte ueber die vorhandenen
    Werkzeuge Tools\measure-performance.ps1 und Tools\Invoke-TestsParallel.ps1,
    prueft Manifest und Deploy-Mechanismus, fuehrt die automatisierten
    Sicherheitschecks des Test-, Lint- und Deploy-Pfads aus und legt Rohdaten
    sowie eine Zusammenfassung unter Reports\Performance-<Datum>\ ab.

    Der Aufruf veraendert keine Produktivdateien. Optimierungen werden auf
    Grundlage der Ergebnisse im aufrufenden /test-benchmark-Ablauf geprueft und
    nur bei erhaltenem Qualitaetsstand umgesetzt.

.PARAMETER Mode
    Standard (ohne Einzeldatei-Analyse und ohne getrennte Serien-Suite),
    Vollstaendig (zusaetzlich Einzeldatei-Analyse, Pester je Datei und
    Serien-Suite) oder NurAnalyse (Messumfang wie Standard; der Befehl
    /test-benchmark setzt dann keine Produktivcode-Optimierungen um).

.PARAMETER OutputDirectory
    Zielordner fuer Rohdaten und CSV/JSON. Standard ist
    Reports\Performance-<Datum>.

.EXAMPLE
    Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
    .\Tools\Invoke-TestBenchmark.ps1 -Mode Standard

.OUTPUTS
    Exit-Code 0, wenn alle Qualitaetsgates bestanden wurden, sonst 1.
#>
[CmdletBinding()]
param(
    [ValidateSet('Standard', 'Vollstaendig', 'NurAnalyse')]
    [string]$Mode = 'Standard',

    [string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$manifestPath = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'
$measureScript = Join-Path $PSScriptRoot 'measure-performance.ps1'
$testsScript = Join-Path $PSScriptRoot 'Invoke-TestsParallel.ps1'
$buildScript = Join-Path $repoRoot 'Build\Build-Deploy.ps1'
$deployRoot = Join-Path $repoRoot 'Deploy'

. (Join-Path $PSScriptRoot 'ToolEnvironment.ps1')
$pesterVersion = [string](Get-ToolPesterVersion -ManifestPath $manifestPath)
Initialize-ToolEnvironment -RepositoryRoot $repoRoot

$dateStamp = Get-Date -Format 'yyyy-MM-dd'
$dateDisplay = Get-Date -Format 'dd.MM.yyyy'
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $repoRoot ('Reports\Performance-' + $dateStamp)
}
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$invariant = [Globalization.CultureInfo]::InvariantCulture
$ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$pwshCommand = Get-Command pwsh -ErrorAction SilentlyContinue
$pwsh = if ($null -ne $pwshCommand) { $pwshCommand.Source } else { $null }
if ($null -eq $pwsh) {
    throw 'pwsh (PowerShell 7) wurde nicht gefunden.'
}

$measureLog = Join-Path $OutputDirectory 'measure-performance-Ausgabe.txt'
$testsLog = Join-Path $OutputDirectory 'Invoke-TestsParallel-Ausgabe.txt'
$deployLog = Join-Path $OutputDirectory 'Build-Deploy-Check-Ausgabe.txt'
$securityLog = Join-Path $OutputDirectory 'Sicherheitspruefung-Ausgabe.txt'
$csvPath = Join-Path $OutputDirectory ('Performance-Messung-{0}.csv' -f $dateStamp)
$summaryPath = Join-Path $OutputDirectory ('Benchmark-Zusammenfassung-{0}.json' -f $dateStamp)

function Format-Argument {
    param([string]$Value)
    if ($Value -match '[\s"]') {
        return '"' + ($Value -replace '"', '\"') + '"'
    }
    return $Value
}

function Invoke-LoggedProcess {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [string[]]$ArgumentList = @(),

        [Parameter(Mandatory = $true)]
        [string]$LogPath
    )

    $quotedArguments = @($ArgumentList | ForEach-Object { Format-Argument -Value ([string]$_) })
    $outPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bench_out_' + [guid]::NewGuid().ToString('N') + '.txt')
    $errPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bench_err_' + [guid]::NewGuid().ToString('N') + '.txt')
    try {
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $process = Start-Process -FilePath $FilePath -ArgumentList $quotedArguments -WorkingDirectory $repoRoot `
            -WindowStyle Hidden -Wait -PassThru -RedirectStandardOutput $outPath -RedirectStandardError $errPath
        $watch.Stop()

        $text = ''
        if (Test-Path -LiteralPath $outPath) {
            $text += [IO.File]::ReadAllText($outPath, [Text.Encoding]::UTF8)
        }
        if (Test-Path -LiteralPath $errPath) {
            $errorText = [IO.File]::ReadAllText($errPath, [Text.Encoding]::UTF8)
            if (-not [string]::IsNullOrWhiteSpace($errorText)) {
                if ($text.Length -gt 0 -and -not $text.EndsWith("`n")) { $text += "`r`n" }
                $text += $errorText
            }
        }
        [IO.File]::WriteAllText($LogPath, $text, $utf8NoBom)

        return [pscustomobject]@{
            ExitCode = [int]$process.ExitCode
            Seconds = [Math]::Round($watch.Elapsed.TotalSeconds, 3)
            Output = $text
        }
    }
    finally {
        Remove-Item -LiteralPath $outPath, $errPath -Force -ErrorAction SilentlyContinue
    }
}

function Get-CommandOutput {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [string[]]$ArgumentList = @()
    )

    $tempLog = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bench_query_' + [guid]::NewGuid().ToString('N') + '.txt')
    try {
        $result = Invoke-LoggedProcess -FilePath $FilePath -ArgumentList $ArgumentList -LogPath $tempLog
        if ($result.ExitCode -ne 0) {
            return ''
        }
        return $result.Output.Trim()
    }
    finally {
        Remove-Item -LiteralPath $tempLog -Force -ErrorAction SilentlyContinue
    }
}

function ConvertTo-SecondsText {
    param([double]$Seconds)
    return ([Math]::Round($Seconds, 3)).ToString('0.000', $invariant)
}

function Format-BenchmarkRecord {
    param(
        [string]$Engine,
        [string]$Phase,
        [string]$Area,
        [string]$File,
        [string]$Test,
        [double]$Seconds,
        [string]$Result,
        [string]$Message = ''
    )
    return [pscustomobject]@{
        Engine = $Engine
        Phase = $Phase
        Area = $Area
        File = $File
        Test = $Test
        Seconds = ConvertTo-SecondsText -Seconds $Seconds
        Result = $Result
        Message = $Message
    }
}

function Test-SensitiveRepositoryPath {
    param([string]$Path)
    $segments = @($Path -split '[\\/]' | Where-Object { -not [string]::IsNullOrEmpty($_) })
    if ($segments.Count -eq 0) { return $false }
    foreach ($segment in $segments) {
        if ($segment -ieq '.secrets' -or $segment -ieq 'opencode.json') {
            return $true
        }
        if ($segment -match '^WinMaintenance\.secrets(\.staging)?$') {
            return $true
        }
    }
    $leaf = $segments[$segments.Count - 1]
    if ($leaf -like '*.credential' -or $leaf -like '*.secret') {
        return $true
    }
    return $false
}

function Get-StreamSha256 {
    param([IO.Stream]$Stream)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($Stream))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
}

$securityChecks = New-Object System.Collections.Generic.List[object]
$securityLogLines = New-Object System.Collections.Generic.List[string]
$script:securityFailures = 0

function Add-SecurityCheck {
    param(
        [string]$Id,
        [string]$Category,
        [string]$Name,
        [bool]$Passed,
        [string]$Detail,
        [string]$Risk = ''
    )
    $status = if ($Passed) { 'bestanden' } else { 'fehlgeschlagen' }
    if (-not $Passed) { $script:securityFailures++ }
    $item = [pscustomobject]@{
        Id = $Id
        Category = $Category
        Name = $Name
        Status = $status
        Passed = $Passed
        Detail = $Detail
        Risk = $Risk
    }
    $securityChecks.Add($item)
    $line = '[{0}] {1} {2} - {3}: {4}' -f $status, $Id, $Category, $Name, $Detail
    $securityLogLines.Add($line)
    Write-Host ('  ' + $line)
}

$moduleData = Import-PowerShellDataFile -LiteralPath $manifestPath
$moduleVersion = [string]$moduleData.ModuleVersion

$gitCommit = ''
$gitStatusCount = 0
try {
    $gitCommit = [string](& git -C $repoRoot rev-parse --short HEAD 2>$null)
    $gitStatusCount = @(& git -C $repoRoot status --porcelain 2>$null).Count
}
catch {
    Write-Verbose "Git-Stand nicht ermittelbar: $($_.Exception.Message)"
}

$windowsVersion = [Environment]::OSVersion.Version.ToString()
try {
    $osData = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
    $major = if ($null -ne $osData.PSObject.Properties['CurrentMajorVersionNumber']) { $osData.CurrentMajorVersionNumber } else { 10 }
    $minor = if ($null -ne $osData.PSObject.Properties['CurrentMinorVersionNumber']) { $osData.CurrentMinorVersionNumber } else { 0 }
    $ubl = if ($null -ne $osData.PSObject.Properties['UBR']) { $osData.UBR } else { 0 }
    $windowsVersion = '{0}.{1}.{2}.{3}' -f $major, $minor, $osData.CurrentBuildNumber, $ubl
}
catch {
    Write-Verbose "Windows-Version aus Registry nicht lesbar: $($_.Exception.Message)"
}

$engineVersion51 = Get-CommandOutput -FilePath $ps51 -ArgumentList @('-NoProfile', '-Command', '$PSVersionTable.PSVersion.ToString()')
$engineVersion7 = Get-CommandOutput -FilePath $pwsh -ArgumentList @('-NoProfile', '-Command', '$PSVersionTable.PSVersion.ToString()')
$analyzerVersion51 = Get-CommandOutput -FilePath $ps51 -ArgumentList @('-NoProfile', '-Command', '$m = Get-Module -ListAvailable PSScriptAnalyzer | Sort-Object Version -Descending | Select-Object -First 1; if ($m) { $m.Version.ToString() } else { "nicht installiert" }')
$analyzerVersion7 = Get-CommandOutput -FilePath $pwsh -ArgumentList @('-NoProfile', '-Command', '$m = Get-Module -ListAvailable PSScriptAnalyzer | Sort-Object Version -Descending | Select-Object -First 1; if ($m) { $m.Version.ToString() } else { "nicht installiert" }')

$moduleFiles = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'WinMaintenance') -Recurse -File)
$moduleKiB = 0.0
if ($moduleFiles.Count -gt 0) {
    $moduleKiB = [Math]::Round((($moduleFiles | Measure-Object -Property Length -Sum).Sum / 1KB), 0)
}
$powerShellFiles = @(Get-ChildItem -LiteralPath $repoRoot -Recurse -File | Where-Object {
        $_.Extension -in @('.ps1', '.psm1', '.psd1') -and
        $_.FullName -notmatch '[\\/](\.git|Deploy|Reports)[\\/]'
    })
$testFiles = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'Tests') -File -Filter '*.Tests.ps1')

$existingReports = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'Reports') -File -Filter 'Performance_*.md' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ne ('Performance_{0}.md' -f $dateStamp) } |
        Sort-Object Name -Descending)
$previousReport = if ($existingReports.Count -gt 0) { $existingReports[0].Name } else { '' }

Write-Host ('=== Test-Benchmark {0} ({1}) ===' -f $dateStamp, $Mode)
Write-Host ('WinMaintenance {0}, Commit {1}, Engines PS {2} / PS {3}' -f $moduleVersion, $gitCommit, $engineVersion51, $engineVersion7)

# 1. measure-performance (Linting, Manifest, Import, Modulkopie, optional Einzeldateien)
Write-Host 'Phase 1: measure-performance.ps1 ...'
$measureArguments = @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $measureScript,
    '-OutputDirectory', $OutputDirectory
)
if ($Mode -ne 'Vollstaendig') {
    $measureArguments += '-SkipPerFileTests'
    $measureArguments += '-SkipFullSuite'
    $measureArguments += '-SkipPerFileAnalyzer'
}
$measureResult = Invoke-LoggedProcess -FilePath $ps51 -ArgumentList $measureArguments -LogPath $measureLog

$measureRows = @()
if (Test-Path -LiteralPath $csvPath) {
    $measureRows = @(Import-Csv -LiteralPath $csvPath)
}
if ($measureResult.ExitCode -ne 0 -or $measureRows.Count -eq 0) {
    Write-Host ('  measure-performance fehlgeschlagen (Exit-Code {0}).' -f $measureResult.ExitCode)
}

# 2. Vollstaendige Pester-Suite parallel in beiden Engines
Write-Host 'Phase 2: Invoke-TestsParallel.ps1 -Engine All -Throttle 6 ...'
$testsArguments = @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $testsScript,
    '-Engine', 'All', '-Throttle', '6'
)
$testsResult = Invoke-LoggedProcess -FilePath $ps51 -ArgumentList $testsArguments -LogPath $testsLog

$suiteRecords = New-Object System.Collections.Generic.List[object]
$suiteSummaries = @{}
$currentEngine = ''
foreach ($line in @($testsResult.Output -split '\r?\n')) {
    if ($line -match '^=== PowerShell 5\.1 ===') { $currentEngine = 'PS51'; continue }
    if ($line -match '^=== PowerShell 7 ===') { $currentEngine = 'PS7'; continue }
    if ($line -match '^Gesamt:\s*(\d+)\s+Tests,\s*(\d+)\s+bestanden,\s*(\d+)\s+fehlgeschlagen') {
        if ($currentEngine) {
            $total = [int]$Matches[1]
            $passed = [int]$Matches[2]
            $failed = [int]$Matches[3]
            $suiteSummaries[$currentEngine] = [pscustomobject]@{
                Total = $total
                Passed = $passed
                Failed = $failed
                WallSeconds = 0.0
            }
        }
        continue
    }
    if ($line -match '^Wandzeit:\s*([0-9]+(?:[.,][0-9]+)?)\s+s') {
        $wall = [double]::Parse(($Matches[1] -replace ',', '.'), $invariant)
        if ($currentEngine -and $suiteSummaries.ContainsKey($currentEngine)) {
            $suiteSummaries[$currentEngine].WallSeconds = $wall
            $s = $suiteSummaries[$currentEngine]
            $status = if ($s.Failed -eq 0) { 'ok' } else { 'fehlgeschlagen' }
            $suiteRecords.Add((Format-BenchmarkRecord -Engine $currentEngine -Phase 'pester-parallel' -Area 'suite' `
                        -File 'Tests' -Test ('{0} Tests, {1} bestanden, {2} fehlgeschlagen' -f $s.Total, $s.Passed, $s.Failed) `
                        -Seconds $wall -Result $status))
        }
        continue
    }
    if ($line -match '^\s+\[([^\]]+)\]\s+(\S+)\s+(\d+)\s+Tests\s+([0-9]+(?:[.,][0-9]+)?)\s+s\s*$') {
        if ($currentEngine) {
            $statusText = $Matches[1].Trim()
            $fileName = $Matches[2]
            $testCount = [int]$Matches[3]
            $seconds = [double]::Parse(($Matches[4] -replace ',', '.'), $invariant)
            $result = if ($statusText -eq 'ok') { 'ok' } else { $statusText }
            $suiteRecords.Add((Format-BenchmarkRecord -Engine $currentEngine -Phase 'pester-parallel-file' -Area 'test' `
                        -File $fileName -Test ('{0} Tests' -f $testCount) -Seconds $seconds -Result $result))
        }
    }
}

$suiteGate = ($testsResult.ExitCode -eq 0)
foreach ($requiredEngine in @('PS51', 'PS7')) {
    if (-not $suiteSummaries.ContainsKey($requiredEngine)) {
        $suiteGate = $false
    }
    elseif ($suiteSummaries[$requiredEngine].Failed -ne 0 -or $suiteSummaries[$requiredEngine].Total -le 0) {
        $suiteGate = $false
    }
}
$totalTests = 0
if ($suiteSummaries.ContainsKey('PS51')) {
    $totalTests = $suiteSummaries['PS51'].Total
}
elseif ($suiteSummaries.ContainsKey('PS7')) {
    $totalTests = $suiteSummaries['PS7'].Total
}

# 3. Manifestpruefung
Write-Host 'Phase 3: Manifestpruefung ...'
$manifestValid = $false
try {
    $manifestInfo = Test-ModuleManifest -Path $manifestPath -ErrorAction Stop
    $manifestValid = ([string]$manifestInfo.Version -eq $moduleVersion)
}
catch {
    Write-Host ('  Manifest ungueltig: {0}' -f $_.Exception.Message)
}

# 4. Deploy-Pruefung und Messung des Drift-Checks
Write-Host 'Phase 4: Deploy-Pruefung ...'
$buildArguments = @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $buildScript, '-Check'
)
$buildResult = Invoke-LoggedProcess -FilePath $ps51 -ArgumentList $buildArguments -LogPath $deployLog
$deployCheckPassed = ($buildResult.ExitCode -eq 0)

# 5. Sicherheitschecks (Deploy-Artefakte, Git, .gitignore, ZIP, PSScriptAnalyzer)
Write-Host 'Phase 5: Sicherheitschecks ...'

$trackedFiles = @()
$gitListOk = $false
try {
    $trackedFiles = @(& git -C $repoRoot ls-files 2>$null)
    $gitListOk = ($LASTEXITCODE -eq 0)
}
catch {
    $gitListOk = $false
}
$sensitiveTracked = @($trackedFiles | Where-Object { Test-SensitiveRepositoryPath -Path $_ })
$passedTracked = ($gitListOk -and $sensitiveTracked.Count -eq 0)
$detailTracked = if ($passedTracked) {
    'keine sensiblen Dateipfade unter git ls-files'
}
elseif (-not $gitListOk) {
    'git ls-files nicht ausfuehrbar'
}
else {
    'gefunden: ' + ($sensitiveTracked -join ', ')
}
Add-SecurityCheck -Id 'SEC-GIT-01' -Category 'Git' -Name 'Keine Secrets oder opencode.json in Git verfolgt' -Passed $passedTracked -Detail $detailTracked

$gitignoreLines = @()
if (Test-Path -LiteralPath (Join-Path $repoRoot '.gitignore')) {
    $gitignoreLines = @(Get-Content -LiteralPath (Join-Path $repoRoot '.gitignore') | ForEach-Object { $_.Trim() })
}
$ignorePassed = ($gitignoreLines -contains 'WinMaintenance.secrets') -and ($gitignoreLines -contains 'WinMaintenance.secrets.staging/') -and ($gitignoreLines -contains '.secrets/')
$ignoreDetail = if ($ignorePassed) { 'WinMaintenance.secrets, WinMaintenance.secrets.staging/ und .secrets/ sind ausgeschlossen' } else { 'erwartete Eintraege fehlen in .gitignore' }
Add-SecurityCheck -Id 'SEC-GIT-02' -Category 'Git' -Name '.gitignore schliesst Secrets-Datei, Staging und Altbestaende aus' -Passed $ignorePassed -Detail $ignoreDetail

$reportsTracked = @($trackedFiles | Where-Object { $_ -match '^Reports[\\/]' })
$reportsPassed = ($gitListOk -and $reportsTracked.Count -eq 0)
$reportsDetail = if ($reportsPassed) { 'Reports/ ist nicht in Git verfolgt' } else { 'verfolgte Report-Dateien: ' + ($reportsTracked -join ', ') }
Add-SecurityCheck -Id 'SEC-GIT-03' -Category 'Git' -Name 'Lokale Reports bleiben aus Git heraus' -Passed $reportsPassed -Detail $reportsDetail

$openCodeHistory = @()
$historyCommandOk = $true
try {
    $openCodeHistory = @(& git -C $repoRoot log --all --oneline -- opencode.json 2>$null)
}
catch {
    $historyCommandOk = $false
}
$historyPassed = ($historyCommandOk -and $openCodeHistory.Count -eq 0)
$historyDetail = if (-not $historyCommandOk) {
    'git log nicht ausfuehrbar'
}
elseif ($historyPassed) {
    'keine Commits mit opencode.json in den lokalen Refs'
}
else {
    'Commits gefunden: ' + ($openCodeHistory -join '; ')
}
Add-SecurityCheck -Id 'SEC-GIT-04' -Category 'Git' -Name 'opencode.json nicht in der Git-Historie' -Passed $historyPassed -Detail $historyDetail

$bundlePath = Join-Path $deployRoot 'WinMaintenance.ps1'
$zipPath = Join-Path $deployRoot ('WinMaintenance-{0}.zip' -f $moduleVersion)
$shaPath = Join-Path $deployRoot 'SHA256SUMS.txt'
$requiredDeployFiles = @(
    $bundlePath,
    $zipPath,
    $shaPath,
    (Join-Path $deployRoot 'README.md'),
    (Join-Path $deployRoot 'LICENSE-MIT'),
    (Join-Path $deployRoot 'LICENSE-APACHE')
)
$missingDeploy = @($requiredDeployFiles | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) })
$artifactsPassed = ($missingDeploy.Count -eq 0)
$artifactsDetail = if ($artifactsPassed) { 'Bundle, ZIP, Hashes, README und Lizenzen vorhanden' } else { 'fehlend: ' + ($missingDeploy -join ', ') }
Add-SecurityCheck -Id 'SEC-DEP-01' -Category 'Deploy' -Name 'Deploy-Artefakte der Version vollstaendig' -Passed $artifactsPassed -Detail $artifactsDetail

$shaPassed = $false
$shaDetail = 'SHA256SUMS.txt oder Bundle fehlt'
if ((Test-Path -LiteralPath $shaPath -PathType Leaf) -and (Test-Path -LiteralPath $bundlePath -PathType Leaf)) {
    $shaText = [IO.File]::ReadAllText($shaPath).Trim()
    $parts = @($shaText -split '\s+' | Where-Object { $_ -ne '' })
    $expectedHash = if ($parts.Count -gt 0) { $parts[0].ToLowerInvariant() } else { '' }
    $actualHash = (Get-FileHash -LiteralPath $bundlePath -Algorithm SHA256).Hash.ToLowerInvariant()
    $shaPassed = ($expectedHash.Length -eq 64 -and $expectedHash -eq $actualHash)
    $shaDetail = if ($shaPassed) { 'SHA256 des Bundles stimmt mit SHA256SUMS.txt ueberein' } else { 'Hash weicht ab' }
}
Add-SecurityCheck -Id 'SEC-DEP-02' -Category 'Deploy' -Name 'SHA256SUMS.txt passt zum Bundle' -Passed $shaPassed -Detail $shaDetail

$zipPassed = $false
$zipDetail = 'ZIP fehlt oder nicht lesbar'
$zipEntries = @()
if (Test-Path -LiteralPath $zipPath -PathType Leaf) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $archive = $null
    try {
        $archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
        $zipEntries = @($archive.Entries | Where-Object { -not $_.FullName.EndsWith('/') } | ForEach-Object { $_.FullName.Replace('\', '/') })
        $expectedZipEntries = @('WinMaintenance.ps1', 'README.md', 'LICENSE-MIT', 'LICENSE-APACHE', 'SHA256SUMS.txt')
        $sensitiveZipEntries = @($zipEntries | Where-Object { Test-SensitiveRepositoryPath -Path $_ })
        $missingZipEntries = @($expectedZipEntries | Where-Object { $zipEntries -notcontains $_ })
        $extraZipEntries = @($zipEntries | Where-Object { $expectedZipEntries -notcontains $_ })
        $zipPassed = ($sensitiveZipEntries.Count -eq 0 -and $missingZipEntries.Count -eq 0 -and $extraZipEntries.Count -eq 0)
        if ($zipPassed) {
            $zipDetail = 'ZIP enthaelt genau die fuenf erwarteten Dateien, keine Secrets oder Staging-Reste'
        }
        else {
            $zipDetail = 'sensibel: [{0}], fehlend: [{1}], zusaetzlich: [{2}]' -f ($sensitiveZipEntries -join ', '), ($missingZipEntries -join ', '), ($extraZipEntries -join ', ')
        }
    }
    catch {
        $zipDetail = 'ZIP nicht lesbar: ' + $_.Exception.Message
    }
    finally {
        if ($null -ne $archive) { $archive.Dispose() }
    }
}
Add-SecurityCheck -Id 'SEC-DEP-03' -Category 'Deploy' -Name 'ZIP-Inhalt bereinigt und vollstaendig' -Passed $zipPassed -Detail $zipDetail

$zipContentPassed = $false
$zipContentDetail = 'Vergleich der ZIP-Dateien nicht moeglich'
if ($zipEntries.Count -gt 0 -and (Test-Path -LiteralPath $bundlePath -PathType Leaf) -and (Test-Path -LiteralPath $shaPath -PathType Leaf)) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $archive = $null
    try {
        $archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
        $sameFiles = $true
        foreach ($name in @('WinMaintenance.ps1', 'SHA256SUMS.txt')) {
            $entry = $archive.Entries | Where-Object { $_.FullName.Replace('\', '/') -eq $name } | Select-Object -First 1
            $diskPath = Join-Path $deployRoot $name
            if ($null -eq $entry -or -not (Test-Path -LiteralPath $diskPath -PathType Leaf)) {
                $sameFiles = $false
                break
            }
            $stream = $entry.Open()
            try { $zipHash = Get-StreamSha256 -Stream $stream } finally { $stream.Dispose() }
            $diskHash = (Get-FileHash -LiteralPath $diskPath -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($zipHash -ne $diskHash) {
                $sameFiles = $false
                break
            }
        }
        $zipContentPassed = $sameFiles
        $zipContentDetail = if ($sameFiles) { 'ZIP-Bundle und SHA256SUMS.txt sind bytegleich zu Deploy/' } else { 'ZIP-Eintrag weicht von Deploy-Datei ab' }
    }
    catch {
        $zipContentDetail = 'Vergleich fehlgeschlagen: ' + $_.Exception.Message
    }
    finally {
        if ($null -ne $archive) { $archive.Dispose() }
    }
}
Add-SecurityCheck -Id 'SEC-DEP-04' -Category 'Deploy' -Name 'ZIP-Bundle und SHA256SUMS.txt bytegleich' -Passed $zipContentPassed -Detail $zipContentDetail

$deployIntegrityPassed = $deployCheckPassed
$deployIntegrityDetail = if ($deployCheckPassed) { 'Build-Deploy.ps1 -Check bestaetigt Quell- und Payload-Hash sowie eingebettetes Modul' } else { 'Drift-Check fehlgeschlagen (Exit-Code {0})' -f $buildResult.ExitCode }
Add-SecurityCheck -Id 'SEC-DEP-05' -Category 'Deploy' -Name 'Deploy-Bundle-Integritaet (Drift-Check)' -Passed $deployIntegrityPassed -Detail $deployIntegrityDetail

$lintCounts = @{}
foreach ($engine in @('PS51', 'PS7')) {
    $lintCounts[$engine] = -1
    $coldRow = $measureRows | Where-Object { $_.Engine -eq $engine -and $_.Phase -eq 'analyzer-total' } | Select-Object -First 1
    if ($null -ne $coldRow -and $coldRow.Test -match 'Befunde:\s*(\d+)') {
        $lintCounts[$engine] = [int]$Matches[1]
    }
}
$lintPassed = ($lintCounts['PS51'] -eq 0 -and $lintCounts['PS7'] -eq 0)
$lintDetail = 'PSScriptAnalyzer kalt: PS51={0} Befunde, PS7={1} Befunde' -f $lintCounts['PS51'], $lintCounts['PS7']
Add-SecurityCheck -Id 'SEC-LINT-01' -Category 'Lint' -Name 'PSScriptAnalyzer 0 Befunde in beiden Engines (inkl. Sicherheitsregeln)' -Passed $lintPassed -Detail $lintDetail

$securityGate = ($script:securityFailures -eq 0)
[IO.File]::WriteAllText($securityLog, (($securityLogLines -join "`r`n") + "`r`n"), $utf8NoBom)

# 6. Messdatensaetze zusammenfuehren
$allRecords = New-Object System.Collections.Generic.List[object]
foreach ($row in $measureRows) {
    $secondsText = [string]$row.Seconds
    $secondsValue = 0.0
    [void][double]::TryParse($secondsText, [Globalization.NumberStyles]::Float, $invariant, [ref]$secondsValue)
    $rowMessage = if ($null -ne $row.PSObject.Properties['Message']) { [string]$row.Message } else { '' }
    $allRecords.Add((Format-BenchmarkRecord -Engine ([string]$row.Engine) -Phase ([string]$row.Phase) -Area ([string]$row.Area) `
                -File ([string]$row.File) -Test ([string]$row.Test) -Seconds $secondsValue -Result ([string]$row.Result) -Message $rowMessage))
}
foreach ($record in $suiteRecords) { $allRecords.Add($record) }
$allRecords.Add((Format-BenchmarkRecord -Engine 'Deploy' -Phase 'deploy-check' -Area 'deploy' -File 'Build\Build-Deploy.ps1' `
            -Test 'Build-Deploy.ps1 -Check' -Seconds $buildResult.Seconds -Result $(if ($deployCheckPassed) { 'ok' } else { 'fehlgeschlagen' })))
foreach ($check in $securityChecks) {
    $allRecords.Add((Format-BenchmarkRecord -Engine 'Security' -Phase 'security-check' -Area $check.Category -File $check.Id `
                -Test $check.Name -Seconds 0 -Result $(if ($check.Passed) { 'ok' } else { 'fehlgeschlagen' })))
}
$allRecords | Sort-Object Engine, Phase, File, Test | Export-Csv -LiteralPath $csvPath -Encoding UTF8 -NoTypeInformation

$gates = [ordered]@{
    MeasureCompleted = ($measureResult.ExitCode -eq 0 -and $measureRows.Count -gt 0)
    LintCleanBothEngines = $lintPassed
    PesterSuiteBothEngines = $suiteGate
    ManifestValid = $manifestValid
    DeployDriftCheck = $deployCheckPassed
    DeployArtifacts = $artifactsPassed
    DeployZipClean = ($zipPassed -and $zipContentPassed -and $shaPassed)
    SecurityChecks = $securityGate
}
$allPassed = $true
foreach ($key in @($gates.Keys)) {
    if (-not $gates[$key]) { $allPassed = $false }
}

$ps7Display = $engineVersion7
$subtitle = 'Stand {0} · WinMaintenance {1} · {2} Tests in {3} Dateien · PowerShell 5.1 und {4}' -f $dateDisplay, $moduleVersion, $totalTests, $testFiles.Count, $ps7Display
$odsSubtitle = '{0} · WinMaintenance {1} · {2} Tests in {3} Dateien · {4} logische Prozessoren' -f $dateDisplay, $moduleVersion, $totalTests, $testFiles.Count, [Environment]::ProcessorCount
$reportMarkdown = 'Performance_{0}.md' -f $dateStamp
$reportOdt = 'Performance_{0}.odt' -f $dateStamp
$reportOds = 'Performance-{0}_Messung.ods' -f $dateStamp
$reportMarkdownPath = Join-Path (Join-Path $repoRoot 'Reports') $reportMarkdown

$commands = @(
    'Tools\Invoke-TestBenchmark.ps1 -Mode ' + $Mode
    'Tools\measure-performance.ps1 -OutputDirectory Reports\Performance-' + $dateStamp
    'Tools\Invoke-TestsParallel.ps1 -Engine All -Throttle 6'
    'Build\Build-Deploy.ps1 -Check'
)

$summary = [pscustomobject]@{
    GeneratedAt = (Get-Date).ToString('o')
    Mode = $Mode
    DateStamp = $dateStamp
    DateDisplay = $dateDisplay
    Title = 'Performance-Test: Linting und Fehlertests'
    Version = $moduleVersion
    GitCommit = $gitCommit
    GitStatusEntries = $gitStatusCount
    Windows = 'Windows ' + $windowsVersion
    Processors = [Environment]::ProcessorCount
    Engines = [pscustomobject]@{
        PS51 = $engineVersion51
        PS7 = $engineVersion7
    }
    PesterVersion = $pesterVersion
    PSScriptAnalyzer = [pscustomobject]@{
        PS51 = $analyzerVersion51
        PS7 = $analyzerVersion7
    }
    Counts = [pscustomobject]@{
        TestFiles = $testFiles.Count
        PowerShellFiles = $powerShellFiles.Count
        ModuleFiles = $moduleFiles.Count
        ModuleKiB = $moduleKiB
        TotalTests = $totalTests
    }
    Pester = $suiteSummaries
    QualityGates = [pscustomobject]$gates
    SecurityChecks = $securityChecks.ToArray()
    Deploy = [pscustomobject]@{
        CheckSeconds = $buildResult.Seconds
        CheckExitCode = $buildResult.ExitCode
        Zip = $zipPath
        Sha256Sums = $shaPath
    }
    Report = [pscustomobject]@{
        Markdown = $reportMarkdown
        MarkdownPath = $reportMarkdownPath
        Odt = $reportOdt
        Ods = $reportOds
        OdtSubtitle = $subtitle
        OdsSubtitle = $odsSubtitle
        OdtSubject = ('WinMaintenance {0}, Messung {1}' -f $moduleVersion, $dateDisplay)
        OdsTitle = ('Performance-Messung {0}' -f $dateDisplay)
        OdsSubject = ('WinMaintenance {0}, Linting und Pester' -f $moduleVersion)
        PreviousReport = $previousReport
    }
    Paths = [pscustomobject]@{
        OutputDirectory = $OutputDirectory
        Csv = $csvPath
        Summary = $summaryPath
        MeasureLog = $measureLog
        TestsLog = $testsLog
        DeployLog = $deployLog
        SecurityLog = $securityLog
    }
    Commands = $commands
}

$summary | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $summaryPath -Encoding UTF8

Write-Host ''
Write-Host ('Qualitaetsgates: ' + (($gates.Keys | ForEach-Object { '{0}={1}' -f $_, $gates[$_] }) -join ', '))
Write-Host ('CSV:     ' + $csvPath)
Write-Host ('Summary: ' + $summaryPath)
if (-not $allPassed) {
    Write-Host 'Mindestens ein Qualitaetsgate ist fehlgeschlagen.' -ForegroundColor Red
}
Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
if (-not $allPassed) { exit 1 }
exit 0
