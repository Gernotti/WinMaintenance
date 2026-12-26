#Requires -Version 5.1
<#
.SYNOPSIS
    Zeichnet einen WinMaintenance-Lauf mit dem ConPTY-Recorder oder als
    einfachen Prozessmitschnitt auf.

.DESCRIPTION
    Ein gemeinsamer Starter fuer beide Aufzeichnungswege:

    - ConPTY: Der Python-Recorder (pywinpty) erzeugt eine Pseudo-Konsole.
      Die TUI bleibt bedienbar, Ausgabe und Tastatur werden durchgereicht.
      Aufzeichnung: WinMaintenance-ConPTY_<Zeitstempel>.log (Zeitstempel je
      Ausgabeblock) und WinMaintenance-ConPTY-RawANSI_<Zeitstempel>.log
      (exakter Ausgabestrom inklusive ANSI).
    - Plain: WinMaintenance laeuft als Kindprozess mit umgeleiteter
      Standardausgabe und -fehlerausgabe. Keine TUI, keine Tastatureingaben;
      es gelten die gespeicherte Konfiguration bzw. die Standardwerte.
      Aufzeichnung: WinMaintenance-Mitschnitt-Console_<Zeitstempel>.log,
      -StdOut_<Zeitstempel>.log, -StdErr_<Zeitstempel>.log und
      -Metadaten_<Zeitstempel>.log.

    Fehlt der ConPTY-Recorder, Python oder pywinpty, wechselt der Starter
    automatisch auf Plain und warnt vorab. Mit -Recorder Plain laesst sich
    der einfache Weg direkt waehlen.

    Die Engine des Kindprozesses und der Rechtekontext der Start-Shell werden
    ueber Schalter festgelegt. Sie werden geprueft, nicht umgeschaltet: Das
    ConPTY-Kind erbt den Token der Start-Shell. Ist die Start-Shell nicht
    erhoeht, wird WinMaintenance zwingend mit -SkipElevation gestartet, damit
    es keine eigene erhoehte Shell per UAC startet und die Aufzeichnung im
    ConPTY erhalten bleibt.

    Alle Aufzeichnungen landen im Benutzerprofil, also neben dem Tageslog des
    Laufs. Der Zeitstempel folgt dem Tageslog (Jahr-Monat-Tag_Stunde-Minute);
    ist der Name in derselben Minute belegt, werden Sekunden und bei Bedarf
    ein Zaehler ergaenzt. Die Dateien eines Laufs tragen denselben Stempel.

.PARAMETER PS5
    Kindprozess ist Windows PowerShell 5.1.

.PARAMETER PS7
    Kindprozess ist PowerShell 7.

.PARAMETER Elevated
    Die Start-Shell muss erhoeht sein.

.PARAMETER Unelevated
    Die Start-Shell darf nicht erhoeht sein.

.PARAMETER Recorder
    ConPTY (Standard) oder Plain.

.PARAMETER Source
    Repo (Standard) nutzt Scripts\WinMaintenance.ps1, Deploy nutzt die
    Einzeldatei-Fassung Deploy\WinMaintenance.ps1 (Arbeitsverzeichnis Deploy).

.PARAMETER Columns
    Startbreite der ConPTY-Pseudo-Konsole in Spalten (40-500), nur gemeinsam
    mit -Rows. Die Startgroesse bleibt aktiv, bis sich das sichtbare Fenster
    tatsaechlich aendert; danach folgt der Recorder wieder dem Fenster.
    Ohne -Columns/-Rows/-RandomSize startet die Pseudo-Konsole in der
    aktuellen Fenstergroesse (Rueckfall 120 Spalten x 30 Zeilen).

.PARAMETER Rows
    Startzeilen der ConPTY-Pseudo-Konsole (10-200), nur gemeinsam mit
    -Columns.

.PARAMETER RandomSize
    Zieht bei jedem Aufruf eine neue Startgroesse: 100-140 Spalten, 25-39
    Zeilen. Nicht gemeinsam mit -Columns/-Rows. Bei Plain-Aufzeichnung ohne
    Wirkung.

.PARAMETER UseSavedConfig
    Reicht -UseSavedConfig an WinMaintenance weiter.

