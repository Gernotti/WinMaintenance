function Stop-InstallerStartedApplication {
    <#
    .SYNOPSIS
        Beendet Anwendungen, die ein Paket-Installer waehrend des Schritts gestartet hat.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Prueft je Eintrag aus
        Get-InstallerStartedApplication, ob das Programm schon vor dem Upgrade
        lief. Lief es bereits, bleibt es unangetastet: Das Upgrade hat es dann
        nur neu gestartet, und die Sitzung des Benutzers soll erhalten bleiben.

        Andernfalls beendet Stop-StartedProcess die waehrend des Schritts
        gestarteten Prozesse (Fenster schliessen, nach der Karenzzeit hart).
        So bleibt zum Beispiel die Ollama-Tray-App nicht unaufgefordert im
        Vordergrund stehen.

        Die Funktion wirft nicht: Ein nicht beendbarer Prozess darf den
        Chocolatey-Schritt nicht scheitern lassen. Beendete Programme und
        uebersprungene Ausnahmen stehen im Tageslog.

    .PARAMETER StartedAfter
        Zeitpunkt, ab dem ein Prozess als vom Installer gestartet gilt.

    .PARAMETER RunningBefore
        Prozessnamen, die vor dem Upgrade bereits liefen. Sie werden nicht
        beendet.

    .PARAMETER LogPath
        Zieldatei fuer die Logzeilen. Ohne Angabe die Tageslogdatei.

    .EXAMPLE
        Stop-InstallerStartedApplication -StartedAfter $start -RunningBefore @('ollama app')

    .NOTES
        Gegenstueck zu den Spiel-Launchern: Dort beendet Stop-StartedProcess
        ausschliesslich Prozesse, die der Lauf selbst gestartet hat.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Beendet ausschliesslich Prozesse, die der Installer waehrend dieses Laufs gestartet hat.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [datetime]$StartedAfter,

        [string[]]$RunningBefore = @(),

        [string]$LogPath = $script:MaintenanceLogFile
    )

    foreach ($application in (Get-InstallerStartedApplication)) {
        $processNames = @($application.ProcessName)
        $wasRunningBefore = @($RunningBefore | Where-Object { $processNames -contains $_ })
        if ($wasRunningBefore.Count -gt 0) {
            "$($application.Name): lief bereits vor dem Update - nicht beendet." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            continue
        }

        try {
            $stopped = Stop-StartedProcess -ProcessName $processNames -StartedAfter $StartedAfter
        }
        catch {
            "$($application.Name): nach dem Update nicht beendbar - $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            continue
        }

        if ($null -ne $stopped -and ($stopped.Closed -gt 0 -or $stopped.Forced -gt 0)) {
            "$($application.Name): vom Installer gestartet und wieder beendet (hart: $($stopped.Forced))." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }
}
