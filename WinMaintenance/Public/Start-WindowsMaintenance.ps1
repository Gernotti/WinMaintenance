function Start-WindowsMaintenance {
    <#
    .SYNOPSIS
        Startet eine Windows-Wartungssitzung.

    .DESCRIPTION
        Bereitet die Wartungsumgebung vor: legt die EventLog-Quelle und das
        Logverzeichnis an, protokolliert den Start (EventID 1001) und liefert
        ein Sitzungsobjekt mit Logpfad und Gesamtstoppuhr zurueck.

    .EXAMPLE
        $session = Start-WindowsMaintenance
        $session.LogPath

    .OUTPUTS
        PSCustomObject mit den Eigenschaften LogPath, EventSource und Stopwatch.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    $logPath = $script:MaintenanceLogPath

    if ($PSCmdlet.ShouldProcess('Wartungsumgebung', 'EventLog-Quelle und Logverzeichnis vorbereiten')) {
        Initialize-MaintenanceEventLog
        $logPath = New-MaintenanceLogDirectory
        Write-MaintenanceEvent -Message 'Vollwartung gestartet.' -EventID 1001
    }

    return [pscustomobject]@{
        LogPath = $logPath
        EventSource = $script:MaintenanceEventSource
        Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    }
}
