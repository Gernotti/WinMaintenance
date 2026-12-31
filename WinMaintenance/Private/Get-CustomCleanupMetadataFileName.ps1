function Get-CustomCleanupMetadataFileName {
    <#
    .SYNOPSIS
        Liefert die zulaessigen Verzeichnisverwaltungsdateien.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Dateien, die nur der Verwaltung
        eines Verzeichnisses durch Betriebssystem oder Dateimanager dienen,
        gelten bei der Kategorie "loeschen falls leer" nicht als Inhalt.
        Die Namen werden ohne Ruecksicht auf Gross-/Kleinschreibung
        verglichen.

    .OUTPUTS
        System.String[] mit den Dateinamen.

    .EXAMPLE
        Get-CustomCleanupMetadataFileName
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    return @(
        'desktop.ini'
        'Thumbs.db'
        'ehthumbs.db'
        'ehthumbs_vista.db'
        '.DS_Store'
        '.directory'
        '.localized'
    )
}
