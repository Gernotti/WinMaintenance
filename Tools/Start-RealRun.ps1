#Requires -Version 7.0
<#
.SYNOPSIS
    Startet einen realen WinMaintenance-Lauf mit zeitgestempelter Konsolenaufzeichnung.

.DESCRIPTION
    Fuehrt Scripts\WinMaintenance.ps1 mit -UseSavedConfig in einem Kindprozess
    aus. Die Standardausgabe und die Standardfehlerausgabe werden in eigene
    Dateien umgeleitet und waehrend des Laufs mit Zeitstempel in ein
    Konsolenlog geschrieben. Der Wrapper ueberlebt das 'exit' des Skripts und
    schreibt am Ende den Exit-Code.

    Das Skript muss in einer erhoehten PowerShell 7 gestartet werden. Der
    Kindprozess erbt die Erhoehung; eine weitere UAC-Abfrage entsteht nicht.

    Alle Aufzeichnungsdateien liegen unter Reports\, nicht unter %TEMP%.
    Damit kann die Temp-Bereinigung des Laufs sie nicht loeschen.

.PARAMETER AllSteps
    Startet mit -AllSteps -IncludeAllOptions statt mit -UseSavedConfig.

.EXAMPLE
    & '.\Tools\Start-RealRun.ps1'

.EXAMPLE
    & '.\Tools\Start-RealRun.ps1' -AllSteps
