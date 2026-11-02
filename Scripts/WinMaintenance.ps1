<#
.SYNOPSIS
    Vollautomatisches Windows-Wartungsframework.

.DESCRIPTION
    Fuehrt die komplette Windows-Wartung in einem einzigen Lauf aus:

    - Datentraegerbereinigung (inkl. Systemdateien)
    - Temporaere Verzeichnisse leeren (Dienste, UWP,
      Windows-Update-Cache, Absturzabbilder)
    - Systemdateireparatur (SFC -> DISM -> SFC)
    - Defragmentierung (nur HDDs)
    - Chocolatey-Paketupdates (laeuft im erhoehten Kontext)
    - CLI-Tools aktualisieren (opencode, pi, llmfit; laeuft im Benutzerkontext)
    - Conda-Update (laeuft im Benutzerkontext)
    - Entwickler-Caches leeren (pip, NuGet; laeuft im Benutzerkontext)
    - Ubuntu-Update (WSL, apt-get ueber sudo)
    - Windows Update
    - Defender-Signaturupdate + Schnellscan
    - Microsoft Store Updates (laeuft im Benutzerkontext)
    - Abschlussmeldung (laeuft im Benutzerkontext)
    - Logdatei 'WinMaintenance_YYYY-MM-DD.log' im Benutzerprofil
    - EventLog-Logging
    - Fehlerbehandlung
    - Zeitmessung
    - Statusausgabe je Schritt mit Dauer und Exit-Code
    - Exit-Codes

    Die einzelnen Wartungsschritte sind als Funktionen im Modul WinMaintenance
    implementiert. Dieses Skript steuert nur die Reihenfolge, die
    Fehlerbehandlung und die Exit-Codes.

.NOTES
    Author:   Michael Erfurth
    Created:  19.06.2026
    Modified: 26.10.2026
    Version:  0.14.0

    Das Skript kann ohne oder mit erhoehten Rechten gestartet werden. Fehlt
    die Erhoehung, startet es sich selbst per UAC neu und uebernimmt den
    Exit-Code des erhoehten Laufs.
    Die Exit-Codes 1 bis 13 entsprechen der Position des fehlgeschlagenen
    Schritts, 14 steht fuer eine abgebrochene oder fehlgeschlagene Erhoehung
    (Tabelle in README.md).
#>
#Requires -Version 5.1

$ErrorActionPreference = "Stop"
$ExitCode = 0

# ------------------------------------------------------------
# Rechtepruefung: bei Bedarf selbst erhoeht neu starten
# ------------------------------------------------------------
$isElevated = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isElevated -and $env:WINMAINTENANCE_TEST_NO_ELEVATION -ne '1') {
    Write-Host "Administratorrechte erforderlich - starte das Skript erhoeht neu (UAC)..." -ForegroundColor Yellow
    try {
        $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $elevatedArguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
        $elevatedProcess = Start-Process -FilePath $powerShellPath -ArgumentList $elevatedArguments -WorkingDirectory $PSScriptRoot -Verb RunAs -Wait -PassThru
        exit $elevatedProcess.ExitCode
    }
    catch {
        Write-Host "Erhoehung abgebrochen oder fehlgeschlagen: $($_.Exception.Message)" -ForegroundColor Red
        exit 14
    }
}

# ------------------------------------------------------------
# Modul laden
# ------------------------------------------------------------
$moduleManifest = Join-Path $PSScriptRoot '..\WinMaintenance\WinMaintenance.psd1'
Import-Module $moduleManifest -Force

# ------------------------------------------------------------
# WSL-sudo-Passwort frueh pruefen (UAC ist bereits bestaetigt)
# ------------------------------------------------------------
try {
    $wslCredential = Confirm-WslSudoCredential
    if ($wslCredential.Success) {
        Write-Host "WSL-sudo-Passwort: $($wslCredential.Message)" -ForegroundColor Green
    }
    else {
        Write-Host "WSL-sudo-Passwort: $($wslCredential.Message) Der WSL-Schritt wird ggf. uebersprungen." -ForegroundColor Yellow
    }
}
catch {
    Write-Host "WSL-sudo-Passwort konnte nicht geprueft werden: $($_.Exception.Message)" -ForegroundColor Yellow
}

