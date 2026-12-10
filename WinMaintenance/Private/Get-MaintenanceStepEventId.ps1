function Get-MaintenanceStepEventId {
    <#
    .SYNOPSIS
        Berechnet die EventID eines Schrittereignisses aus Schritt-ID und Art.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Die EventIDs der Schritte sind
        bewusst an die Schrittposition gekoppelt:

            EventID = 10000 + (Schritt-ID * 100) + Versatz

        Schritt 1 belegt damit 10100 bis 10106, Schritt 2 10200 bis 10206,
        ... Schritt 21 12100 bis 12106. Der Versatz trennt die Ereignisart:

            0  Start          (Information)
            1  Abschluss      (Information)
            2  Uebersprungen  (Warning; auch abgebrochen)
            3  Gescheitert    (Error; Schritt als Ganzes)
            4  Detail-Info    (Information)
            5  Warnung        (Warning; Detail im Schritt)
            6  Fehler         (Error; Detail im Schritt)

        Die Zuordnung und die vollstaendige Uebersicht stehen in
        'EVENTIDS.md'. Neue Schritte muessen dort und in dieser Funktion
        ergaenzt werden; die Tests pruefen die Uebereinstimmung.

    .PARAMETER StepId
        Position des Schritts im Wartungslauf (1 bis 89).

    .PARAMETER Kind
        Ereignisart: Start, Complete, Skipped, Failed, Info, Warning oder
        Error.

    .EXAMPLE
        Get-MaintenanceStepEventId -StepId 14 -Kind Warning
        # liefert 11405

    .OUTPUTS
        System.Int32 (EventID).
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 89)]
        [int]$StepId,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Start', 'Complete', 'Skipped', 'Failed', 'Info', 'Warning', 'Error')]
        [string]$Kind
    )

    $offsets = @{
        Start = 0
        Complete = 1
        Skipped = 2
        Failed = 3
        Info = 4
        Warning = 5
        Error = 6
    }

    return 10000 + ($StepId * 100) + $offsets[$Kind]
}
