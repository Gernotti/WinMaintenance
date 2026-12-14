#Requires -Version 7.0
<#
.SYNOPSIS
    Startet WinMaintenance in einem ConPTY-Recorder.

.DESCRIPTION
    Startet den Python-Recorder (pywinpty) im aktuellen, bereits erhoehten
    PowerShell-7-Fenster. Der Recorder erzeugt eine Pseudo-Konsole, startet
    WinMaintenance darin und leitet Ausgabe und Tastatur durch. Dadurch bleibt
    die TUI bedienbar, waehrend Ausgabe und Zeitstempel mitgeschrieben werden.

    Ohne -UseSavedConfig startet WinMaintenance normal mit TUI.
    Mit -UseSavedConfig wird die gespeicherte Auswahl ohne TUI verwendet.

.PARAMETER UseSavedConfig
    Uebergibt -UseSavedConfig an WinMaintenance (kein TUI).

.PARAMETER PythonPath
    Python-Interpreter mit pywinpty. Ohne Angabe wird der Interpreter des
    OpenCode-Environments verwendet; fehlt er, der erste python aus PATH.

.EXAMPLE
    & '.\Tools\Start-ConPTYRun.ps1'

.EXAMPLE
    & '.\Tools\Start-ConPTYRun.ps1' -UseSavedConfig
#>
[CmdletBinding()]
param(
    [switch]$UseSavedConfig,

    [string]$PythonPath
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
$recorderPath = Join-Path $PSScriptRoot 'ConPTY-Recorder.py'
$logDirectory = Join-Path $repoRoot 'Reports'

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

if (-not (Test-Path -LiteralPath $scriptPath)) {
    throw "Wartungsskript nicht gefunden: $scriptPath"
}
if (-not (Test-Path -LiteralPath $recorderPath)) {
    throw "ConPTY-Recorder nicht gefunden: $recorderPath"
}
if ([string]::IsNullOrWhiteSpace($pythonPath) -or -not (Test-Path -LiteralPath $pythonPath)) {
    throw "Python-Interpreter nicht gefunden: $pythonPath"
}
New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    throw 'Bitte den ConPTY-Lauf in einer erhoehten PowerShell 7 starten.'
}
if ($PSVersionTable.PSEdition -ne 'Core' -or $PSVersionTable.PSVersion.Major -lt 7) {
    throw 'Bitte PowerShell 7 (pwsh.exe) verwenden, nicht Windows PowerShell 5.1.'
}

$pwshPath = (Get-Process -Id $PID).Path
if ([string]::IsNullOrWhiteSpace($pwshPath)) {
    $pwshPath = Join-Path $PSHOME 'pwsh.exe'
}

$childArguments = @(
    $pwshPath
    '-NoProfile'
    '-ExecutionPolicy', 'Bypass'
    '-File', $scriptPath
)
if ($UseSavedConfig) {
    $childArguments += '-UseSavedConfig'
}

$recorderArguments = @(
    $recorderPath
    '--log-dir', $logDirectory
    '--cwd', $repoRoot
    '--'
) + $childArguments

Write-Host "ConPTY-Recorder startet: $($childArguments -join ' ')" -ForegroundColor Cyan
& $pythonPath @recorderArguments
exit $LASTEXITCODE
