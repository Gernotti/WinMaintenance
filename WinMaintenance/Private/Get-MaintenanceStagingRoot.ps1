function Get-MaintenanceStagingRoot {
    <#
    .SYNOPSIS
        Liefert den stabilen Staging-Ordner fuer Laufzeitdateien eines Schritts.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Der Ordner liegt im temporaeren
        Arbeitsverzeichnis des Laufs ('temp_WinMaintenance' neben dem
        Hauptskript bzw. im Rueckfall im systemeigenen Temp-Verzeichnis)
        und damit ausserhalb des Benutzer-Temps, das der Schritt
        'Datentraegerbereinigung' als ersten Unterpunkt leert.

        Hintergrund: Liegen die Aufnahmeordner und Steuerdateien eines
        Schritts im Benutzer-Temp, werden sie von diesem Unterpunkt
        geloescht. Im Lauf 13.12.2026 fehlte dadurch die Prozessaufnahme
        vor dem Watchdog-Kill von 'cleanmgr'; die Aufnahme nach dem Kill
        enthielt den beendeten Prozess nicht mehr.

        Der Ordner wird bei Bedarf angelegt.

    .EXAMPLE
        $staging = Get-MaintenanceStagingRoot

    .OUTPUTS
        System.String (vollstaendiger Pfad des Staging-Ordners).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $base = Join-Path (Get-MaintenanceTempRoot) 'WinMaintenance_staging'

    if (-not (Test-Path -LiteralPath $base)) {
        New-Item -ItemType Directory -Path $base -Force | Out-Null
    }

    return $base
}
