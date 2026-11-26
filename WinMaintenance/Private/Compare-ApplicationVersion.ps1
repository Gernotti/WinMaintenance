function Compare-ApplicationVersion {
    <#
    .SYNOPSIS
        Vergleicht zwei Anwendungsversionen numerisch.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. DisplayVersion-Werte aus der
        Uninstall-Registrierung sind nicht immer mit [version] lesbar
        (z. B. '1.8.0_513'). Deshalb werden alle Zahlenfolgen der beiden
        Angaben als Ganzzahlen verglichen; fehlende Stellen gelten als 0.

        Anwendungsfall: Liegen zu einer Anwendung mehrere Uninstall-Eintraege
        vor (etwa eine alte und eine neue MSI-Version), gewinnt der Eintrag
        mit der hoechsten Version.

    .PARAMETER Left
        Erste Versionsangabe.

    .PARAMETER Right
        Zweite Versionsangabe.

    .OUTPUTS
        System.Int32: -1, wenn Left kleiner ist, 0 bei Gleichstand, 1 wenn
        Left groesser ist.

    .EXAMPLE
        Compare-ApplicationVersion -Left '0.19.2' -Right '0.20.3'
        # liefert -1
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [AllowEmptyString()]
        [string]$Left = '',

        [AllowEmptyString()]
        [string]$Right = ''
    )

    $leftParts = @([regex]::Matches([string]$Left, '\d+') | ForEach-Object { [long]$_.Value })
    $rightParts = @([regex]::Matches([string]$Right, '\d+') | ForEach-Object { [long]$_.Value })
    $count = [Math]::Max($leftParts.Count, $rightParts.Count)

    for ($index = 0; $index -lt $count; $index++) {
        $leftValue = if ($index -lt $leftParts.Count) { $leftParts[$index] } else { [long]0 }
        $rightValue = if ($index -lt $rightParts.Count) { $rightParts[$index] } else { [long]0 }

        if ($leftValue -lt $rightValue) { return -1 }
        if ($leftValue -gt $rightValue) { return 1 }
    }

    return 0
}
