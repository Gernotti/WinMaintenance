function Start-MaintenanceStep {
    <#
    .SYNOPSIS
        Startet die Zeitmessung eines Wartungsschritts.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Protokolliert den Beginn eines
        Wartungsschritts (EventID 2000) und liefert eine laufende Stopwatch
        zurueck, die an Complete-MaintenanceStep uebergeben wird.

    .PARAMETER Name
        Der Anzeigename des Wartungsschritts.

    .EXAMPLE
        $sw = Start-MaintenanceStep -Name 'SFC'
    #>
    # Reine Telemetrie: protokolliert nur Startzeit und EventLog, veraendert
    # keinen Systemzustand. Daher bewusst ohne ShouldProcess.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    Write-Verbose "Starte: $Name"
    Write-MaintenanceEvent -Message "$Name gestartet." -EventID 2000
    return [System.Diagnostics.Stopwatch]::StartNew()
}
