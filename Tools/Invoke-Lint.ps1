#Requires -Version 5.1
<#
.SYNOPSIS
    Fuehrt PSScriptAnalyzer schnell ueber das Repository aus.

.DESCRIPTION
    Werkzeug ausserhalb des Moduls. Es bildet je Verzeichnis und Endung ein
    Wildcard-Muster, fasst die Befunde zusammen und liefert einen Exit-Code.

    Messung vom 17.11.2026: Der erste PSScriptAnalyzer-Lauf in einem Prozess
    kostet rund 32 bis 35 s (Initialisierung und erster Durchlauf ueber alle
    Dateien). Jeder weitere Lauf im selben Prozess braucht nur rund 1 bis 2 s,
    weil PSScriptAnalyzer Analyseergebnisse pro Datei zwischenspeichert. Die
    Wildcard-Variante ist im warmen Zustand etwas schneller als
    '-Path <Wurzel> -Recurse' (rund 1,2 s gegen 2,1 s), im kalten Zustand
    gleich schnell. Der grosse Hebel ist daher die Wiederverwendung einer
    Sitzung, nicht das Muster.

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
    Nutzt '-Path <Wurzel> -Recurse' (Referenzmessung, deutlich langsamer).

.EXAMPLE
    Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
    .\Tools\Invoke-Lint.ps1
#>
[CmdletBinding()]
param(
    [string]$Path,

    [string]$Settings,

    [switch]$PassThru,

    [switch]$Recurse
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

. (Join-Path $PSScriptRoot 'ToolEnvironment.ps1')
Initialize-ToolEnvironment -RepositoryRoot $repoRoot

if ([string]::IsNullOrWhiteSpace($Path)) { $Path = $repoRoot }
if ([string]::IsNullOrWhiteSpace($Settings)) { $Settings = Join-Path $repoRoot 'PSScriptAnalyzerSettings.psd1' }

if ($null -eq (Get-Command Invoke-ScriptAnalyzer -ErrorAction SilentlyContinue)) {
    throw 'PSScriptAnalyzer ist nicht installiert (Install-Module PSScriptAnalyzer -Scope CurrentUser).'
}

$watch = [System.Diagnostics.Stopwatch]::StartNew()

if ($Recurse) {
    $findings = @(Invoke-ScriptAnalyzer -Path $Path -Recurse -Settings $Settings)
}
else {
    # Deploy/ enthaelt das generierte Single-File-Bundle; es wird nicht gelintet.
    $files = @(Get-ChildItem -LiteralPath $Path -Recurse -File -Include '*.ps1', '*.psm1', '*.psd1' |
            Where-Object { $_.FullName -notmatch '[\\/](\.git|Deploy)[\\/]' })

    $patterns = @()
    foreach ($directory in @($files | Group-Object DirectoryName | ForEach-Object { $_.Name })) {
        foreach ($extension in @('*.ps1', '*.psm1', '*.psd1')) {
            $pattern = Join-Path $directory $extension
            if (@(Get-ChildItem -Path $pattern -File -ErrorAction SilentlyContinue).Count -gt 0) {
                $patterns += $pattern
            }
        }
    }

    $findings = @()
    foreach ($pattern in $patterns) {
        $findings += @(Invoke-ScriptAnalyzer -Path $pattern -Settings $Settings)
    }
}

$watch.Stop()

if ($PassThru) {
    $findings
    Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
    return
}

if ($findings.Count -eq 0) {
    Write-Host ("PSScriptAnalyzer: 0 Befunde in {0:N1} s." -f $watch.Elapsed.TotalSeconds) -ForegroundColor Green
    Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
    exit 0
}

Write-Host ("PSScriptAnalyzer: {0} Befunde in {1:N1} s." -f $findings.Count, $watch.Elapsed.TotalSeconds) -ForegroundColor Red
$findings |
    Select-Object RuleName, Severity, ScriptName, Line, Message |
    Format-Table -AutoSize -Wrap
Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
exit 1
