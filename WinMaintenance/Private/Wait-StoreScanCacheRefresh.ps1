function Wait-StoreScanCacheRefresh {
    <#
    .SYNOPSIS
        Wartet nach dem Start des Store-Scan-Tasks auf die Cache-Aktualisierung.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Der Store-Scan-Task
        ScanForUpdatesAsUser laeuft asynchron; die Store-CLI liest ihren
        Katalog aus einem Cache. Die Wartezeit erhoeht die Chance, dass die
        CLI bereits den aktualisierten Katalog sieht.

        Die Wartezeit ist bewusst hier gebuendelt, damit sie an genau einer
        Stelle steht: Die Tests ersetzen diese Funktion, statt pro Test
        15 Sekunden zu blockieren.

    .PARAMETER Seconds
        Wartezeit in Sekunden (Standard 15). 0 wartet nicht und ist fuer
        Tests sowie fuer eine bewusst abgeschaltete Wartezeit gedacht.

    .PARAMETER LogPath
        Zieldatei fuer die Protokollzeile. Ohne Angabe wird die
        Tageslogdatei des Moduls verwendet.

    .EXAMPLE
        Wait-StoreScanCacheRefresh

    .EXAMPLE
        Wait-StoreScanCacheRefresh -Seconds 30 -LogPath 'C:\Users\Michael\WinMaintenance_2026-11-12.log'
    #>
    [CmdletBinding()]
    param(
        [ValidateRange(0, 600)]
        [int]$Seconds = 15,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    "Store-Scan-Task (ScanForUpdatesAsUser) gestartet; $Seconds Sekunden Wartezeit fuer Cache-Aktualisierung." |
        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

    if ($Seconds -gt 0) {
        Start-Sleep -Seconds $Seconds
    }
}
