function Write-MaintenanceLogSection {
    <#
    .SYNOPSIS
        Schreibt eine Abschnittsueberschrift in die Tageslogdatei.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Haengt eine Ueberschrift mit
        Zeitstempel an die Logdatei an. Alle Wartungsschritte schreiben ihre
        Ausgabe in dieselbe Tagesdatei
        'WinMaintenance_YYYY-MM-DD.log' im Benutzerprofil.

    .PARAMETER Name
        Anzeigename des Abschnitts (z. B. 'SFC (erste Runde)').

    .PARAMETER LogPath
        Zieldatei. Ohne Angabe wird die Tageslogdatei des Moduls verwendet.

    .EXAMPLE
        Write-MaintenanceLogSection -Name 'SFC (erste Runde)'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $line = "`n=== $Name | $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ==="
    $line | Write-MaintenanceLogOutput -LogPath $LogPath
}
