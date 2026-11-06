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

    # Tagesdatei beim Sitzungsstart neu bestimmen (Datumswechsel).
    $script:MaintenanceLogFile = Join-Path -Path $env:USERPROFILE -ChildPath ("WinMaintenance_{0}.log" -f (Get-Date -Format 'yyyy-MM-dd'))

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
        # Bestehende Tagesdatei archivieren, damit jeder Lauf ein eigenes Log hat.
        if (Test-Path -LiteralPath $script:MaintenanceLogFile) {
            $archivePath = Get-MaintenanceLogArchivePath -LogPath $script:MaintenanceLogFile
            try {
                Move-Item -LiteralPath $script:MaintenanceLogFile -Destination $archivePath -ErrorAction Stop
            }
            catch {
                Write-Warning "Bestehende Logdatei konnte nicht archiviert werden: $($_.Exception.Message)"
            }
        }

        Initialize-MaintenanceEventLog
        "`n=== Windows-Wartung V$moduleVersion gestartet: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" |
            Write-MaintenanceLogOutput | Out-Null
        # Kosmetische Leerzeile nach der Kopfzeile (vor dem ersten Schritt).
        [IO.File]::AppendAllText($script:MaintenanceLogFile, [Environment]::NewLine, (New-Object Text.UTF8Encoding($true)))
        Write-MaintenanceEvent -Message "Vollwartung gestartet (Version $moduleVersion)." -EventID 1001
    }

    return [pscustomobject]@{
        LogPath = $script:MaintenanceLogFile
        EventSource = $script:MaintenanceEventSource
        Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    }
}
