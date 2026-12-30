function ConvertFrom-ReaAgentsUpdateOutput {
    <#
    .SYNOPSIS
        Liest die JSON-Ausgabe von 'rea update --json'.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht in den Ausgabezeilen die
        erste Zeile, die mit '{' beginnt, und parst sie als JSON. Bei
        fehlender oder ungueltiger Ausgabe wird $null zurueckgegeben; die
        Funktion wirft nicht.

    .PARAMETER OutputLines
        Zeilen der Standardausgabe von 'rea update --json'.

    .OUTPUTS
        PSCustomObject oder $null.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]$OutputLines = @()
    )

    if ($null -eq $OutputLines) {
        return $null
    }

    foreach ($line in @($OutputLines)) {
        if ($null -eq $line) {
            continue
        }
        $text = ([string]$line).Trim()
        if (-not $text.StartsWith('{')) {
            continue
        }
        try {
            return ($text | ConvertFrom-Json -ErrorAction Stop)
        }
        catch {
            return $null
        }
    }

    return $null
}
