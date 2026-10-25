function Stop-WindowsMaintenance {
    <#
    .SYNOPSIS
        Beendet eine Windows-Wartungssitzung.

    .DESCRIPTION
        Protokolliert die Zusammenfassung inklusive Exit-Code (EventID 1999)
        und gibt den Zusammenfassungstext zurueck. Die Dauer wird entweder
        aus der uebergebenen Stopwatch oder aus dem Parameter Elapsed
        bestimmt.

        Der Aufruf erfolgt ohne erhoehte Rechte; das Wartungsskript fuehrt
        diesen Schritt in einem de-elevierten Kindprozess aus.

    .PARAMETER Stopwatch
        Die aus Start-WindowsMaintenance stammende Gesamtstoppuhr.

    .PARAMETER Elapsed
        Bereits ermittelte Gesamtdauer (Alternative zu Stopwatch).

    .PARAMETER ExitCode
        Der Exit-Code der Wartung (0 = Erfolg).

    .EXAMPLE
        Stop-WindowsMaintenance -Stopwatch $session.Stopwatch -ExitCode 0

    .EXAMPLE
        Stop-WindowsMaintenance -Elapsed ([TimeSpan]::FromMinutes(42)) -ExitCode 0

    .OUTPUTS
        System.String mit der Zusammenfassung.
    #>
    # Protokolliert nur die Zusammenfassung im EventLog; der Systemzustand
    # wird nicht veraendert. Daher bewusst ohne ShouldProcess.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding(DefaultParameterSetName = 'Stopwatch')]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'Stopwatch')]
        [System.Diagnostics.Stopwatch]$Stopwatch,

        [Parameter(Mandatory = $true, ParameterSetName = 'Elapsed')]
        [TimeSpan]$Elapsed,

        [int]$ExitCode = 0
    )

    if ($PSCmdlet.ParameterSetName -eq 'Stopwatch') {
        $Stopwatch.Stop()
        $duration = $Stopwatch.Elapsed
    }
    else {
        $duration = $Elapsed
    }

    $summary = "Vollwartung abgeschlossen in $($duration.ToString()). ExitCode=$ExitCode"
    Write-MaintenanceEvent -Message $summary -EventID 1999
    return $summary
}
