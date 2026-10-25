function Test-IsUnelevated {
    <#
    .SYNOPSIS
        Prueft, ob der aktuelle Prozess ohne Administratorrechte laeuft.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert die Umkehrung von
        Test-IsElevated und dient als einheitliche Benutzerlevel-Erkennung
        fuer Funktionen, die zwingend im Benutzerkontext laufen muessen
        (z. B. Conda).

    .EXAMPLE
        Test-IsUnelevated

    .OUTPUTS
        Boolean. $true, wenn der Prozess nicht erhoeht laeuft.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return -not (Test-IsElevated)
}
