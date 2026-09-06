<#
.SYNOPSIS
    Vollautomatisches Windows-Wartungsframework.

.DESCRIPTION
    Führt die komplette Windows-Wartung in einem einzigen Lauf aus:

    - Systemdateireparatur (SFC → DISM → SFC)
    - Datenträgerbereinigung (inkl. Systemdateien)
    - Defragmentierung (nur HDDs)
    - Chocolatey-Paketupdates (muss als ROOT ausgeführt werden)
    - Conda-Update (darf nicht als ROOT ausgeführt werden!)
    - Defender-Signaturupdate + Schnellscan
    - Windows Update
    - Microsoft Store Updates
    - EventLog-Logging
    - Fehlerbehandlung
    - Zeitmessung
    - Exit-Codes

.NOTES
    Author:   Michael Erfurth
    Created:  19.06.2026
    Modified: 06.09.2026
    Version:  0.1.0

    Ausführen in einer erhöhten PowerShell.
    Exit-Codes 1 bis 10 identifizieren den fehlgeschlagenen Wartungsschritt
    (Tabelle in README.md).
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator

$ErrorActionPreference = "Stop"
$ExitCode = 0

# ------------------------------------------------------------
# EventLog-Quelle vorbereiten
# ------------------------------------------------------------
$EventSource = "FullMaintenanceScript"
$EventLog = "Application"

if (-not [System.Diagnostics.EventLog]::SourceExists($EventSource)) {
    New-EventLog -LogName $EventLog -Source $EventSource
}

# Hilfsfunktion: schreibt Einträge ins Windows EventLog
function Write-MaintenanceEvent {
    param(
        [string]$Message,
        [int]$EventID = 1000,
        [System.Diagnostics.EventLogEntryType]$Type = [System.Diagnostics.EventLogEntryType]::Information
    )
    Write-EventLog -LogName $EventLog -Source $EventSource -EntryType $Type -EventId $EventID -Message $Message
}

# Globale Stoppuhr für Gesamtdauer
$GlobalStopwatch = [System.Diagnostics.Stopwatch]::StartNew()

# Logverzeichnis
$LogPath = "$env:SystemDrive\RepairLogs"
New-Item -ItemType Directory -Force -Path $LogPath | Out-Null

Write-MaintenanceEvent -Message "Vollwartung gestartet." -EventID 1001
Write-Host "=== Windows Vollwartung gestartet ===" -ForegroundColor Cyan

# ------------------------------------------------------------
# Hilfsfunktionen für Schrittstart und -ende
# ------------------------------------------------------------
function Start-Step {
    param([string]$Name)
    Write-Host "`n>>> Starte: $Name" -ForegroundColor Yellow
    Write-MaintenanceEvent -Message "$Name gestartet." -EventID 2000
    return [System.Diagnostics.Stopwatch]::StartNew()
}

function End-Step {
    param([string]$Name, $Stopwatch)
    $Stopwatch.Stop()
    $msg = "$Name abgeschlossen in $($Stopwatch.Elapsed.ToString())."
    Write-Host $msg -ForegroundColor Green
    Write-MaintenanceEvent -Message $msg -EventID 2001
}

# ============================================================
# 1. SFC (erste Runde) – prüft und repariert Systemdateien
# ============================================================
try {
    $sw = Start-Step "SFC (erste Runde)"
    $sfc1 = Join-Path $LogPath "sfc_first.log"
    sfc /scannow | Tee-Object -FilePath $sfc1
    End-Step "SFC (erste Runde)" $sw
}
catch {
    Write-MaintenanceEvent -Message "SFC (erste Runde) Fehler: $($_.Exception.Message)" -EventID 9100 -Type Error
    $ExitCode = 1
}

# ============================================================
# 2. DISM – repariert den Komponentenstore (WinSxS)
# ============================================================
try {
    $sw = Start-Step "DISM RestoreHealth"
    $dism = Join-Path $LogPath "dism.log"
    DISM /Online /Cleanup-Image /RestoreHealth | Tee-Object -FilePath $dism
    End-Step "DISM RestoreHealth" $sw
}
catch {
    Write-MaintenanceEvent -Message "DISM Fehler: $($_.Exception.Message)" -EventID 9200 -Type Error
    $ExitCode = 2
}

# ============================================================
# 3. SFC (zweite Runde) – nutzt reparierten Komponentenstore
# ============================================================
try {
    $sw = Start-Step "SFC (zweite Runde)"
    $sfc2 = Join-Path $LogPath "sfc_second.log"
    sfc /scannow | Tee-Object -FilePath $sfc2
    End-Step "SFC (zweite Runde)" $sw
}
catch {
    Write-MaintenanceEvent -Message "SFC (zweite Runde) Fehler: $($_.Exception.Message)" -EventID 9300 -Type Error
    $ExitCode = 3
}

