#Requires -Version 5.1
<#
.SYNOPSIS
    Fuehrt PSScriptAnalyzer schnell ueber das Repository aus.

.DESCRIPTION
    Werkzeug ausserhalb des Moduls. Es prueft die PowerShell-Dateien des
    Repositories, fasst die Befunde zusammen und liefert einen Exit-Code.

    Messung vom 10.12.2026 (0.47.4, 270 Dateien): Der kalte Lauf kostet rund
    55 bis 65 s. Mit dem Datei-Cache sinkt die Zeit auf rund 1 bis 3 s, weil
    unveraenderte Dateien nicht erneut analysiert werden. '-NoCache' erzwingt
    den kalten Lauf. Die fruehere Wildcard-Variante (17.11.2026, rund 32 bis
    35 s kalt) ist als '-Recurse' weiterhin als Referenzmessung verfuegbar.

    Seit 0.47.4 werden die Befunde je Datei zusaetzlich in einem lokalen Cache
    abgelegt. Der Cache-Schluessel enthaelt Dateiinhalt, relativen Pfad,
    Einstellungen, PSScriptAnalyzer-Version und PowerShell-Engine. Unveraenderte
    Dateien werden ohne erneute Analyse wiederverwendet; geaenderte Dateien
    werden einzeln neu geprueft. Der Cache liegt unter
    '%LOCALAPPDATA%\WinMaintenance\LintCache' und wird nicht im Repository
    abgelegt. '-NoCache' erzwingt einen vollstaendigen Lauf.

    Ohne Befunde endet das Skript mit Exit-Code 0, mit Befunden mit 1.
    Mit -PassThru werden die Befunde als Objekte ausgegeben und der Exit-Code
    bleibt 0, damit aufrufende Skripte die Ausgabe weiterverarbeiten koennen.

.PARAMETER Path
    Wurzel der Pruefung; Standard ist das Repository.

.PARAMETER Settings
    PSScriptAnalyzer-Einstellungen; Standard ist
    PSScriptAnalyzerSettings.psd1 im Repository.

.PARAMETER PassThru
    Gibt die Befunde aus, statt nur zusammenzufassen, und beendet nicht mit 1.

.PARAMETER Recurse
    Nutzt '-Path <Wurzel> -Recurse' (Referenzmessung, ohne Cache, deutlich
    langsamer).

.PARAMETER CacheDirectory
    Zielordner des Lint-Caches; Standard ist
    '%LOCALAPPDATA%\WinMaintenance\LintCache'.

.PARAMETER NoCache
    Ignoriert vorhandene Cache-Eintraege und analysiert alle Dateien neu.

.EXAMPLE
    Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
    .\Tools\Invoke-Lint.ps1

.EXAMPLE
    .\Tools\Invoke-Lint.ps1 -Path .\WinMaintenance -NoCache

.EXAMPLE
    .\Tools\Invoke-Lint.ps1 -Path .\Tests -PassThru