# ------------------------------------------------------------
# Hilfsfunktion: Skript im Benutzerkontext ausfuehren
# ------------------------------------------------------------
function Invoke-UserContextScript {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptPath,

        [Parameter(Mandatory = $true)]
        [string]$LogFile
    )

    $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

    # Testmodus: im aktuellen Prozess ausfuehren, damit die Mocks greifen.
    if ($env:WINMAINTENANCE_TEST_CONTEXT -eq 'Current') {
        try {
            & $ScriptPath
            return 0
        }
        catch {
            $_ | Out-String | Add-Content -LiteralPath $LogFile -Encoding UTF8
            return 1
        }
    }

    # Nicht erhoeht: direkt im Benutzerkontext starten.
    if (-not $isElevated) {
        & $powerShellPath -NoProfile -ExecutionPolicy Bypass -File $ScriptPath *> $LogFile
        return $LASTEXITCODE
    }

    # Erhoeht: ueber eine temporaere Aufgabe de-elevieren.
    $module = Get-Module -Name 'WinMaintenance'
    return & $module {
        param($PowerShellPath, $Path, $Log)
        Invoke-UnelevatedCommand -FilePath $PowerShellPath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Path) -LogFile $Log -WorkingDirectory $env:USERPROFILE
    } $powerShellPath $ScriptPath $LogFile
}

# ------------------------------------------------------------
# Sitzung starten (EventLog-Quelle, Logverzeichnis, Gesamtstoppuhr)
# ------------------------------------------------------------
$session = Start-WindowsMaintenance
Write-Host "=== Windows Vollwartung gestartet ===" -ForegroundColor Cyan
Write-Host "Logdatei: $($session.LogPath)" -ForegroundColor Gray

# ------------------------------------------------------------
# Fortschrittsanzeige: zwei Balken (Gesamt und aktueller Schritt)
# ------------------------------------------------------------
# Erwartete Dauer je Schritt in Minuten (Durchschnittswerte aus den
# Tageslogs, ohne Ausreisser). Sie gewichten den Gesamtbalken und dienen als
# Schaetzung fuer den Zeitfortschritt des aktuellen Schritts.
$stepExpectedMinutes = @{
    'Datentraegerbereinigung' = 6.52
    'SFC (erste Runde)' = 4.99
    'DISM RestoreHealth' = 14.34
    'SFC (zweite Runde)' = 1.01
    'Defragmentierung' = 0.86
    'Chocolatey Upgrade' = 1.74
    'CLI-Tools aktualisieren' = 1.11
    'Conda Update' = 0.51
    'Entwickler-Caches leeren' = 0.04
    'Ubuntu-Update (WSL)' = 0.18
    'Windows Update' = 1.45
    'Defender Update + Schnellscan' = 2.25
    'Microsoft Store Updates' = 0.22
}

$totalExpectedSeconds = 0
foreach ($minutes in $stepExpectedMinutes.Values) {
    $totalExpectedSeconds += $minutes * 60
}

# Zaehler fuer die Statuszeile des Gesamtbalkens.
$script:stepCounter = 0

# Fortschrittsanzeige nur in einer interaktiven Konsole sinnvoll; bei
# Umleitung (Task Scheduler, CI) bleibt sie aus.
$progressEnabled = $false
if ($env:WINMAINTENANCE_TEST_NO_PROGRESS -ne '1' -and $Host.Name -eq 'ConsoleHost') {
    try {
        $progressEnabled = -not [Console]::IsOutputRedirected
    }
    catch {
        $progressEnabled = $false
    }
}

