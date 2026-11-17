function Start-MaintenanceStep {
    <#
    .SYNOPSIS
        Startet die Zeitmessung eines Wartungsschritts.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Protokolliert den Beginn eines
        Wartungsschritts mit der Start-EventID des Schritts
        (Get-MaintenanceStepEventId -Kind Start) und liefert eine laufende
        Stopwatch zurueck, die an Complete-MaintenanceStep uebergeben wird.

        Die EventID ergibt sich aus der Schrittposition; die Uebersicht steht
        in 'EVENTIDS.md'.

    .PARAMETER Name
        Der Anzeigename des Wartungsschritts.

    .PARAMETER StepId
        Position des Schritts im Wartungslauf (1 bis 89).

    .EXAMPLE
        $sw = Start-MaintenanceStep -Name 'SFC' -StepId 2
    #>
    # Reine Telemetrie: protokolliert nur Startzeit und EventLog, veraendert
    # keinen Systemzustand. Daher bewusst ohne ShouldProcess.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 89)]
        [int]$StepId
    )

    Write-Verbose "Starte: $Name"
    Write-MaintenanceEvent -Message "$Name gestartet." -EventID (Get-MaintenanceStepEventId -StepId $StepId -Kind Start)
    return [System.Diagnostics.Stopwatch]::StartNew()
}
