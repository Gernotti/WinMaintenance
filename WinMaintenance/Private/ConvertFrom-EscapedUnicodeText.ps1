function ConvertFrom-EscapedUnicodeText {
    <#
    .SYNOPSIS
        Loest \uXXXX-Sequenzen in Text auf.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Manche Werkzeuge (beobachtet bei
        conda/rattler am 26.11.2026) geben ihre Fehlermeldung mit
        JSON-artigen Escapes aus; die Box-Zeichen erscheinen dann als
        literale Sequenzen wie '\u2514\u2500' im Tageslog. Diese Funktion
        ersetzt jede Sequenz '\\u' plus vier Hexadezimalstellen durch das
        zugehoerige Zeichen.

        Anderer Text bleibt unveraendert; die Funktion greift nur auf das
        Muster \uXXXX zu.

    .PARAMETER Text
        Zu bereinigender Text. Leere Eingaben werden unveraendert
        zurueckgegeben.

    .EXAMPLE
        ConvertFrom-EscapedUnicodeText -Text 'a \u2514 b'

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Text
    )

    if ([string]::IsNullOrEmpty($Text)) {
        return $Text
    }

    $found = [regex]::Matches($Text, '\\u([0-9a-fA-F]{4})')
    if ($found.Count -eq 0) {
        return $Text
    }

    $builder = New-Object System.Text.StringBuilder
    $index = 0
    foreach ($match in $found) {
        $null = $builder.Append($Text.Substring($index, $match.Index - $index))
        $null = $builder.Append([char][Convert]::ToInt32($match.Groups[1].Value, 16))
        $index = $match.Index + $match.Length
    }
    $null = $builder.Append($Text.Substring($index))

    return $builder.ToString()
}
