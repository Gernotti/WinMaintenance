function ConvertFrom-UserScriptParameterString {
    <#
    .SYNOPSIS
        Zerlegt eine Parameterzeichenkette in einzelne Argumente.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Zerlegt eine frei eingegebene
        Windows-Kommandozeilenzeichenkette nach den ueblichen Regeln in
        Argumente. Leerzeichen trennen Argumente; doppelte Anfuehrungszeichen
        gruppieren Leerzeichen, Backslashes vor Anfuehrungszeichen werden wie
        bei CommandLineToArgvW behandelt. Ein nicht geschlossenes
        Anfuehrungszeichen fuehrt zu einer Ausnahme.

    .PARAMETER Text
        Parameterzeichenkette, z. B. '-Repair -Backup'.

    .OUTPUTS
        String-Array der einzelnen Argumente.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Text = ''
    )

    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }

    $arguments = New-Object System.Collections.Generic.List[string]
    $current = New-Object System.Text.StringBuilder
    $inQuotes = $false
    $hasToken = $false
    $backslashes = 0

    for ($i = 0; $i -lt $Text.Length; $i++) {
        $character = $Text[$i]
        if ($character -eq '\') {
            $backslashes++
            continue
        }

        if ($character -eq '"') {
            if ($backslashes -gt 0) {
                $null = $current.Append('\' * [Math]::Floor($backslashes / 2))
                if (($backslashes % 2) -eq 1) {
                    $null = $current.Append('"')
                }
                else {
                    $inQuotes = -not $inQuotes
                }
            }
            else {
                $inQuotes = -not $inQuotes
            }
            $backslashes = 0
            $hasToken = $true
            continue
        }

        if ([char]::IsWhiteSpace($character) -and -not $inQuotes) {
            if ($backslashes -gt 0) {
                $null = $current.Append('\' * $backslashes)
                $backslashes = 0
            }
            if ($hasToken) {
                $arguments.Add($current.ToString())
                $null = $current.Clear()
                $hasToken = $false
            }
            continue
        }

        if ($backslashes -gt 0) {
            $null = $current.Append('\' * $backslashes)
            $backslashes = 0
        }
        $null = $current.Append($character)
        $hasToken = $true
    }

    if ($inQuotes) {
        throw 'Anfuehrungszeichen in den Parametern nicht geschlossen.'
    }
    if ($backslashes -gt 0) {
        $null = $current.Append('\' * $backslashes)
        $hasToken = $true
    }
    if ($hasToken) {
        $arguments.Add($current.ToString())
    }
    return @($arguments.ToArray())
}
