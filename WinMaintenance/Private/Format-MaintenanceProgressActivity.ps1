function Format-MaintenanceProgressActivity {
    <#
    .SYNOPSIS
        Baut die Aktivitaetszeile eines Fortschrittsbalkens mit Marker und Farbe.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Haengt an den sichtbaren Text einen
        Marker an ([S], [R], [n] oder [c]), fuellt auf die gemeinsame Breite
        auf und stellt in der ANSI-Ansicht die Farbsequenz voran. Die
        Farbsequenz ist in PowerShell 7 null Zellen breit, weil
        LengthInBufferCells SGR-Sequenzen ignoriert.

    .PARAMETER Text
        Sichtbarer Aktivitaetstext, z. B. 'Windows-Wartung'.

    .PARAMETER Marker
        Optionaler Marker, z. B. '[S]'.

    .PARAMETER Width
        Zielbreite des sichtbaren Texts.

    .PARAMETER AnsiColor
        Optionales ANSI-Farbmuster (nur in der ANSI-Ansicht).

    .PARAMETER AnsiView
        Aktiviert das Voranstellen der Farbsequenz.

    .OUTPUTS
        System.String

    .EXAMPLE
        Format-MaintenanceProgressActivity -Text 'Windows-Wartung' -Marker '[S]' -Width 20 -AnsiColor $red -AnsiView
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