# ============================================================
# 4. Datenträgerbereinigung – inkl. Systemdateien
# ============================================================
try {
    $sw = Start-Step "Datenträgerbereinigung"

    # Cleanmgr-Flags setzen (alles aktivieren)
    $cleanFlags = 0xFFFFFFFF
    $StatePath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches"

    Get-ChildItem $StatePath | ForEach-Object {
        New-ItemProperty -Path $_.PsPath -Name "StateFlags0001" -Value $cleanFlags -PropertyType DWord -Force | Out-Null
    }

    cleanmgr.exe /sagerun:1
    End-Step "Datenträgerbereinigung" $sw
}
catch {
    Write-MaintenanceEvent -Message "Datenträgerbereinigung Fehler: $($_.Exception.Message)" -EventID 9400 -Type Error
    $ExitCode = 4
}

# ============================================================
# 5. Defragmentierung – nur HDDs, SSDs werden übersprungen
# ============================================================
try {
    $sw = Start-Step "Defragmentierung"

    $drives = Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $_.FileSystem -ne $null }

    foreach ($d in $drives) {
        # Physikalischen Datenträgertyp ermitteln
        $mediaType = (Get-PhysicalDisk | Where-Object { $_.DeviceId -eq $d.ObjectId.DeviceId }).MediaType

        if ($mediaType -eq "SSD") {
            Write-Host "→ SSD erkannt ($($d.DriveLetter):) – übersprungen." -ForegroundColor Cyan
            continue
        }

        defrag $d.DriveLetter -f -v | Tee-Object -FilePath (Join-Path $LogPath "defrag_$($d.DriveLetter).log")
    }

    End-Step "Defragmentierung" $sw
}
catch {
    Write-MaintenanceEvent -Message "Defragmentierung Fehler: $($_.Exception.Message)" -EventID 9500 -Type Error
    $ExitCode = 5
}

# ============================================================
# 6. Chocolatey – aktualisiert alle Pakete
# ============================================================
try {
    $sw = Start-Step "Chocolatey Upgrade"
    choco upgrade all -y | Tee-Object -FilePath (Join-Path $LogPath "choco_upgrade.log")
    # hier muß eine ROOT-Abfrage ergänzt werden, da choco nur als ROOT ausgeführt werden sollte.
    End-Step "Chocolatey Upgrade" $sw
}
catch {
    Write-MaintenanceEvent -Message "Chocolatey Fehler: $($_.Exception.Message)" -EventID 9600 -Type Error
    $ExitCode = 6
}

# ============================================================
# 7. Conda – aktualisiert Conda selbst
# ============================================================
try {
    $sw = Start-Step "Conda Update"
    # conda update conda -y | Tee-Object -FilePath (Join-Path $LogPath "conda_update.log")
    # aktuell deaktiviert, da nicht-ROOT-Abfrage ergänzt werden muß
    End-Step "Conda Update" $sw
}
catch {
    Write-MaintenanceEvent -Message "Conda Fehler: $($_.Exception.Message)" -EventID 9700 -Type Error
    $ExitCode = 7
}

# ============================================================
# 8. Defender – Signaturen + Schnellscan
# ============================================================
try {
    $sw = Start-Step "Defender Update + Schnellscan"

    Update-MpSignature | Tee-Object -FilePath (Join-Path $LogPath "defender_update.log")
    Start-MpScan -ScanType QuickScan | Tee-Object -FilePath (Join-Path $LogPath "defender_scan.log")

    End-Step "Defender Update + Schnellscan" $sw
}
catch {
    Write-MaintenanceEvent -Message "Defender Fehler: $($_.Exception.Message)" -EventID 9800 -Type Error
    $ExitCode = 8
}

# ============================================================
# 9. Windows Update – OS-Updates installieren
# ============================================================
try {
    $sw = Start-Step "Windows Update"

    $updates = Get-WindowsUpdate

    if ($updates) {
        Install-WindowsUpdate -AcceptAll -AutoReboot:$false |
            Tee-Object -FilePath (Join-Path $LogPath "windows_update.log")
    }

    End-Step "Windows Update" $sw
}
catch {
    Write-MaintenanceEvent -Message "Windows Update Fehler: $($_.Exception.Message)" -EventID 9900 -Type Error
    $ExitCode = 9
}

# ============================================================
# 10. Microsoft Store Updates – via Winget
# ============================================================
try {
    $sw = Start-Step "Microsoft Store Updates"

    winget upgrade --source msstore --all --accept-package-agreements --accept-source-agreements |
        Tee-Object -FilePath (Join-Path $LogPath "store_update.log")

    End-Step "Microsoft Store Updates" $sw
}
catch {
    Write-MaintenanceEvent -Message "Microsoft Store Update Fehler: $($_.Exception.Message)" -EventID 9910 -Type Error
    $ExitCode = 10
}

# ============================================================
# Abschluss – Zusammenfassung + Exit-Code
# ============================================================
$GlobalStopwatch.Stop()
$summary = "Vollwartung abgeschlossen in $($GlobalStopwatch.Elapsed.ToString()). ExitCode=$ExitCode"
Write-Host "`n=== $summary ===" -ForegroundColor Cyan
Write-MaintenanceEvent -Message $summary -EventID 1999

exit $ExitCode
