function Complete-MaintenanceStep {
    <#
    .SYNOPSIS
        Beendet die Zeitmessung eines Wartungsschritts.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Stoppt die uebergebene Stopwatch und
        protokolliert den erfolgreichen Abschluss samt Dauer (EventID 2001).

    .PARAMETER Name
        Der Anzeigename des Wartungsschritts.

    .PARAMETER Stopwatch
        Die von Start-MaintenanceStep erzeugte Stopwatch.

    .EXAMPLE
        Complete-MaintenanceStep -Name 'SFC' -Stopwatch $sw
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Stopwatch]$Stopwatch
    )

    $Stopwatch.Stop()
    $message = "$Name abgeschlossen in $($Stopwatch.Elapsed.ToString())."
    Write-Verbose $message
    Write-MaintenanceEvent -Message $message -EventID 2001
}
