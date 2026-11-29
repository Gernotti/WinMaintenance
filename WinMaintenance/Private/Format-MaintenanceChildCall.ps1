function Format-MaintenanceChildCall {
    <#
    .SYNOPSIS
        Baut eine sichere Aufrufzeile fuer einen Wartungs-Kindprozess.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Setzt einen Funktionsnamen und eine
        Parameter-Hashtable in eine PowerShell-Aufrufzeile um, ohne dass der
        Aufrufer Zeichenketten selbst quoten muss. Zeichenketten werden
        einfach gequotet (innere Anfuehrungszeichen verdoppelt), Schalter als
        '-Name' ausgegeben, Zahlen unveraendert und Arrays als
        '@(''a'', ''b'')'. Damit kann ein kuenftiger Aufrufer das Escaping
        nicht vergessen.

    .PARAMETER CommandName
        Name der aufzurufenden Funktion, z. B. 'Clear-TempDirectory'.

    .PARAMETER Parameters
        Parameter-Hashtable. Boolesche Werte gelten als Schalter (nur bei
        $true ausgegeben), $null wird uebersprungen.

    .EXAMPLE
        Format-MaintenanceChildCall -CommandName 'Clear-TempDirectory' -Parameters @{
            SkipElevation = $true
            LogPath = 'C:\Users\Michael\WinMaintenance_2026-11-29_12-00.log'
        }

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CommandName,

        [hashtable]$Parameters = @{}
    )

    $parts = @($CommandName)
    foreach ($key in ($Parameters.Keys | Sort-Object)) {
        $value = $Parameters[$key]
        if ($value -is [bool]) {
            if ($value) {
                $parts += "-$key"
            }
            continue
        }
        if ($null -eq $value) {
            continue
        }
        if ($value -is [array]) {
            $items = @($value | ForEach-Object { "'" + ([string]$_).Replace("'", "''") + "'" })
            $parts += "-$key @($($items -join ', '))"
            continue
        }
        if ($value -is [int] -or $value -is [long] -or $value -is [double]) {
            $parts += "-$key $([string]$value)"
            continue
        }
        $parts += "-$key '" + ([string]$value).Replace("'", "''") + "'"
    }

    return ($parts -join ' ')
}
