function Get-MaintenanceStagingRoot {
    <#
    .SYNOPSIS
        Liefert den stabilen Staging-Ordner fuer Laufzeitdateien eines Schritts.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Der Ordner liegt bewusst unter
        '%LOCALAPPDATA%\WinMaintenance\staging' und nicht unter '%TEMP%'.

        Hintergrund: Der Schritt 'Datentraegerbereinigung' leert als ersten
        Unterpunkt das Benutzer-Temp. Liegen die Aufnahmeordner und
        Steuerdateien eines Schritts unter '%TEMP%', werden sie von diesem
        Unterpunkt geloescht. Im Lauf 13.12.2026 fehlte dadurch die
        Prozessaufnahme vor dem Watchdog-Kill von 'cleanmgr'; die Aufnahme
        nach dem Kill enthielt den beendeten Prozess nicht mehr.

        Der Ordner wird bei Bedarf angelegt. Ein Rueckfall auf '%TEMP%'
        erfolgt nur, wenn '%LOCALAPPDATA%' nicht gesetzt ist.

    .EXAMPLE
        $staging = Get-MaintenanceStagingRoot

    .OUTPUTS
        System.String (vollstaendiger Pfad des Staging-Ordners).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $base = if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        Join-Path $env:LOCALAPPDATA 'WinMaintenance\staging'
    }
    else {
        Join-Path ([IO.Path]::GetTempPath()) 'WinMaintenance\staging'
    }

    if (-not (Test-Path -LiteralPath $base)) {
        New-Item -ItemType Directory -Path $base -Force | Out-Null
    }

    return $base
}
