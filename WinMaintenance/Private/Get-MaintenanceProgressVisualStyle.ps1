function Get-MaintenanceProgressVisualStyle {
    <#
    .SYNOPSIS
        Liefert Marker und Farben fuer die beiden Fortschrittsbalken.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ordnet den Sonderzustaenden
        Shutdown/Reboot (globaler Balken) sowie Ueberspringen/Abbruch des
        aktuellen Schritts (Einzelschritt-Balken) Marker und Farben zu:
        - Shutdown: Rot, Marker {S}
        - Reboot: Magenta (Dunkelviolett), Marker {R}
        - Ueberspringen (n): Magenta (Dunkelviolett), Marker {n}
        - Abbruch (c): Rot, Marker {c}
        Fuer die klassische Fortschrittsanzeige (Windows PowerShell 5.1 und
        PowerShell 7 mit Ansicht Classic) gibt es nur eine gemeinsame Farbe
        fuer die gesamte Fortschrittsflaeche; dort hat Rot Vorrang vor Magenta.
        Die ANSI-Sequenzen werden nur in der ANSI-Ansicht (PowerShell 7,
        Ansicht Minimal) verwendet.

    .PARAMETER PowerAction
        Aktion nach Wartungsende: None, Shutdown oder Reboot.

    .PARAMETER SkipStage
        Ueberspringstufe (0 = kein Ueberspringen, 1 oder 2 = aktiv).

    .PARAMETER AbortStage
        Abbruchstufe (0 = kein Abbruch, 1 bis 4 = aktiv).

    .OUTPUTS
        PSCustomObject mit GlobalMarker, StepMarker, GlobalAnsiColor,
        StepAnsiColor, ClassicColor und AnsiColor.

    .EXAMPLE
        Get-MaintenanceProgressVisualStyle -PowerAction 'Shutdown' -SkipStage 0 -AbortStage 0
    #>
    [CmdletBinding()]
    param(
        [ValidateSet('None', 'Shutdown', 'Reboot')]
        [string]$PowerAction = 'None',

        [int]$SkipStage = 0,

        [int]$AbortStage = 0
    )

    $esc = [char]27
    $red = "$esc[0;1;38;5;196m"
    $magenta = "$esc[0;1;38;5;201m"

    $globalMarker = ''
    $globalColor = ''
    $globalAnsi = ''
    switch ($PowerAction) {
        'Shutdown' {
            $globalMarker = '{S}'
            $globalColor = 'Red'
            $globalAnsi = $red
        }
        'Reboot' {
            $globalMarker = '{R}'
            $globalColor = 'Magenta'
            $globalAnsi = $magenta
        }
    }

    $stepMarker = ''
    $stepColor = ''
    $stepAnsi = ''
    if ($AbortStage -gt 0) {
        $stepMarker = '{c}'
        $stepColor = 'Red'
        $stepAnsi = $red
    }
    elseif ($SkipStage -gt 0) {
        $stepMarker = '{n}'
        $stepColor = 'Magenta'
        $stepAnsi = $magenta
    }

    $classicColor = 'None'
    if ($globalColor -eq 'Red' -or $stepColor -eq 'Red') {
        $classicColor = 'Red'
    }
    elseif ($globalColor -eq 'Magenta' -or $stepColor -eq 'Magenta') {
        $classicColor = 'Magenta'
    }

    return [pscustomobject]@{
        GlobalMarker = $globalMarker
        StepMarker = $stepMarker
        GlobalAnsiColor = $globalAnsi
        StepAnsiColor = $stepAnsi
        ClassicColor = $classicColor
    }
}
