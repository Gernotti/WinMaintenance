function Remove-StoreCliInteractivePrompt {
    <#
    .SYNOPSIS
        Entfernt die interaktive Rueckfrage der Store-CLI aus einer Ausgabe.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. 'store updates' fragt nach dem
        Auflisten, ob die gefundenen Updates sofort installiert werden sollen.
        Laeuft die CLI ohne Konsole (umgeleitete Standardeingabe), kann sie
        diese Frage nicht lesen und schreibt
        'Failed to read input in non-interactive mode.' auf die
        Standardausgabe. Beide Zeilen gehoeren zur Rueckfrage, nicht zum
        Ergebnis: Die Liste davor ist vollstaendig, und der Exit-Code bleibt 0.

        Entfernt werden ausschliesslich diese beiden Zeilen. Alle uebrigen
        Ausgaben bleiben unveraendert, damit die Logdatei den tatsaechlichen
        Ablauf zeigt. Die Auswertung der Liste arbeitet weiterhin mit der
        unveraenderten Rohausgabe.

    .PARAMETER Output
        Rohe Ausgabe der Store-CLI.

    .EXAMPLE
        Remove-StoreCliInteractivePrompt -Output $scan.Output

    .OUTPUTS
        String ohne die Rueckfragezeilen.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Filtert nur Text fuer die Logausgabe, aendert keinen Systemzustand.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [string]$Output
    )

    if ([string]::IsNullOrEmpty($Output)) {
        return $Output
    }

    $lines = $Output -split "`r`n|`n|`r"
    $kept = $lines | Where-Object {
        ($_ -notmatch '^\s*Would you like to install\b') -and
        ($_ -notmatch '^\s*Failed to read input in non-interactive mode\.?\s*$')
    }
    return ($kept -join [Environment]::NewLine)
}
