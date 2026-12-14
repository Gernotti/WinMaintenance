#Requires -Version 5.1
<#
.SYNOPSIS
    Startet WinMaintenance ohne Erhoehung in Windows PowerShell 5.1 im ConPTY-Recorder.

.DESCRIPTION
    Variante von Start-ConPTYRun.ps1 fuer einen Lauf ohne Administratorrechte.
    Das Kind ist powershell.exe (Windows PowerShell 5.1), nicht pwsh. Die
    skripteigene UAC-Abfrage von WinMaintenance wird abgelehnt; der Lauf geht
    danach im eingeschraenkten Modus weiter. Die Aufzeichnung landet unter
    Reports.

    Das Fenster bleibt nach dem Recorder-Lauf offen, damit Timeline-Pfad und
    Exit-Code lesbar sind.

.PARAMETER PythonPath
    Python-Interpreter mit pywinpty. Ohne Angabe wird der Interpreter des
    OpenCode-Environments verwendet; fehlt er, der erste python aus PATH.
#>
[CmdletBinding()]
param(
    [string]$PythonPath
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
$recorderPath = Join-Path $PSScriptRoot 'ConPTY-Recorder.py'
$logDirectory = Join-Path $repoRoot 'Reports'
$ps5Path = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

# Python mit pywinpty: Parameter, OpenCode-Environment, sonst python aus PATH.
$pythonPath = $PythonPath
if ([string]::IsNullOrWhiteSpace($pythonPath)) {
    $defaultPython = 'C:\ProgramData\anaconda3\envs\OpenCode\python.exe'
    if (Test-Path -LiteralPath $defaultPython) {
        $pythonPath = $defaultPython
    }
    else {
        $pythonCommand = Get-Command -Name 'python' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $pythonCommand) {
            $pythonPath = $pythonCommand.Source
        }
    }
}

foreach ($p in @($scriptPath, $recorderPath, $ps5Path)) {
    if (-not (Test-Path -LiteralPath $p)) {
        throw "Nicht gefunden: $p"
    }
}
if ([string]::IsNullOrWhiteSpace($pythonPath) -or -not (Test-Path -LiteralPath $pythonPath)) {
    throw "Python-Interpreter nicht gefunden: $pythonPath"
}
New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
if (([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Hinweis: Dieses Fenster ist erhoeht. Fuer den Test ohne Admin neu starten.' -ForegroundColor Yellow
}

$childArguments = @(
    $ps5Path
    '-NoProfile'
    '-ExecutionPolicy', 'Bypass'
    '-File', $scriptPath
)

$recorderArguments = @(
    $recorderPath
    '--log-dir', $logDirectory
    '--cwd', $repoRoot
    '--'
) + $childArguments

Write-Host 'ConPTY-Recorder (ohne Admin, Kind: Windows PowerShell 5.1)' -ForegroundColor Cyan
Write-Host "Kommando: $($childArguments -join ' ')" -ForegroundColor DarkGray
& $pythonPath @recorderArguments
$exit = $LASTEXITCODE
Write-Host ''
Write-Host "Recorder beendet, ExitCode=$exit" -ForegroundColor Cyan
Read-Host 'Enter zum Schliessen'