.PARAMETER ScriptArgument
    Weitere Argumente fuer WinMaintenance, z. B. -SkipElevation oder -AllSteps.

.PARAMETER PythonPath
    Python-Interpreter mit pywinpty. Ohne Angabe wird der Interpreter des
    OpenCode-Environments verwendet; fehlt er, der erste python aus PATH.

.PARAMETER NoWait
    Kein Read-Host am Ende; der Exit-Code wird nur ausgegeben.

.PARAMETER DryRun
    Zeigt Szenario, gewaehlten Recorder und Kommandozeile, ohne zu starten.

.EXAMPLE
    & '.\Tools\Start-RecordedRun.ps1' -PS7 -Elevated

.EXAMPLE
    & '.\Tools\Start-RecordedRun.ps1' -PS5 -Unelevated

.EXAMPLE
    & '.\Tools\Start-RecordedRun.ps1' -PS7 -Elevated -Recorder Plain -UseSavedConfig -NoWait

.EXAMPLE
    & '.\Tools\Start-RecordedRun.ps1' -PS5 -Unelevated -ScriptArgument '-SkipElevation'

.EXAMPLE
    & '.\Tools\Start-RecordedRun.ps1' -PS7 -Elevated -Source Deploy

.EXAMPLE
    & '.\Tools\Start-RecordedRun.ps1' -PS5 -Elevated -Columns 140 -Rows 40

.EXAMPLE
    & '.\Tools\Start-RecordedRun.ps1' -PS7 -Unelevated -RandomSize
#>
[CmdletBinding()]
param(
    [switch]$PS5,

    [switch]$PS7,

    [switch]$Elevated,

    [switch]$Unelevated,

    [ValidateSet('ConPTY', 'Plain')]
    [string]$Recorder = 'ConPTY',

    [ValidateSet('Repo', 'Deploy')]
    [string]$Source = 'Repo',

    [ValidateRange(0, 500)]
    [int]$Columns = 0,

    [ValidateRange(0, 200)]
    [int]$Rows = 0,

    [switch]$RandomSize,

    [switch]$UseSavedConfig,

    [string[]]$ScriptArgument = @(),

    [string]$PythonPath,

    [switch]$NoWait,

    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

function Get-RecordingStamp {
    <#
    .SYNOPSIS
        Liefert einen freien Zeitstempel fuer eine Gruppe von Aufzeichnungsdateien.

    .DESCRIPTION
        Der Stempel folgt dem Tageslog: Minutenaufloesung
        (yyyy-MM-dd_HH-mm), bei belegtem Namen Sekunden und danach ein
        Zaehler. Geprueft wird die ganze Gruppe, damit die Dateien eines
        Laufs zusammenbleiben und keine vorhandene Aufnahme ueberschrieben
        wird.

    .OUTPUTS
        System.String mit dem freien Zeitstempel.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory,

        [Parameter(Mandatory = $true)]
        [string[]]$NamePrefix,

        [string]$Extension = '.log'
    )

    $now = Get-Date
    for ($index = 0; $index -lt 1000; $index++) {
        if ($index -eq 0) {
            $stamp = $now.ToString('yyyy-MM-dd_HH-mm')
        }
        elseif ($index -eq 1) {
            $stamp = $now.ToString('yyyy-MM-dd_HH-mm-ss')
        }
        else {
            $stamp = '{0}_{1}' -f $now.ToString('yyyy-MM-dd_HH-mm-ss'), $index
        }

        $occupied = $false
        foreach ($prefix in $NamePrefix) {
            $candidate = Join-Path -Path $Directory -ChildPath ('{0}_{1}{2}' -f $prefix, $stamp, $Extension)
            if (Test-Path -LiteralPath $candidate) {
                $occupied = $true
                break
            }
        }

        if (-not $occupied) {
            return $stamp
        }
    }

    throw "Fuer '$Directory' wurde kein freier Aufzeichnungsname gefunden."
}

