<#
.SYNOPSIS
    Vollautomatisches Windows-Wartungsframework.

.DESCRIPTION
    Fuehrt die komplette Windows-Wartung in einem einzigen Lauf aus:

    - Systemdateireparatur (SFC -> DISM -> SFC)
    - Datentraegerbereinigung (inkl. Systemdateien)
    - Defragmentierung (nur HDDs)
    - Chocolatey-Paketupdates (laeuft im erhoehten Kontext)
    - CLI-Tools aktualisieren (llama, opencode; laeuft im Benutzerkontext)
    - Conda-Update (laeuft im Benutzerkontext)
    - Entwickler-Caches leeren (pip, NuGet; laeuft im Benutzerkontext)
    - Defender-Signaturupdate + Schnellscan
    - Windows Update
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
    Version:  0.8.0

    Das Skript kann ohne oder mit erhoehten Rechten gestartet werden. Fehlt
    die Erhoehung, startet es sich selbst per UAC neu und uebernimmt den
    Exit-Code des erhoehten Laufs.
    Die Exit-Codes 1 bis 10, 12 und 13 identifizieren den fehlgeschlagenen
    Wartungsschritt, 11 steht fuer eine abgebrochene oder fehlgeschlagene
    Erhoehung (Tabelle in README.md).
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
        exit 11
    }
}

# ------------------------------------------------------------
# Modul laden
# ------------------------------------------------------------
$moduleManifest = Join-Path $PSScriptRoot '..\WinMaintenance\WinMaintenance.psd1'
Import-Module $moduleManifest -Force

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

    try {
        & $Action | Out-Null
        $stepStopwatch.Stop()
        $seconds = [math]::Round($stepStopwatch.Elapsed.TotalSeconds, 1)
        Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = 0" -ForegroundColor Green
        return 0
    }
    catch {
        $stepStopwatch.Stop()
        $seconds = [math]::Round($stepStopwatch.Elapsed.TotalSeconds, 1)
        Write-Host "$DisplayName fehlgeschlagen: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = $StepExitCode" -ForegroundColor Red
        return $StepExitCode
    }
}

