function Get-MaintenanceSkipMessage {
    <#
    .SYNOPSIS
        Liefert die Klartextmeldung zu einer Ueberspringstufe.

    .DESCRIPTION
        Die Meldungen entsprechen den Hinweisen im Wartungsskript und werden
        auch in de-elevierten Warteschleifen ausgegeben, wenn dort die Taste
        'n' gelesen wird.

    .PARAMETER Stage
        Ueberspringstufe: 1 (sanft) oder 2 (sofort).

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [int]$Stage = 0
    )

    switch ($Stage) {
        1 { return "Ueberspringen Stufe 1 (1 x 'n'): aktueller Schritt wird sanft beendet (30 s Karenz), die restlichen Unterpunkte entfallen; danach laeuft der naechste Schritt." }
        2 { return "Ueberspringen Stufe 2 (2 x 'n'): aktueller Schritt wird sofort beendet, die restlichen Unterpunkte entfallen; danach laeuft der naechste Schritt." }
        default { return '' }
    }
}
