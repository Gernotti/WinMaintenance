function Start-WindowsMaintenance {
    <#
    .SYNOPSIS
        Startet eine Windows-Wartungssitzung.

    .DESCRIPTION
        Bereitet die Wartungsumgebung vor: legt die EventLog-Quelle an,
        bestimmt die Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im
        Benutzerprofil, protokolliert den Start (EventID 1001) und liefert
        ein Sitzungsobjekt mit Logdatei und Gesamtstoppuhr zurueck.

    .EXAMPLE
        $session = Start-WindowsMaintenance
        $session.LogPath

    .OUTPUTS
        PSCustomObject mit den Eigenschaften LogPath, EventSource und Stopwatch.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    # Tagesdatei beim Sitzungsstart neu bestimmen (Datumswechsel).
    $script:MaintenanceLogFile = Join-Path -Path $env:USERPROFILE -ChildPath ("WinMaintenance_{0}.log" -f (Get-Date -Format 'yyyy-MM-dd'))

    if ($PSCmdlet.ShouldProcess('Wartungsumgebung', 'EventLog-Quelle und Tageslog vorbereiten')) {
        Initialize-MaintenanceEventLog
        "`n=== Windows-Wartung gestartet: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" |
            Tee-Object -FilePath $script:MaintenanceLogFile -Append | Out-Null
        Write-MaintenanceEvent -Message 'Vollwartung gestartet.' -EventID 1001
    }

    return [pscustomobject]@{
        LogPath = $script:MaintenanceLogFile
        EventSource = $script:MaintenanceEventSource
        Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    }
}