#>
[CmdletBinding()]
param(
    [switch]$AllSteps
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
$configPath = Join-Path $repoRoot 'Scripts\WinMaintenance.json'

if (-not (Test-Path -LiteralPath $scriptPath)) {
    throw "Wartungsskript nicht gefunden: $scriptPath"
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    throw 'Bitte den Lauf in einer erhoehten PowerShell 7 starten.'
}
if ($PSVersionTable.PSEdition -ne 'Core' -or $PSVersionTable.PSVersion.Major -lt 7) {
    throw 'Bitte PowerShell 7 (pwsh.exe) verwenden, nicht Windows PowerShell 5.1.'
}

$stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$logDirectory = Join-Path $repoRoot 'Reports'
New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
$consoleLog = Join-Path $logDirectory "Realbetrieb_${stamp}_console.log"
$stdoutLog = Join-Path $logDirectory "Realbetrieb_${stamp}_stdout.log"
$stderrLog = Join-Path $logDirectory "Realbetrieb_${stamp}_stderr.log"
$metaLog = Join-Path $logDirectory "Realbetrieb_${stamp}_meta.txt"

function Write-ConsoleLog {
    param([string]$Line)
    Write-Host $Line
    Add-Content -LiteralPath $consoleLog -Value $Line -Encoding utf8
}

$started = Get-Date
$argumentList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$scriptPath`"")
if ($AllSteps) {
    $argumentList += @('-AllSteps', '-IncludeAllOptions')
}
else {
    $argumentList += '-UseSavedConfig'
}
$argumentText = $argumentList -join ' '

$metaLines = @(
    "Start            : $($started.ToString('o'))"
    "Rechner          : $env:COMPUTERNAME"
    "Benutzer         : $([Security.Principal.WindowsIdentity]::GetCurrent().Name)"
    "Erhoeht          : $isAdmin"
    "PowerShell       : $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition))"
    "Skript           : $scriptPath"
    "Konfiguration    : $configPath"
    "Argumente        : $argumentText"
    "Konsolenlog      : $consoleLog"
    "Stdout           : $stdoutLog"
    "Stderr           : $stderrLog"
)
[IO.File]::WriteAllText($metaLog, ($metaLines -join "`r`n") + "`r`n", (New-Object Text.UTF8Encoding $true))

Write-ConsoleLog "=== Start: $($started.ToString('o')) ==="
Write-ConsoleLog "Benutzer: $([Security.Principal.WindowsIdentity]::GetCurrent().Name); PowerShell: $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition)); Admin: $isAdmin"
Write-ConsoleLog "Skript: $scriptPath"
Write-ConsoleLog "Argumente: $argumentText"
Write-ConsoleLog "Rohdaten: $stdoutLog"
Write-ConsoleLog "          $stderrLog"
Write-ConsoleLog ""

$powerShellPath = (Get-Process -Id $PID).Path
if ([string]::IsNullOrWhiteSpace($powerShellPath)) {
    $powerShellPath = Join-Path $PSHOME 'pwsh.exe'
}

function Write-ProgressLogLine {
    param([string]$Line)

    $text = [string]$Line
    $outcome = [regex]::Match($text, '^=== (?<name>.+?) (?<status>erledigt|uebersprungen|gescheitert|abgebrochen)(?: nach (?<duration>[0-9:.]+))? \| (?<timestamp>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) ===$')
    if ($outcome.Success) {
        $suffix = if ($outcome.Groups['duration'].Success) { " nach $($outcome.Groups['duration'].Value)" } else { '' }
        Write-ConsoleLog ('{0} [PROGRESS] {1} {2}{3}' -f $outcome.Groups['timestamp'].Value,
            $outcome.Groups['name'].Value, $outcome.Groups['status'].Value, $suffix)
        return
    }

    $start = [regex]::Match($text, '^=== (?<name>.+?) \| (?<timestamp>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) ===$')
    if ($start.Success) {
        Write-ConsoleLog ('{0} [PROGRESS] {1}' -f $start.Groups['timestamp'].Value, $start.Groups['name'].Value)
    }
}

$process = $null
$outJob = $null
$errJob = $null
$logJob = $null
try {
    $process = Start-Process -FilePath $powerShellPath -ArgumentList $argumentText `
        -WorkingDirectory $repoRoot -NoNewWindow -PassThru `
        -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog

    # Die Umleitungsdateien werden beim Start angelegt; kurz darauf warten,
    # damit die Tail-Jobs nicht in ein noch fehlendes Ziel laufen.
    for ($i = 0; $i -lt 20 -and -not (Test-Path -LiteralPath $stdoutLog); $i++) {
        Start-Sleep -Milliseconds 50
    }

    $stdoutPath = $stdoutLog
    $stderrPath = $stderrLog
    $outJob = Start-Job -ScriptBlock {
        Get-Content -LiteralPath $using:stdoutPath -Wait -Encoding utf8
    }

    $errJob = Start-Job -ScriptBlock {
        Get-Content -LiteralPath $using:stderrPath -Wait -Encoding utf8
    }

    # Die aktive Tageslogdatei erscheint erst, wenn der Kindprozess sie
    # angelegt hat. Kurz warten und dann die Unterpunkt-Marker als
    # [PROGRESS]-Spur in den Konsolenlog spiegeln.
    $activeLog = $null
    for ($i = 0; $i -lt 300 -and -not $activeLog; $i++) {
        $activeLog = Get-ChildItem -LiteralPath $env:USERPROFILE -Filter 'WinMaintenance_*.log' -File -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -ge $started.AddMinutes(-2) } |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($null -eq $activeLog) {
            Start-Sleep -Milliseconds 100
        }
    }
    if ($null -ne $activeLog) {
        $activeLogPath = $activeLog.FullName
        $logJob = Start-Job -ScriptBlock {
            Get-Content -LiteralPath $using:activeLogPath -Wait -Encoding utf8
        }
        Add-Content -LiteralPath $metaLog -Value ("Progress-Quelle  : $($activeLog.FullName)") -Encoding utf8
    }
    else {
        Add-Content -LiteralPath $metaLog -Value 'Progress-Quelle  : nicht gefunden' -Encoding utf8
    }

    $drainUntil = $null
    while ($true) {
        foreach ($line in @(Receive-Job -Job $outJob -ErrorAction SilentlyContinue)) {
            Write-ConsoleLog ('{0:yyyy-MM-dd HH:mm:ss.fff} [OUT] {1}' -f (Get-Date), $line)
        }
        foreach ($line in @(Receive-Job -Job $errJob -ErrorAction SilentlyContinue)) {
            if ($line -match '^#< CLIXML' -or $line -match '^<Objs ' -or $line -match '^<Obj ') {
                continue
            }
            Write-ConsoleLog ('{0:yyyy-MM-dd HH:mm:ss.fff} [ERR] {1}' -f (Get-Date), $line)
        }
        if ($null -ne $logJob) {
            foreach ($line in @(Receive-Job -Job $logJob -ErrorAction SilentlyContinue)) {
                Write-ProgressLogLine $line
            }
        }

        if ($process.HasExited) {
            if ($null -eq $drainUntil) {
                $drainUntil = (Get-Date).AddSeconds(2)
            }
            if ((Get-Date) -ge $drainUntil) {
                break
            }
        }
        Start-Sleep -Milliseconds 150
    }

    $process.WaitForExit()
    Start-Sleep -Milliseconds 300
    foreach ($line in @(Receive-Job -Job $outJob -ErrorAction SilentlyContinue)) {
        Write-ConsoleLog ('{0:yyyy-MM-dd HH:mm:ss.fff} [OUT] {1}' -f (Get-Date), $line)
    }
    foreach ($line in @(Receive-Job -Job $errJob -ErrorAction SilentlyContinue)) {
        if ($line -match '^#< CLIXML' -or $line -match '^<Objs ' -or $line -match '^<Obj ') {
            continue
        }
        Write-ConsoleLog ('{0:yyyy-MM-dd HH:mm:ss.fff} [ERR] {1}' -f (Get-Date), $line)
    }
    if ($null -ne $logJob) {
        foreach ($line in @(Receive-Job -Job $logJob -ErrorAction SilentlyContinue)) {
            Write-ProgressLogLine $line
        }
    }

    $ended = Get-Date
    $seconds = [math]::Round(($ended - $started).TotalSeconds, 1)
    Write-ConsoleLog ""
    Write-ConsoleLog "=== Ende: $($ended.ToString('o')), ExitCode=$($process.ExitCode), Dauer=${seconds}s ==="
    Add-Content -LiteralPath $metaLog -Value ("Ende             : $($ended.ToString('o'))") -Encoding utf8
    Add-Content -LiteralPath $metaLog -Value ("ExitCode         : $($process.ExitCode)") -Encoding utf8
    Add-Content -LiteralPath $metaLog -Value ("Dauer (s)        : $seconds") -Encoding utf8
}
catch {
    $ended = Get-Date
    $message = "=== Fehler: $($_.Exception.Message) ==="
    Write-ConsoleLog ""
    Write-ConsoleLog $message
    Add-Content -LiteralPath $metaLog -Value ("Ende (Fehler)    : $($ended.ToString('o'))") -Encoding utf8
    Add-Content -LiteralPath $metaLog -Value ("Fehler           : $($_.Exception.Message)") -Encoding utf8
    throw
}
finally {
    if ($null -ne $outJob) {
        Stop-Job -Job $outJob -ErrorAction SilentlyContinue
        Remove-Job -Job $outJob -Force -ErrorAction SilentlyContinue
    }
    if ($null -ne $errJob) {
        Stop-Job -Job $errJob -ErrorAction SilentlyContinue
        Remove-Job -Job $errJob -Force -ErrorAction SilentlyContinue
    }
    if ($null -ne $logJob) {
        Stop-Job -Job $logJob -ErrorAction SilentlyContinue
        Remove-Job -Job $logJob -Force -ErrorAction SilentlyContinue
    }
    if ($null -ne $process) {
        $process.Dispose()
    }
}