& (Get-Module -Name 'WinMaintenance') {
    param($Enabled, $TotalSeconds, $StepCount)
    $script:ProgressState = [pscustomobject]@{
        Enabled = $Enabled
        TotalExpectedSeconds = $TotalSeconds
        CompletedSeconds = 0
        CurrentExpectedSeconds = 0
        StepStart = $null
        StepPercent = -1
        StepName = ''
        StepIndex = 0
        StepCount = $StepCount
    }
} $progressEnabled $totalExpectedSeconds $stepExpectedMinutes.Count

# ------------------------------------------------------------
# Hilfsfunktion: fuehrt einen Schritt aus und liefert den Schritt-Exit-Code
# ------------------------------------------------------------
function Invoke-MaintenanceStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DisplayName,

        [Parameter(Mandatory = $true)]
        [scriptblock]$Action,

        [Parameter(Mandatory = $true)]
        [int]$StepExitCode
    )

    Write-Host "`n>>> Starte: $DisplayName" -ForegroundColor Yellow
    $stepStopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    $script:stepCounter = $script:stepCounter + 1
    $expectedMinutes = 2
    if ($stepExpectedMinutes.ContainsKey($DisplayName)) {
        $expectedMinutes = $stepExpectedMinutes[$DisplayName]
    }
    $module = Get-Module -Name 'WinMaintenance'
    & $module {
        param($Name, $Seconds, $Index)
        Write-MaintenanceProgress -StepName $Name -ExpectedSeconds $Seconds -StepIndex $Index
    } $DisplayName ($expectedMinutes * 60) $script:stepCounter

    try {
        & $Action | Out-Null
        $stepStopwatch.Stop()
        $seconds = [math]::Round($stepStopwatch.Elapsed.TotalSeconds, 1)
        & $module { Write-MaintenanceProgress -CompleteStep }
        Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = 0" -ForegroundColor Green
        return 0
    }
    catch {
        $stepStopwatch.Stop()
        $seconds = [math]::Round($stepStopwatch.Elapsed.TotalSeconds, 1)
        & $module { Write-MaintenanceProgress -CompleteStep }
        Write-Host "$DisplayName fehlgeschlagen: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = $StepExitCode" -ForegroundColor Red
        return $StepExitCode
    }
}

