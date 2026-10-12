function Stop-WindowsMaintenance {
    <#
    .SYNOPSIS
        Beendet eine Windows-Wartungssitzung.

    .DESCRIPTION
        Stoppt die Gesamtstoppuhr, protokolliert die Zusammenfassung inklusive
        Exit-Code (EventID 1999) und gibt den Zusammenfassungstext zurueck.

    .PARAMETER Stopwatch
        Die aus Start-WindowsMaintenance stammende Gesamtstoppuhr.

    .PARAMETER ExitCode
        Der Exit-Code der Wartung (0 = Erfolg).

    .EXAMPLE
        Stop-WindowsMaintenance -Stopwatch $session.Stopwatch -ExitCode 0

    .OUTPUTS
        System.String mit der Zusammenfassung.
    #>
    # Protokolliert nur die Zusammenfassung im EventLog; der Systemzustand
    # wird nicht veraendert. Daher bewusst ohne ShouldProcess.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Stopwatch]$Stopwatch,

        [int]$ExitCode = 0
    )

    $Stopwatch.Stop()
    $summary = "Vollwartung abgeschlossen in $($Stopwatch.Elapsed.ToString()). ExitCode=$ExitCode"
    Write-MaintenanceEvent -Message $summary -EventID 1999
    return $summary
}