#>
[CmdletBinding()]
param(
    [string]$Path,

    [string]$Settings,

    [switch]$PassThru,

    [switch]$Recurse,

    [string]$CacheDirectory,

    [switch]$NoCache
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

. (Join-Path $PSScriptRoot 'ToolEnvironment.ps1')
Initialize-ToolEnvironment -RepositoryRoot $repoRoot

if ([string]::IsNullOrWhiteSpace($Path)) { $Path = $repoRoot }
if ([string]::IsNullOrWhiteSpace($Settings)) { $Settings = Join-Path $repoRoot 'PSScriptAnalyzerSettings.psd1' }
if ([string]::IsNullOrWhiteSpace($CacheDirectory)) {
    $CacheDirectory = Join-Path $env:LOCALAPPDATA 'WinMaintenance\LintCache'
}

if ($null -eq (Get-Command Invoke-ScriptAnalyzer -ErrorAction SilentlyContinue)) {
    throw 'PSScriptAnalyzer ist nicht installiert (Install-Module PSScriptAnalyzer -Scope CurrentUser).'
}

# Die Einstellungsdatei einmal laden und als Hashtable an Invoke-ScriptAnalyzer
# uebergeben. PSScriptAnalyzer liest und konvertiert einen Pfad sonst bei
# jedem Aufruf neu; der Kaltlauf ueber hunderte Dateien war dadurch dominiert.
$settingsInput = $Settings
if (Test-Path -LiteralPath $Settings -PathType Leaf) {
    if (Get-Command -Name 'Import-PowerShellDataFile' -ErrorAction SilentlyContinue) {
        try {
            $settingsInput = Import-PowerShellDataFile -LiteralPath $Settings -ErrorAction Stop
        }
        catch {
            Write-Verbose "Einstellungsdatei konnte nicht vorgeladen werden: $($_.Exception.Message)"
            $settingsInput = $Settings
        }
    }
    else {
        try {
            $settingsInput = & ([scriptblock]::Create([IO.File]::ReadAllText($Settings)))
        }
        catch {
            Write-Verbose "Einstellungsdatei konnte nicht vorgeladen werden: $($_.Exception.Message)"
            $settingsInput = $Settings
        }
    }
}

$cacheFormat = 'v1'
$analyzerModule = Get-Module -ListAvailable -Name PSScriptAnalyzer |
    Sort-Object Version -Descending |
    Select-Object -First 1
$analyzerVersion = if ($null -ne $analyzerModule) { [string]$analyzerModule.Version } else { 'unknown' }

function Get-ByteHash {
    param([byte[]]$Bytes)

    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
}

function Get-FileHashText {
    param([string]$FilePath)

    return Get-ByteHash -Bytes ([IO.File]::ReadAllBytes($FilePath))
}

function Get-TextHash {
    param([string]$Text)

    return Get-ByteHash -Bytes ([Text.Encoding]::UTF8.GetBytes($Text))
}

function ConvertTo-LintCacheEntry {
    param($Finding)

    return [pscustomobject]@{
        RuleName = [string]$Finding.RuleName
        Severity = [string]$Finding.Severity
        Line = [int]$Finding.Line
        Column = [int]$Finding.Column
        Message = [string]$Finding.Message
        RuleId = [string]$Finding.RuleId
    }
}

function ConvertFrom-LintCacheEntry {
    param($Entry, [string]$ScriptName)

    return [pscustomobject]@{
        RuleName = [string]$Entry.RuleName
        Severity = [string]$Entry.Severity
        ScriptName = $ScriptName
        Line = [int]$Entry.Line
        Column = [int]$Entry.Column
        Message = [string]$Entry.Message
        RuleId = [string]$Entry.RuleId
    }
}

$watch = [System.Diagnostics.Stopwatch]::StartNew()
$findings = New-Object System.Collections.Generic.List[object]
$cacheHits = 0
$cacheMisses = 0
$cacheActive = -not $Recurse -and -not $NoCache

if ($Recurse) {
    foreach ($finding in @(Invoke-ScriptAnalyzer -Path $Path -Recurse -Settings $settingsInput)) {
        $findings.Add($finding)
    }
}
else {
    # Deploy/ enthaelt das generierte Single-File-Bundle, Reports/ lokale
    # Auditartefakte; beide werden nicht gelintet. Die Endungen werden bewusst
    # in PowerShell gefiltert: '-Include' mit '-LiteralPath' verhaelt sich
    # zwischen Windows PowerShell 5.1 und PowerShell 7 unterschiedlich.
    $files = @(Get-ChildItem -LiteralPath $Path -Recurse -File |
            Where-Object {
                $_.Extension -in @('.ps1', '.psm1', '.psd1') -and
                $_.FullName -notmatch '[\\/](\.git|Deploy|Reports)[\\/]'
            })

    $contextHash = Get-TextHash ("$cacheFormat|$(Get-FileHashText -FilePath $Settings)|$analyzerVersion|$($PSVersionTable.PSEdition)|$($PSVersionTable.PSVersion)")
    $contextDirectory = Join-Path $CacheDirectory $contextHash

    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($file in $files) {
        $relativePath = $file.FullName
        if ($relativePath.StartsWith($repoRoot, [StringComparison]::OrdinalIgnoreCase)) {
            $relativePath = $relativePath.Substring($repoRoot.Length).TrimStart('\', '/')
        }
        $fileHash = Get-FileHashText -FilePath $file.FullName
        $fileKey = Get-TextHash ("$fileHash|$relativePath")
        $cachePath = Join-Path $contextDirectory ($fileKey + '.json')

        $entry = [pscustomobject]@{
            File = $file
            RelativePath = $relativePath
            FileKey = $fileKey
            CachePath = $cachePath
            Hit = $false
            Findings = @()
        }

        if ($cacheActive -and (Test-Path -LiteralPath $cachePath -PathType Leaf)) {
            try {
                $cached = [IO.File]::ReadAllText($cachePath) | ConvertFrom-Json
                if ($cached.Format -eq $cacheFormat -and [string]$cached.FileKey -eq $fileKey) {
                    $cachedFindings = New-Object System.Collections.Generic.List[object]
                    foreach ($cachedEntry in @($cached.Findings)) {
                        $cachedFindings.Add((ConvertFrom-LintCacheEntry -Entry $cachedEntry -ScriptName $file.Name))
                    }
                    $entry.Findings = $cachedFindings.ToArray()
                    $entry.Hit = $true
                    $cacheHits++
                }
            }
            catch {
                # Defekter Cache-Eintrag: Datei wird neu analysiert.
                Write-Verbose "Defekter Lint-Cache-Eintrag fuer '$($file.FullName)': $($_.Exception.Message)"
            }
        }

        $entries.Add($entry)
    }

    $missEntries = @($entries | Where-Object { -not $_.Hit })
    $cacheMisses = $missEntries.Count

    if ($missEntries.Count -gt 0) {
        $missByPath = @{}
        foreach ($entry in $missEntries) {
            $missByPath[[IO.Path]::GetFullPath($entry.File.FullName)] = New-Object System.Collections.Generic.List[object]
        }

        # Alle fehlenden Dateien in einem Pipeline-Aufruf analysieren. Der
        # fruehere Aufruf je Datei kostete je Datei Cmdlet- und
        # Einstellungs-Setup; die Zuordnung erfolgt ueber ScriptPath.
        $missPaths = @($missEntries | ForEach-Object { $_.File.FullName })
        $missFindings = @()
        if ($missPaths.Count -eq 1) {
            $missFindings = @(Invoke-ScriptAnalyzer -Path $missPaths[0] -Settings $settingsInput)
        }
        else {
            $missFindings = @($missPaths | Invoke-ScriptAnalyzer -Settings $settingsInput)
        }

        foreach ($found in $missFindings) {
            $foundPath = ''
            if ($null -ne $found.PSObject.Properties['ScriptPath']) {
                $foundPath = [string]$found.ScriptPath
            }
            if (-not [string]::IsNullOrWhiteSpace($foundPath)) {
                $normalizedPath = [IO.Path]::GetFullPath($foundPath)
                if ($missByPath.ContainsKey($normalizedPath)) {
                    $missByPath[$normalizedPath].Add($found)
                    continue
                }
            }
            $findings.Add($found)
        }

        foreach ($entry in $missEntries) {
            $normalizedPath = [IO.Path]::GetFullPath($entry.File.FullName)
            $entry.Findings = $missByPath[$normalizedPath].ToArray()

            if ($cacheActive) {
                try {
                    $cacheEntry = [pscustomobject]@{
                        Format = $cacheFormat
                        FileKey = $entry.FileKey
                        Findings = @($entry.Findings | ForEach-Object { ConvertTo-LintCacheEntry -Finding $_ })
                    }
                    New-Item -ItemType Directory -Path $contextDirectory -Force | Out-Null
                    $tempPath = $entry.CachePath + '.' + $PID + '.tmp'
                    [IO.File]::WriteAllText($tempPath, ($cacheEntry | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))
                    Move-Item -LiteralPath $tempPath -Destination $entry.CachePath -Force
                }
                catch {
                    Write-Verbose "Lint-Cache konnte nicht geschrieben werden: $($_.Exception.Message)"
                }
            }
        }
    }

    foreach ($entry in $entries) {
        foreach ($finding in @($entry.Findings)) {
            $findings.Add($finding)
        }
    }

    # Alte Kontextordner (andere Engine, Version oder Einstellungen) nach 30
    # Tagen aufraeumen; der aktuelle bleibt erhalten.
    if ($cacheActive -and (Test-Path -LiteralPath $CacheDirectory)) {
        $cutoff = (Get-Date).AddDays(-30)
        Get-ChildItem -LiteralPath $CacheDirectory -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -ne $contextHash -and $_.LastWriteTime -lt $cutoff } |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$watch.Stop()

$cacheText = ''
if ($cacheActive) {
    $cacheText = 'Cache: {0} Treffer, {1} analysiert' -f $cacheHits, $cacheMisses
}
elseif ($NoCache) {
    $cacheText = 'Cache aus'
}

if ($PassThru) {
    $findings
    Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
    return
}

if ($findings.Count -eq 0) {
    if ([string]::IsNullOrWhiteSpace($cacheText)) {
        Write-Host ("PSScriptAnalyzer: 0 Befunde in {0:N1} s." -f $watch.Elapsed.TotalSeconds) -ForegroundColor Green
    }
    else {
        Write-Host ("PSScriptAnalyzer: 0 Befunde in {0:N1} s ({1})." -f $watch.Elapsed.TotalSeconds, $cacheText) -ForegroundColor Green
    }
    Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
    exit 0
}

if ([string]::IsNullOrWhiteSpace($cacheText)) {
    Write-Host ("PSScriptAnalyzer: {0} Befunde in {1:N1} s." -f $findings.Count, $watch.Elapsed.TotalSeconds) -ForegroundColor Red
}
else {
    Write-Host ("PSScriptAnalyzer: {0} Befunde in {1:N1} s ({2})." -f $findings.Count, $watch.Elapsed.TotalSeconds, $cacheText) -ForegroundColor Red
}
$findings |
    Select-Object RuleName, Severity, ScriptName, Line, Message |
    Format-Table -AutoSize -Wrap
Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
exit 1
