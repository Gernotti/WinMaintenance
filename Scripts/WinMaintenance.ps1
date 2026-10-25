<#
.SYNOPSIS
    Vollautomatisches Windows-Wartungsframework.

.DESCRIPTION
    Fuehrt die komplette Windows-Wartung in einem einzigen Lauf aus:

    - Systemdateireparatur (SFC -> DISM -> SFC)
    - Datentraegerbereinigung (inkl. Systemdateien)
    - Defragmentierung (nur HDDs)
    - Chocolatey-Paketupdates (laeuft im erhoehten Kontext)
    - Conda-Update (laeuft im Benutzerkontext)
    - Defender-Signaturupdate + Schnellscan
    - Windows Update
    - Microsoft Store Updates
    - EventLog-Logging
    - Fehlerbehandlung
    - Zeitmessung
    - Exit-Codes

    Die einzelnen Wartungsschritte sind als Funktionen im Modul WinMaintenance
    implementiert. Dieses Skript steuert nur die Reihenfolge, die
    Fehlerbehandlung und die Exit-Codes.

.NOTES
    Author:   Michael Erfurth
    Created:  19.06.2026
    Modified: 25.10.2026
    Version:  0.4.0

    Das Skript kann ohne oder mit erhoehten Rechten gestartet werden. Fehlt
    die Erhoehung, startet es sich selbst per UAC neu und uebernimmt den
    Exit-Code des erhoehten Laufs.
    Exit-Codes 1 bis 10 identifizieren den fehlgeschlagenen Wartungsschritt,
    11 steht fuer eine abgebrochene oder fehlgeschlagene Erhoehung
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
        exit 11
    }
}

# ------------------------------------------------------------
# Modul laden
# ------------------------------------------------------------
$moduleManifest = Join-Path $PSScriptRoot '..\WinMaintenance\WinMaintenance.psd1'
Import-Module $moduleManifest -Force

# ------------------------------------------------------------
# Sitzung starten (EventLog-Quelle, Logverzeichnis, Gesamtstoppuhr)
# ------------------------------------------------------------
$session = Start-WindowsMaintenance
Write-Host "=== Windows Vollwartung gestartet ===" -ForegroundColor Cyan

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
    try {
        & $Action | Out-Null
        Write-Host "$DisplayName abgeschlossen." -ForegroundColor Green
        return 0
    }
    catch {
        Write-Host "$DisplayName fehlgeschlagen: $($_.Exception.Message)" -ForegroundColor Red
        return $StepExitCode
    }
}

# ============================================================
# 1. SFC (erste Runde) - prueft und repariert Systemdateien
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'SFC (erste Runde)' -StepExitCode 1 -Action {
    Invoke-SfcScan -StepName 'SFC (erste Runde)' -LogFile 'sfc_first.log' -ErrorEventId 9100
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
    Invoke-SfcScan -StepName 'SFC (zweite Runde)' -LogFile 'sfc_second.log' -ErrorEventId 9300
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
# 7. Conda - aktualisiert Conda selbst (laeuft im Benutzerkontext)
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Conda Update' -StepExitCode 7 -Action {
    Update-CondaPackage
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 8. Defender - Signaturen + Schnellscan
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Defender Update + Schnellscan' -StepExitCode 8 -Action {
    Invoke-DefenderMaintenance
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 9. Windows Update - OS-Updates installieren
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Windows Update' -StepExitCode 9 -Action {
    Install-PendingWindowsUpdate
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# 10. Microsoft Store Updates - via Winget
# ============================================================
$stepExit = Invoke-MaintenanceStep -DisplayName 'Microsoft Store Updates' -StepExitCode 10 -Action {
    Update-StoreApplication
}
if ($stepExit -ne 0) { $ExitCode = $stepExit }

# ============================================================
# Abschluss - Zusammenfassung + Exit-Code
# ============================================================
$summary = Stop-WindowsMaintenance -Stopwatch $session.Stopwatch -ExitCode $ExitCode
Write-Host "`n=== $summary ===" -ForegroundColor Cyan

exit $ExitCode