# ============================================================
# 1. SFC (erste Runde) - prueft und repariert Systemdateien
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'SFC (erste Runde)' -StepExitCode 1 -Action {
    Invoke-SfcScan -StepName 'SFC (erste Runde)' -ErrorEventId 9100
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 2. DISM - repariert den Komponentenstore (WinSxS)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'DISM RestoreHealth' -StepExitCode 2 -Action {
    Repair-ComponentStore
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 3. SFC (zweite Runde) - nutzt reparierten Komponentenstore
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'SFC (zweite Runde)' -StepExitCode 3 -Action {
    Invoke-SfcScan -StepName 'SFC (zweite Runde)' -ErrorEventId 9300
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 4. Datentraegerbereinigung - inkl. Systemdateien
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Datentraegerbereinigung' -StepExitCode 4 -Action {
    Invoke-DiskCleanup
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
# 7. CLI-Tools aktualisieren - llama, opencode (Exit-Code 13)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'CLI-Tools aktualisieren' -StepExitCode 13 -Action {
    Update-CliTool
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 8. Conda - aktualisiert Conda selbst (laeuft im Benutzerkontext, Exit-Code 7)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Conda Update' -StepExitCode 7 -Action {
    Update-CondaPackage
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 9. Entwickler-Caches leeren - pip, NuGet (Exit-Code 12)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Entwickler-Caches leeren' -StepExitCode 12 -Action {
    Clear-DevCache
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 10. Defender - Signaturen + Schnellscan (Exit-Code 8)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Defender Update + Schnellscan' -StepExitCode 8 -Action {
    Invoke-DefenderMaintenance
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 11. Windows Update - OS-Updates installieren (Exit-Code 9)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Windows Update' -StepExitCode 9 -Action {
    Install-PendingWindowsUpdate
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 12. Microsoft Store Updates + Abschluss im Benutzerkontext (Exit-Code 10)
# ============================================================
$session.Stopwatch.Stop()
$elapsedTicks = $session.Stopwatch.Elapsed.Ticks
$elapsed = $session.Stopwatch.Elapsed

$userContextDirectory = Join-Path $env:TEMP ('WinMaintenance_User_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $userContextDirectory -Force | Out-Null
$userSummaryFile = Join-Path $userContextDirectory 'summary.txt'
$userExitCodeFile = Join-Path $userContextDirectory 'exitcode.txt'
$userChildLog = Join-Path $userContextDirectory 'child.log'
$userChildScript = Join-Path $userContextDirectory 'final.ps1'

$userContextManifest = (Resolve-Path (Join-Path $PSScriptRoot '..\WinMaintenance\WinMaintenance.psd1')).Path

# Einfache Anfuehrungszeichen fuer die Uebergabe in das Kindskript escapen.
$escapedManifest = $userContextManifest.Replace("'", "''")
$escapedDailyLog = $session.LogPath.Replace("'", "''")
$escapedSummaryFile = $userSummaryFile.Replace("'", "''")
$escapedExitCodeFile = $userExitCodeFile.Replace("'", "''")

$childText = @"
`$ErrorActionPreference = 'Stop'
Import-Module '$escapedManifest' -Force

`$storeExit = 0
try {
    Update-StoreApplication -LogPath '$escapedDailyLog'
}
catch {
    `$storeExit = 10
    [IO.File]::AppendAllText('$escapedDailyLog', (`$_ | Out-String), (New-Object Text.UTF8Encoding `$true))
}

`$finalExit = if (`$storeExit -ne 0) { `$storeExit } else { $ExitCode }
Set-Content -LiteralPath '$escapedExitCodeFile' -Value `$finalExit -Encoding Ascii

`$summary = Stop-WindowsMaintenance -Elapsed ([TimeSpan]::FromTicks($elapsedTicks)) -ExitCode `$finalExit -LogPath '$escapedDailyLog'
Set-Content -LiteralPath '$escapedSummaryFile' -Value `$summary -Encoding UTF8
"@

[IO.File]::WriteAllText($userChildScript, $childText, (New-Object Text.UTF8Encoding $true))

$finalStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
Write-Host "`n>>> Starte: Microsoft Store Updates + Abschluss (Benutzerkontext)" -ForegroundColor Yellow

$summary = $null
try {
    $childExit = Invoke-UserContextScript -ScriptPath $userChildScript -LogFile $userChildLog

    if (Test-Path -LiteralPath $userExitCodeFile) {
        $ExitCode = [int]((Get-Content -LiteralPath $userExitCodeFile -Raw).Trim())
    }
    elseif ($childExit -ne 0) {
        $ExitCode = 10
    }

    if (Test-Path -LiteralPath $userSummaryFile) {
        $summary = (Get-Content -LiteralPath $userSummaryFile -Raw).Trim()
    }
}
catch {
    Write-Warning "Abschluss im Benutzerkontext fehlgeschlagen: $($_.Exception.Message)"
    $ExitCode = 10
}
finally {
    Remove-Item -LiteralPath $userContextDirectory -Recurse -Force -ErrorAction SilentlyContinue
}

if (-not $summary) {
    # Fallback: Zusammenfassung/EventID 1999 im aktuellen Kontext schreiben.
    Write-Warning 'Abschlussmeldung wird im erhoehten Kontext geschrieben.'
    try {
        $summary = Stop-WindowsMaintenance -Elapsed $elapsed -ExitCode $ExitCode -LogPath $session.LogPath
    }
    catch {
        $summary = "Vollwartung abgeschlossen in $($elapsed.ToString()). ExitCode=$ExitCode"
        Write-Warning "Zusammenfassung konnte nicht ins EventLog geschrieben werden: $($_.Exception.Message)"
    }
}

$finalStopwatch.Stop()
$finalSeconds = [math]::Round($finalStopwatch.Elapsed.TotalSeconds, 1)
if ($ExitCode -eq 0) {
    $finalColor = 'Green'
}
else {
    $finalColor = 'Red'
}
Write-Host "Microsoft Store Updates + Abschluss in $finalSeconds Sekunden abgeschlossen, Exit-Code = $ExitCode" -ForegroundColor $finalColor

Write-Host "`n=== $summary ===" -ForegroundColor Cyan

exit $ExitCode
