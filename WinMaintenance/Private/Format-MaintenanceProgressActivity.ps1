function Format-MaintenanceProgressActivity {
    <#
    .SYNOPSIS
        Baut die Aktivitaetszeile eines Fortschrittsbalkens mit Marker und Farbe.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Formatiert den sichtbaren
        Aktivitaetstext, fuellt auf die gemeinsame Breite auf und stellt in
        der ANSI-Ansicht die Farbsequenz voran. Die Marker der Sonderzustaende
        ({S}, {R}, {n} oder {c}) werden nicht mehr hier, sondern rechtsbuendig
        im Status des Fortschrittsbalkens ergaenzt. Die
        Farbsequenz ist in PowerShell 7 null Zellen breit, weil
        LengthInBufferCells SGR-Sequenzen ignoriert.

    .PARAMETER Text
        Sichtbarer Aktivitaetstext, z. B. 'Windows-Wartung'.

    .PARAMETER Marker
        Optionaler Marker, z. B. '{S}'. Wird von Write-MaintenanceProgress
        nicht mehr fuer die Aktivitaet verwendet.

    .PARAMETER Width
        Zielbreite des sichtbaren Texts.

    .PARAMETER AnsiColor
        Optionales ANSI-Farbmuster (nur in der ANSI-Ansicht).

    .PARAMETER AnsiView
        Aktiviert das Voranstellen der Farbsequenz.

    .OUTPUTS
        System.String

    .EXAMPLE
        Format-MaintenanceProgressActivity -Text 'Windows-Wartung' -Width 20 -AnsiColor $red -AnsiView
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$Text = '',

        [string]$Marker = '',

        [int]$Width = 0,

        [string]$AnsiColor = '',

        [switch]$AnsiView
    )

    $visible = $Text
    if (-not [string]::IsNullOrWhiteSpace($Marker)) {
        $visible = "$Text $Marker"
    }
    if ($Width -gt 0) {
        $visible = $visible.PadRight($Width)
    }
    if ($AnsiView -and -not [string]::IsNullOrWhiteSpace($AnsiColor)) {
        return ($AnsiColor + $visible)
    }
    return $visible
}
