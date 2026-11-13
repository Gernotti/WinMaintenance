function ConvertTo-ProcessArgumentString {
    <#
    .SYNOPSIS
        Setzt ein einzelnes Argument in einen Windows-Kommandozeilenstring um.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. 'System.Diagnostics.ProcessStartInfo'
        erwartet unter Windows PowerShell 5.1 die vollstaendige Kommandozeile
        als einen String ('Arguments'); eine Liste von Argumenten gibt es dort
        nicht. Werden die Argumente einfach mit Leerzeichen verbunden, zerlegt
        der Kindprozess Pfade mit Leerzeichen in mehrere Argumente. Genau das
        liess SDCleaner.exe den Spybot-Bereinigungsauftrag verfehlen.

        Die Funktion quotet daher nach den Regeln von CommandLineToArgvW:
        Argumente ohne Leerzeichen, Tabulator oder Anfuehrungszeichen bleiben
        unveraendert; sonst wird das Argument in Anfuehrungszeichen gesetzt.
        Backslashes vor einem Anfuehrungszeichen und am Argumentende werden
        verdoppelt, eingebettete Anfuehrungszeichen mit Backslash maskiert.

    .PARAMETER Argument
        Das Argument, wie es das Programm sehen soll.

    .EXAMPLE
        ConvertTo-ProcessArgumentString -Argument 'C:\Program Files (x86)\SpybotSD2\cleaningInstructions.xml'

    .OUTPUTS
        System.String mit dem Argument in Kommandozeilenform.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Argument
    )

    if ($null -eq $Argument) { $Argument = '' }

    # Ohne Sonderzeichen bleibt das Argument unveraendert.
    if ($Argument -ne '' -and $Argument -notmatch '[\s"]') {
        return $Argument
    }

    $builder = New-Object System.Text.StringBuilder
    $null = $builder.Append('"')
    $backslashes = 0

    foreach ($character in $Argument.ToCharArray()) {
        if ($character -eq '\') {
            $backslashes++
            continue
        }

        if ($character -eq '"') {
            # Backslashes vor einem Anfuehrungszeichen verdoppeln und das
            # Anfuehrungszeichen selbst maskieren.
            $null = $builder.Append(('\' * (($backslashes * 2) + 1)) + '"')
            $backslashes = 0
            continue
        }

        if ($backslashes -gt 0) {
            $null = $builder.Append('\' * $backslashes)
            $backslashes = 0
        }
        $null = $builder.Append($character)
    }

    # Schliessendes Anfuehrungszeichen: Backslashes davor verdoppeln.
    if ($backslashes -gt 0) {
        $null = $builder.Append('\' * ($backslashes * 2))
    }
    $null = $builder.Append('"')

    return $builder.ToString()
}