function Invoke-PlainRecording {
    <#
    .SYNOPSIS
        Zeichnet einen Lauf ohne ConPTY auf (Kindprozess mit umgeleiteten Streams).
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$EnginePath,

        [Parameter(Mandatory = $true)]
        [string[]]$Arguments,

        [Parameter(Mandatory = $true)]
        [string]$LogDirectory,

        [Parameter(Mandatory = $true)]
        [string]$WorkingDirectory,

        [Parameter(Mandatory = $true)]
        [string]$EngineLabel,

        [Parameter(Mandatory = $true)]
        [string]$ContextLabel
    )

    $stamp = Get-RecordingStamp -Directory $LogDirectory -NamePrefix @(
        'WinMaintenance-Mitschnitt-Console'
        'WinMaintenance-Mitschnitt-StdOut'
        'WinMaintenance-Mitschnitt-StdErr'
        'WinMaintenance-Mitschnitt-Metadaten'
    )
    $consoleLog = Join-Path $LogDirectory "WinMaintenance-Mitschnitt-Console_${stamp}.log"
    $stdoutLog = Join-Path $LogDirectory "WinMaintenance-Mitschnitt-StdOut_${stamp}.log"
    $stderrLog = Join-Path $LogDirectory "WinMaintenance-Mitschnitt-StdErr_${stamp}.log"
    $metaLog = Join-Path $LogDirectory "WinMaintenance-Mitschnitt-Metadaten_${stamp}.log"

    function Write-ConsoleLog {
        param([string]$Line)

        Write-Host $Line
        Add-Content -LiteralPath $consoleLog -Value $Line -Encoding utf8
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

    $started = Get-Date
    $argumentText = $Arguments -join ' '

    $metaLines = @(
        'Recorder         : Plain'
        "Start            : $($started.ToString('o'))"
        "Rechner          : $env:COMPUTERNAME"
        "Benutzer         : $([Security.Principal.WindowsIdentity]::GetCurrent().Name)"
        "PowerShell       : $EngineLabel"
        "Engine           : $EnginePath"
        "Kontext          : $ContextLabel"
        "Arbeitsverzeich. : $WorkingDirectory"
        "Argumente        : $argumentText"
        "Konsolenlog      : $consoleLog"
        "Stdout           : $stdoutLog"
        "Stderr           : $stderrLog"
    )
    [IO.File]::WriteAllText($metaLog, ($metaLines -join "`r`n") + "`r`n", (New-Object Text.UTF8Encoding $true))

    Write-ConsoleLog "=== Start: $($started.ToString('o')) ==="
    Write-ConsoleLog "Engine: $EngineLabel; Kontext: $ContextLabel; Aufzeichnung: Plain (keine TUI)"
    Write-ConsoleLog "Kommando: $argumentText"
    Write-ConsoleLog "Rohdaten: $stdoutLog"
    Write-ConsoleLog "          $stderrLog"
    Write-ConsoleLog ''

    # Argumente fuer Start-Process: Werte mit Leerzeichen werden gekapselt.
    $startArguments = @($Arguments | ForEach-Object {
            if ([string]$_ -match '\s') { '"' + ([string]$_ -replace '"', '\"') + '"' } else { [string]$_ }
        })

    $process = $null
    $outJob = $null
    $errJob = $null
    $logJob = $null
    try {
        $process = Start-Process -FilePath $EnginePath -ArgumentList $startArguments `
            -WorkingDirectory $WorkingDirectory -NoNewWindow -PassThru `
            -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog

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

        $activeLog = $null
        for ($i = 0; $i -lt 100 -and -not $activeLog; $i++) {
            if ($process.HasExited) {
                break
            }
            # Nur die Logdatei dieses Laufs: CreationTime verhindert, dass
            # ein fremder, noch aktiver Lauf mitgespiegelt wird.
            $activeLog = Get-ChildItem -LiteralPath $env:USERPROFILE -Filter 'WinMaintenance_*.log' -File -ErrorAction SilentlyContinue |
                Where-Object { $_.LastWriteTime -ge $started.AddMinutes(-2) -and $_.CreationTime -ge $started.AddSeconds(-5) } |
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
        Write-ConsoleLog ''
        Write-ConsoleLog "=== Ende: $($ended.ToString('o')), ExitCode=$($process.ExitCode), Dauer=${seconds}s ==="
        Add-Content -LiteralPath $metaLog -Value ("Ende             : $($ended.ToString('o'))") -Encoding utf8
        Add-Content -LiteralPath $metaLog -Value ("ExitCode         : $($process.ExitCode)") -Encoding utf8
        Add-Content -LiteralPath $metaLog -Value ("Dauer (s)        : $seconds") -Encoding utf8

        return [int]$process.ExitCode
    }
    catch {
        $ended = Get-Date
        Write-ConsoleLog ''
        Write-ConsoleLog "=== Fehler: $($_.Exception.Message) ==="
        Add-Content -LiteralPath $metaLog -Value ("Ende (Fehler)    : $($ended.ToString('o'))") -Encoding utf8
        Add-Content -LiteralPath $metaLog -Value ("Fehler           : $($_.Exception.Message)") -Encoding utf8
        throw
    }
    finally {
        foreach ($job in @($outJob, $errJob, $logJob)) {
            if ($null -ne $job) {
                Stop-Job -Job $job -ErrorAction SilentlyContinue
                Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
            }
        }
        if ($null -ne $process) {
            $process.Dispose()
        }
    }
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$deployRoot = Join-Path $repoRoot 'Deploy'
$scriptPath = if ($Source -eq 'Deploy') {
    Join-Path $deployRoot 'WinMaintenance.ps1'
}
else {
    Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
}
$workingDirectory = if ($Source -eq 'Deploy') { $deployRoot } else { $repoRoot }
$recorderPath = Join-Path $PSScriptRoot 'ConPTY-Recorder.py'
$logDirectory = $env:USERPROFILE
if ([string]::IsNullOrWhiteSpace($logDirectory)) {
    throw 'Benutzerprofil (USERPROFILE) ist nicht gesetzt; der Zielordner fuer die Aufzeichnung fehlt.'
}

if ($PS5 -and $PS7) {
    throw 'Bitte entweder -PS5 oder -PS7 angeben, nicht beides.'
}
if ($Elevated -and $Unelevated) {
    throw 'Bitte entweder -Elevated oder -Unelevated angeben, nicht beides.'
}
$explicitSize = ($Columns -gt 0) -or ($Rows -gt 0)
if (($Columns -gt 0) -ne ($Rows -gt 0)) {
    throw 'Bitte -Columns und -Rows nur gemeinsam angeben.'
}
if ($explicitSize) {
    if ($Columns -lt 40 -or $Columns -gt 500) {
        throw '-Columns muss zwischen 40 und 500 liegen.'
    }
    if ($Rows -lt 10 -or $Rows -gt 200) {
        throw '-Rows muss zwischen 10 und 200 liegen.'
    }
}
if ($RandomSize -and $explicitSize) {
    throw 'Bitte entweder -RandomSize oder -Columns/-Rows angeben, nicht beides.'
}
$sizeRequested = $explicitSize -or $RandomSize
$sizeIsRandom = $false
if ($RandomSize) {
    $Columns = Get-Random -Minimum 100 -Maximum 141
    $Rows = Get-Random -Minimum 25 -Maximum 40
    $explicitSize = $true
    $sizeIsRandom = $true
}
if (-not (Test-Path -LiteralPath $scriptPath)) {
    throw "Wartungsskript nicht gefunden: $scriptPath"
}

# ------------------------------------------------------------
# Engine des Kindprozesses
# ------------------------------------------------------------
$currentIsCore = ($PSVersionTable.PSEdition -eq 'Core')
$targetIsCore = if ($PS7) { $true } elseif ($PS5) { $false } else { $currentIsCore }

if ($targetIsCore) {
    if ($currentIsCore) {
        $enginePath = (Get-Process -Id $PID).Path
        if ([string]::IsNullOrWhiteSpace($enginePath) -or (Split-Path -Leaf $enginePath) -ne 'pwsh.exe') {
            $enginePath = Join-Path $PSHOME 'pwsh.exe'
        }
    }
    else {
        $pwshCommand = Get-Command -Name 'pwsh' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $pwshCommand) {
            $enginePath = $pwshCommand.Source
        }
        else {
            $enginePath = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
        }
    }
    $engineLabel = 'PowerShell 7'
}
else {
    $enginePath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $engineLabel = 'Windows PowerShell 5.1'
}

if (-not (Test-Path -LiteralPath $enginePath)) {
    throw "PowerShell-Engine nicht gefunden: $enginePath"
}

# ------------------------------------------------------------
# Rechtekontext der Start-Shell: pruefen, nicht umschalten
# ------------------------------------------------------------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$expectedAdmin = if ($Elevated) { $true } elseif ($Unelevated) { $false } else { $isAdmin }
$contextLabel = if ($expectedAdmin) { 'erhoeht' } else { 'nicht erhoeht' }
$contextMatches = ($expectedAdmin -eq $isAdmin)

if (-not $contextMatches -and -not $DryRun) {
    if ($expectedAdmin) {
        throw "Bitte den Starter in einer erhoehten $engineLabel-Shell ausfuehren (z. B. Start-Process pwsh -Verb RunAs)."
    }
    throw 'Bitte den Starter in einer nicht erhoehten Shell ausfuehren; ein Kind einer erhoehten Shell ist ebenfalls erhoeht.'
}

# ------------------------------------------------------------
# Recorder waehlen (ConPTY mit automatischem Rueckfall auf Plain)
# ------------------------------------------------------------
$pythonAvailable = $false
$winptyAvailable = $false
$fallbackReason = ''
$selectedRecorder = $Recorder

if ($Recorder -eq 'ConPTY') {
    if ([string]::IsNullOrWhiteSpace($PythonPath)) {
        $defaultPython = 'C:\ProgramData\anaconda3\envs\OpenCode\python.exe'
        if (Test-Path -LiteralPath $defaultPython) {
            $PythonPath = $defaultPython
        }
        else {
            $pythonCommand = Get-Command -Name 'python' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($null -ne $pythonCommand) {
                $PythonPath = $pythonCommand.Source
            }
        }
    }
    $pythonAvailable = (-not [string]::IsNullOrWhiteSpace($PythonPath)) -and (Test-Path -LiteralPath $PythonPath)

    if (-not (Test-Path -LiteralPath $recorderPath)) {
        $selectedRecorder = 'Plain'
        $fallbackReason = "ConPTY-Recorder fehlt: $recorderPath"
    }
    elseif (-not $pythonAvailable) {
        $selectedRecorder = 'Plain'
        $fallbackReason = 'Python mit pywinpty nicht gefunden.'
    }
    else {
        try {
            & $PythonPath -c 'import winpty' *> $null
            $winptyAvailable = ($LASTEXITCODE -eq 0)
        }
        catch {
            $winptyAvailable = $false
        }
        if (-not $winptyAvailable) {
            $selectedRecorder = 'Plain'
            $fallbackReason = "pywinpty ist in $PythonPath nicht verfuegbar."
        }
    }
}

if ($selectedRecorder -eq 'Plain') {
    $plainWarning = 'Aufzeichnung ohne ConPTY: keine TUI, keine Tastatureingaben; es gelten die gespeicherte Konfiguration bzw. die Standardwerte.'
    if (-not [string]::IsNullOrWhiteSpace($fallbackReason)) {
        Write-Host "ConPTY nicht verfuegbar ($fallbackReason) - $plainWarning" -ForegroundColor Yellow
    }
    else {
        Write-Host $plainWarning -ForegroundColor Yellow
    }
    if ($sizeRequested) {
        Write-Host 'Die Startgroesse (-Columns/-Rows/-RandomSize) wirkt nur mit ConPTY und entfaellt bei Plain.' -ForegroundColor Yellow
    }
}

New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null

# ------------------------------------------------------------
# Kindargumente fuer WinMaintenance
# ------------------------------------------------------------
$maintenanceArguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $scriptPath)
if ($UseSavedConfig) {
    $maintenanceArguments += '-UseSavedConfig'
}
# Eine nicht erhoehte Start-Shell verhindert den UAC-Selbstneustart von
# WinMaintenance, damit der gesamte Lauf durch die ConPTY-Aufzeichnung laeuft.
if (-not $isAdmin -and ($ScriptArgument -notcontains '-SkipElevation')) {
    $maintenanceArguments += '-SkipElevation'
}
$maintenanceArguments += $ScriptArgument

