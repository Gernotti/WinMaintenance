function Start-WindowsMaintenance {
    <#
    .SYNOPSIS
        Startet eine Windows-Wartungssitzung.

    .DESCRIPTION
        Bereitet die Wartungsumgebung vor: legt die EventLog-Quelle an,
        bestimmt die Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im
        Benutzerprofil, protokolliert den Start samt Skriptversion (EventID 1001)
        und liefert ein Sitzungsobjekt mit Logdatei und Gesamtstoppuhr zurueck.

        Eine bereits bestehende Tageslogdatei wird vor dem neuen Lauf
        archiviert, damit jeder Lauf ein eigenes Log erhaelt: zuerst nach
        '...a.log', falls belegt nach '...b.log' usw. (danach 'aa', 'ab', ...).
        Ein bestehendes UTF-16-Log aus frueheren Versionen wird dabei zuvor
        nach UTF-8 mit BOM konvertiert, damit auch das Archiv UTF-8 ist.

        Eine vorhandene Diagnose-ZIP neben dem Tageslog wird mit demselben
        Suffix archiviert ('...a.log' gehoert zu '...a.zip'). Ein altes
        Verzeichnis '%USERPROFILE%\WinMaintenance_Diagnose' wird in die ZIP
        neben dem Log uebernommen und danach entfernt. Staging-Ordner
        abgebrochener Laeufe werden aufgeraeumt.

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

    # Tagesdatei beim Sitzungsstart neu bestimmen (Datumswechsel).
    $script:MaintenanceLogFile = Join-Path -Path $env:USERPROFILE -ChildPath ("WinMaintenance_{0}.log" -f (Get-Date -Format 'yyyy-MM-dd'))

    # Diagnose-Staging des Laufs zuruecksetzen.
    $script:MaintenanceDiagnosticStagingRoot = $null

    # Ein bestehendes UTF-16-Log aus frueheren Versionen einmalig nach UTF-8 konvertieren.
    if (Test-Path -LiteralPath $script:MaintenanceLogFile) {
        $existingBytes = [IO.File]::ReadAllBytes($script:MaintenanceLogFile)
        $hasUtf16Bom = $existingBytes.Length -ge 2 -and (($existingBytes[0] -eq 0xFF -and $existingBytes[1] -eq 0xFE) -or ($existingBytes[0] -eq 0xFE -and $existingBytes[1] -eq 0xFF))
        if ($hasUtf16Bom) {
            $existingText = [IO.File]::ReadAllText($script:MaintenanceLogFile)
            [IO.File]::WriteAllText($script:MaintenanceLogFile, $existingText, (New-Object Text.UTF8Encoding($true)))
        }
    }

    if ($PSCmdlet.ShouldProcess('Wartungsumgebung', 'EventLog-Quelle und Tageslog vorbereiten')) {
        Initialize-MaintenanceEventLog

        $importLegacyAfterHeader = $false

        # Liegen gebliebene Staging-Ordner abgebrochener Laeufe entfernen.
        Get-ChildItem -Path ([IO.Path]::GetTempPath()) -Filter 'WinMaintenance_Diagnose_*' -Directory -ErrorAction SilentlyContinue |
            ForEach-Object {
                Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
            }

        $companionZipPath = [IO.Path]::ChangeExtension($script:MaintenanceLogFile, '.zip')
        $hadLog = Test-Path -LiteralPath $script:MaintenanceLogFile
        $hadZip = Test-Path -LiteralPath $companionZipPath

        if ($hadLog) {
            # Altbestand gehoert zum vorhandenen Log und wird deshalb vor dem
            # Archivieren in dessen ZIP uebernommen.
            Import-MaintenanceLegacyDiagnosticArchive -LogPath $script:MaintenanceLogFile | Out-Null

            $archivePath = Get-MaintenanceLogArchivePath -LogPath $script:MaintenanceLogFile -CompanionExtension '.zip'
            $archiveZipPath = [IO.Path]::ChangeExtension($archivePath, '.zip')

            $logArchived = $false
            try {
                Move-Item -LiteralPath $script:MaintenanceLogFile -Destination $archivePath -ErrorAction Stop
                $logArchived = $true
            }
            catch {
                Write-Warning "Bestehende Logdatei konnte nicht archiviert werden: $($_.Exception.Message)"
            }

            # Die ZIP nur zusammen mit dem zugehoerigen Log verschieben, damit
            # die Paarung eindeutig bleibt.
            if ($logArchived -and (Test-Path -LiteralPath $companionZipPath)) {
                try {
                    Move-Item -LiteralPath $companionZipPath -Destination $archiveZipPath -ErrorAction Stop
                }
                catch {
                    Write-Warning "Diagnose-ZIP konnte nicht archiviert werden: $($_.Exception.Message)"
                }
            }
        }
        else {
            # Ohne Log ist eine vorhandene ZIP ein Rest eines frueheren Laufs;
            # sie wird mit eigenem Suffix beiseitegelegt.
            if ($hadZip) {
                $orphanArchivePath = Get-MaintenanceLogArchivePath -LogPath $script:MaintenanceLogFile -CompanionExtension '.zip'
                $orphanZipPath = [IO.Path]::ChangeExtension($orphanArchivePath, '.zip')
                try {
                    Move-Item -LiteralPath $companionZipPath -Destination $orphanZipPath -ErrorAction Stop
                }
                catch {
                    Write-Warning "Diagnose-ZIP konnte nicht archiviert werden: $($_.Exception.Message)"
                }
            }

            # Altbestand gehoert zum neuen Lauf und wird nach der Kopfzeile in
            # dessen ZIP uebernommen; Complete-MaintenanceDiagnosticArchive
            # ergaenzt am Laufende die neuen Abschnitte.
            $importLegacyAfterHeader = $true
        }

        "`n=== Windows-Wartung V$versionLabel gestartet: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" |
            Write-MaintenanceLogOutput | Out-Null
        # Kosmetische Leerzeile nach der Kopfzeile (vor dem ersten Schritt).
        [IO.File]::AppendAllText($script:MaintenanceLogFile, [Environment]::NewLine, (New-Object Text.UTF8Encoding($true)))
        Write-MaintenanceEvent -Message "Vollwartung gestartet (Version $versionLabel)." -EventID 1001

        if ($importLegacyAfterHeader) {
            Import-MaintenanceLegacyDiagnosticArchive -LogPath $script:MaintenanceLogFile | Out-Null
        }
    }

    return [pscustomobject]@{
        LogPath = $script:MaintenanceLogFile
        EventSource = $script:MaintenanceEventSource
        Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    }
}