# ============================================================
# 1. Datentraegerbereinigung - inkl. Systemdateien und temporaerer
#    Verzeichnisse (Exit-Code 1)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Datentraegerbereinigung' -StepExitCode 1 -Action {
    Invoke-DiskCleanup
    Clear-TempDirectory -SkipStepLog
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 2. SFC (erste Runde) - prueft und repariert Systemdateien (Exit-Code 2)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'SFC (erste Runde)' -StepExitCode 2 -Action {
    Invoke-SfcScan -StepName 'SFC (erste Runde)' -ErrorEventId 9100
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 3. DISM - repariert den Komponentenstore (WinSxS, Exit-Code 3)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'DISM RestoreHealth' -StepExitCode 3 -Action {
    Repair-ComponentStore
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 4. SFC (zweite Runde) - nutzt reparierten Komponentenstore (Exit-Code 4)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'SFC (zweite Runde)' -StepExitCode 4 -Action {
    Invoke-SfcScan -StepName 'SFC (zweite Runde)' -ErrorEventId 9300
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 5. Defragmentierung - nur HDDs, SSDs werden uebersprungen
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Defragmentierung' -StepExitCode 5 -Action {
    Optimize-Drive
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 6. Chocolatey - aktualisiert alle Pakete
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Chocolatey Upgrade' -StepExitCode 6 -Action {
    Update-ChocolateyPackage
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 7. CLI-Tools aktualisieren - opencode, pi, llmfit (Exit-Code 7)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'CLI-Tools aktualisieren' -StepExitCode 7 -Action {
    Update-CliTool
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 8. Conda - aktualisiert Conda selbst (laeuft im Benutzerkontext, Exit-Code 8)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Conda Update' -StepExitCode 8 -Action {
    Update-CondaPackage
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 9. Entwickler-Caches leeren - pip, NuGet (Exit-Code 9)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Entwickler-Caches leeren' -StepExitCode 9 -Action {
    Clear-DevCache
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 10. Ubuntu-Update (WSL) - apt-get in der WSL-Distribution (Exit-Code 10)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Ubuntu-Update (WSL)' -StepExitCode 10 -Action {
    Update-WslDistribution
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 11. Windows Update - OS-Updates installieren (Exit-Code 11)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Windows Update' -StepExitCode 11 -Action {
    Install-PendingWindowsUpdate
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 12. Defender - Signaturen + Schnellscan (Exit-Code 12)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Defender Update + Schnellscan' -StepExitCode 12 -Action {
    Invoke-DefenderMaintenance
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 13. Microsoft Store Updates (Benutzerkontext, Exit-Code 13)
# 14. Zusammenfassung (Benutzerkontext, meldet den Gesamt-Exit-Code)
# ============================================================
$session.Stopwatch.Stop()
$elapsedTicks = $session.Stopwatch.Elapsed.Ticks
$elapsed = $session.Stopwatch.Elapsed

$userContextDirectory = Join-Path $env:TEMP ('WinMaintenance_User_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $userContextDirectory -Force | Out-Null
$userSummaryFile = Join-Path $userContextDirectory 'summary.txt'
$userSummaryTimeFile = Join-Path $userContextDirectory 'summarytime.txt'
$userExitCodeFile = Join-Path $userContextDirectory 'exitcode.txt'
$userStoreExitFile = Join-Path $userContextDirectory 'storeexit.txt'
$userChildLog = Join-Path $userContextDirectory 'child.log'
$userChildScript = Join-Path $userContextDirectory 'final.ps1'

$userContextManifest = (Resolve-Path (Join-Path $PSScriptRoot '..\WinMaintenance\WinMaintenance.psd1')).Path

# Einfache Anfuehrungszeichen fuer die Uebergabe in das Kindskript escapen.
$escapedManifest = $userContextManifest.Replace("'", "''")
$escapedDailyLog = $session.LogPath.Replace("'", "''")
$escapedSummaryFile = $userSummaryFile.Replace("'", "''")
$escapedSummaryTimeFile = $userSummaryTimeFile.Replace("'", "''")
$escapedExitCodeFile = $userExitCodeFile.Replace("'", "''")
$escapedStoreExitFile = $userStoreExitFile.Replace("'", "''")

$childText = @"
`$ErrorActionPreference = 'Stop'
Import-Module '$escapedManifest' -Force

`$storeExit = 0
try {
    Update-StoreApplication -LogPath '$escapedDailyLog'
}
catch {
    `$storeExit = 13
    [IO.File]::AppendAllText('$escapedDailyLog', (`$_ | Out-String), (New-Object Text.UTF8Encoding `$true))
}

`$finalExit = if (`$storeExit -ne 0) { `$storeExit } else { $ExitCode }
Set-Content -LiteralPath '$escapedExitCodeFile' -Value `$finalExit -Encoding Ascii
Set-Content -LiteralPath '$escapedStoreExitFile' -Value `$storeExit -Encoding Ascii

`$summaryStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
`$summary = Stop-WindowsMaintenance -Elapsed ([TimeSpan]::FromTicks($elapsedTicks)) -ExitCode `$finalExit -LogPath '$escapedDailyLog'
`$summaryStopwatch.Stop()
Set-Content -LiteralPath '$escapedSummaryTimeFile' -Value (`$summaryStopwatch.Elapsed.TotalSeconds.ToString([Globalization.CultureInfo]::InvariantCulture)) -Encoding Ascii
Set-Content -LiteralPath '$escapedSummaryFile' -Value `$summary -Encoding UTF8
"@

[IO.File]::WriteAllText($userChildScript, $childText, (New-Object Text.UTF8Encoding $true))

# Schritt 13: Microsoft Store Updates im Benutzerkontext.
$storeStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
Write-Host "`n>>> Starte: Microsoft Store Updates (Benutzerkontext)" -ForegroundColor Yellow

$script:stepCounter = $script:stepCounter + 1
$module = Get-Module -Name 'WinMaintenance'
& $module {
    param($Index, $Seconds)
    Write-MaintenanceProgress -StepName 'Microsoft Store Updates' -ExpectedSeconds $Seconds -StepIndex $Index
} $script:stepCounter ($stepExpectedMinutes['Microsoft Store Updates'] * 60)

$summary = $null
$storeExitCode = 13
$summarySeconds = $null
try {
    $childExit = Invoke-UserContextScript -ScriptPath $userChildScript -LogFile $userChildLog

    if (Test-Path -LiteralPath $userStoreExitFile) {
        $storeExitCode = [int]((Get-Content -LiteralPath $userStoreExitFile -Raw).Trim())
    }

    if (Test-Path -LiteralPath $userExitCodeFile) {
        $ExitCode = [int]((Get-Content -LiteralPath $userExitCodeFile -Raw).Trim())
    }
    elseif ($childExit -ne 0) {
        $ExitCode = 13
    }

    if (Test-Path -LiteralPath $userSummaryFile) {
        $summary = (Get-Content -LiteralPath $userSummaryFile -Raw).Trim()
    }

    if (Test-Path -LiteralPath $userSummaryTimeFile) {
        $summarySeconds = [double]::Parse(
            (Get-Content -LiteralPath $userSummaryTimeFile -Raw).Trim(),
            [Globalization.CultureInfo]::InvariantCulture)
    }
}
catch {
    Write-Warning "Microsoft Store Update im Benutzerkontext fehlgeschlagen: $($_.Exception.Message)"
    $ExitCode = 13
}
finally {
    Remove-Item -LiteralPath $userContextDirectory -Recurse -Force -ErrorAction SilentlyContinue
}

$storeStopwatch.Stop()
$storeSeconds = [math]::Round($storeStopwatch.Elapsed.TotalSeconds, 1)
& $module { Write-MaintenanceProgress -CompleteStep }
if ($storeExitCode -eq 0) {
    $storeColor = 'Green'
}
else {
    $storeColor = 'Red'
}
Write-Host "Microsoft Store Updates in $storeSeconds Sekunden abgeschlossen, Exit-Code = $storeExitCode" -ForegroundColor $storeColor

# Schritt 14: Zusammenfassung (normalerweise bereits im Benutzerkontext geschrieben).
if (-not $summary) {
    # Fallback: Zusammenfassung/EventID 1999 im aktuellen Kontext schreiben.
    Write-Warning 'Abschlussmeldung wird im erhoehten Kontext geschrieben.'
    $fallbackStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $summary = Stop-WindowsMaintenance -Elapsed $elapsed -ExitCode $ExitCode -LogPath $session.LogPath
    }
    catch {
        $summary = "Vollwartung abgeschlossen in $($elapsed.ToString()). ExitCode=$ExitCode"
        Write-Warning "Zusammenfassung konnte nicht ins EventLog geschrieben werden: $($_.Exception.Message)"
    }
    finally {
        $fallbackStopwatch.Stop()
        $summarySeconds = $fallbackStopwatch.Elapsed.TotalSeconds
    }
}
elseif ($null -eq $summarySeconds) {
    $summarySeconds = 0
}

$summaryRoundedSeconds = [math]::Round([double]$summarySeconds, 1)
if ($ExitCode -eq 0) {
    $summaryColor = 'Green'
}
else {
    $summaryColor = 'Red'
}
Write-Host "Zusammenfassung in $summaryRoundedSeconds Sekunden abgeschlossen, Exit-Code = $ExitCode" -ForegroundColor $summaryColor

Write-Host "`n=== $summary ===" -ForegroundColor Cyan

exit $ExitCode
