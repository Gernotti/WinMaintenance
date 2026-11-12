function Invoke-StoreScanTask {
    <#
    .SYNOPSIS
        Startet best-effort den Store-Scan-Task und wartet die Cache-Aktualisierung ab.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Die Store-CLI nutzt einen Cache, der
        erst durch einen Scan (z. B. durch das Store-GUI) aktuell wird; sonst
        werden Updates wie Windows-Editor oder WinSCP nicht angeboten. Der Task
        ScanForUpdatesAsUser laeuft asynchron, deshalb folgt eine kurze
        Wartezeit (siehe Wait-StoreScanCacheRefresh).

        Der Ablauf ist bewusst best-effort: Fehlt der Task oder laesst er sich
        nicht starten, laeuft die Store-Suche ohne vorherige Cache-Aktualisierung
        weiter. Der Testschalter WINMAINTENANCE_TEST_NO_STORE_SCAN_WAIT=1
        ueberspringt Taskstart und Wartezeit (die Integrationstests starten das
        Skript in eigenen Kindprozessen, die keine Funktions-Stubs erben).

    .PARAMETER LogPath
        Zieldatei fuer die Protokollzeile. Ohne Angabe wird die
        Tageslogdatei des Moduls verwendet.

    .EXAMPLE
        Invoke-StoreScanTask
    #>
    [CmdletBinding()]
    param(
        [string]$LogPath = $script:MaintenanceLogFile
    )

    if ($env:WINMAINTENANCE_TEST_NO_STORE_SCAN_WAIT -eq '1') {
        Write-Verbose 'Store-Scan-Task per Testschalter uebersprungen (kein Taskstart, keine Wartezeit).'
        return
    }

    try {
        $scanTask = Get-ScheduledTask -TaskName 'ScanForUpdatesAsUser' -TaskPath '\Microsoft\Windows\InstallService\' -ErrorAction Stop
        Start-ScheduledTask -InputObject $scanTask
        Wait-StoreScanCacheRefresh -LogPath $LogPath
    }
    catch {
        Write-Verbose ('Store-Scan-Task konnte nicht gestartet werden: ' + $_.Exception.Message)
    }
}
