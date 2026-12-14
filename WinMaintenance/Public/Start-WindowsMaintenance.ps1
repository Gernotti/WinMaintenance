function Start-WindowsMaintenance {
    <#
    .SYNOPSIS
        Startet eine Windows-Wartungssitzung.

    .DESCRIPTION
        Bereitet die Wartungsumgebung vor: legt die EventLog-Quelle an,
        bestimmt die Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log' im
        Benutzerprofil, protokolliert den Start samt Skriptversion (EventID 1001)
        und liefert ein Sitzungsobjekt mit Logdatei und Gesamtstoppuhr zurueck.

        Jeder Lauf erhaelt ein eigenes Log; der Name enthaelt die Startminute.
        Bestehende Logdateien und Diagnose-ZIPs bleiben unveraendert und werden
        nie umbenannt. Ein altes Verzeichnis
        '%USERPROFILE%\WinMaintenance_Diagnose' wird in die ZIP des Laufs
        uebernommen und danach entfernt. Staging-Ordner abgebrochener Laeufe
        werden aufgeraeumt.

    .EXAMPLE
        $session = Start-WindowsMaintenance
        $session.LogPath

    .OUTPUTS
        PSCustomObject mit den Eigenschaften LogPath, EventSource und Stopwatch.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    # Skriptversion fuer die Kopfzeile des Logs ermitteln: bevorzugt aus dem
    # geladenen Modul, sonst direkt aus dem Modulmanifest (z. B. bei Dot-Sourcing).
    $moduleVersion = $null
    $moduleInfo = $MyInvocation.MyCommand.Module
    if ($null -ne $moduleInfo -and $null -ne $moduleInfo.Version) {
        $moduleVersion = $moduleInfo.Version.ToString()
    }
    if ([string]::IsNullOrWhiteSpace($moduleVersion)) {
        $manifestPath = Join-Path -Path (Split-Path -Parent $PSScriptRoot) -ChildPath 'WinMaintenance.psd1'
        $moduleVersion = [string](Import-PowerShellDataFile -LiteralPath $manifestPath).ModuleVersion
    }

    # Single-File-Build kennzeichnen: Im Deploy-Bundle lautet die Anzeige
    # z. B. '0.36.7 (Single-File)', im Repository '0.36.7'. Der interne
    # Suffix 'sf' bleibt aus der Kopfzeile heraus.
    $buildSuffix = Get-MaintenanceBuildSuffix
    $versionLabel = $moduleVersion
    if (-not [string]::IsNullOrWhiteSpace($buildSuffix)) {
        $versionLabel = "$moduleVersion (Single-File)"
    }

    # Eigenes Log je Lauf: 'WinMaintenance_YYYY-MM-DD_HH-mm.log'. Der Name
    # entsteht aus dem Startzeitpunkt; eine Kollision in derselben Minute
    # (oder eine vorhandene Begleit-ZIP) ergaenzt Sekunden. Bestehende
    # Dateien werden nie umbenannt oder re-versioniert.
    $script:MaintenanceLogFile = New-MaintenanceLogPath -Directory $env:USERPROFILE

    # Diagnose-Staging des Laufs zuruecksetzen.
    $script:MaintenanceDiagnosticStagingRoot = $null

    if ($PSCmdlet.ShouldProcess('Wartungsumgebung', 'EventLog-Quelle und Logdatei vorbereiten')) {
        Initialize-MaintenanceEventLog

        # Liegen gebliebene Staging-Ordner abgebrochener Laeufe im
        # temporaeren Arbeitsverzeichnis entfernen.
        Get-ChildItem -Path (Get-MaintenanceTempRoot) -Filter 'WinMaintenance_Diagnose_*' -Directory -ErrorAction SilentlyContinue |
            ForEach-Object {
                Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
            }

        "`n=== Windows-Wartung V$versionLabel gestartet: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" |
            Write-MaintenanceLogOutput | Out-Null
        # Kosmetische Leerzeile nach der Kopfzeile (vor dem ersten Schritt).
        [IO.File]::AppendAllText($script:MaintenanceLogFile, [Environment]::NewLine, (New-Object Text.UTF8Encoding($true)))
        Write-MaintenanceEvent -Message "Vollwartung gestartet (Version $versionLabel)." -EventID 1001

        # Altbestand aus frueheren Versionen gehoert zum neuen Lauf und wird
        # in dessen ZIP uebernommen; Complete-MaintenanceDiagnosticArchive
        # ergaenzt am Laufende die neuen Abschnitte.
        Import-MaintenanceLegacyDiagnosticArchive -LogPath $script:MaintenanceLogFile | Out-Null
    }

    return [pscustomobject]@{
        LogPath = $script:MaintenanceLogFile
        EventSource = $script:MaintenanceEventSource
        Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    }
}