if ($DryRun) {
    $sizeDisplay = if ($selectedRecorder -ne 'ConPTY') {
        'entfaellt (Plain-Aufzeichnung hat keine TUI)'
    }
    elseif ($sizeIsRandom) {
        "$($Columns)x$($Rows) Spalten x Zeilen (zufaellig, Startgroesse; Fenster-Resize folgt weiter)"
    }
    elseif ($explicitSize) {
        "$($Columns)x$($Rows) Spalten x Zeilen (Startgroesse; Fenster-Resize folgt weiter)"
    }
    else {
        'automatisch (aktuelles Fenster, Rueckfall 120 Spalten x 30 Zeilen)'
    }
    $sizeArguments = if ($selectedRecorder -eq 'ConPTY' -and $explicitSize) { " --cols $Columns --rows $Rows" } else { '' }

    Write-Output "Szenario    : $engineLabel, $contextLabel"
    Write-Output "Kontext     : $(if ($contextMatches) { 'passt' } else { 'weicht ab (nur DryRun)' })"
    Write-Output "Quelle      : $Source ($scriptPath)"
    Write-Output "Recorder    : $selectedRecorder"
    if (-not [string]::IsNullOrWhiteSpace($fallbackReason)) {
        Write-Output "Rueckfall   : $fallbackReason"
    }
    Write-Output "Engine      : $enginePath"
    Write-Output "Logordner   : $logDirectory"
    Write-Output "Groesse     : $sizeDisplay"
    if ($selectedRecorder -eq 'ConPTY') {
        Write-Output "Dateien     : WinMaintenance-ConPTY_<Stempel>.log, WinMaintenance-ConPTY-RawANSI_<Stempel>.log"
        Write-Output "Kommando    : `"$PythonPath`" `"$recorderPath`" --log-dir `"$logDirectory`" --cwd `"$workingDirectory`"$sizeArguments -- `"$enginePath`" $($maintenanceArguments -join ' ')"
    }
    else {
        Write-Output "Dateien     : WinMaintenance-Mitschnitt-{Console,StdOut,StdErr,Metadaten}_<Stempel>.log"
        Write-Output "Kommando    : `"$enginePath`" $($maintenanceArguments -join ' ')"
    }
    exit 0
}

# ------------------------------------------------------------
# Aufzeichnung starten
# ------------------------------------------------------------
$exitCode = 0
$modulePathRemoved = $false
$savedModulePath = $env:PSModulePath

# Weicht die Zielengine von der Start-Shell ab, ohne geerbten Modulpfad
# starten; das Kind baut dann seinen eigenen Standard auf.
if ($targetIsCore -ne $currentIsCore) {
    Remove-Item Env:\PSModulePath -ErrorAction SilentlyContinue
    $modulePathRemoved = $true
}

try {
    if ($selectedRecorder -eq 'ConPTY') {
        $childArguments = @($enginePath) + $maintenanceArguments
        $recorderArguments = @($recorderPath, '--log-dir', $logDirectory, '--cwd', $workingDirectory)
        if ($explicitSize) {
            $recorderArguments += @('--cols', [string]$Columns, '--rows', [string]$Rows)
        }
        $recorderArguments += @('--') + $childArguments
        Write-Host "ConPTY-Recorder startet: $engineLabel, $contextLabel" -ForegroundColor Cyan
        if ($explicitSize) {
            $sizeKind = if ($sizeIsRandom) { 'zufaellige Startgroesse' } else { 'Startgroesse' }
            Write-Host "Groesse: $($Columns)x$($Rows) Spalten x Zeilen ($sizeKind; Fenster-Resize folgt weiter)" -ForegroundColor Cyan
        }
        & $PythonPath @recorderArguments
        $exitCode = $LASTEXITCODE
    }
    else {
        $exitCode = Invoke-PlainRecording -EnginePath $enginePath -Arguments $maintenanceArguments -LogDirectory $logDirectory -WorkingDirectory $workingDirectory -EngineLabel $engineLabel -ContextLabel $contextLabel
    }
}
finally {
    if ($modulePathRemoved) {
        $env:PSModulePath = $savedModulePath
    }
}

Write-Host ''
Write-Host "Aufzeichnung beendet, ExitCode=$exitCode" -ForegroundColor Cyan

if (-not $NoWait) {
    Read-Host 'Enter zum Schliessen'
}
exit $exitCode
