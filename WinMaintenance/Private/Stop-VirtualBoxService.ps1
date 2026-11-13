function Stop-VirtualBoxService {
    <#
    .SYNOPSIS
        Stellt den Zustand des VirtualBox-Dienstes VBoxSDS wieder her.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Wird am Ende des Schritts
        'VirtualBox-Update' aufgerufen und arbeitet den Zustand ab, den
        'Start-VirtualBoxService' hinterlassen hat:

          1. Wurde der Dienst vom Schritt gestartet, wird er wieder gestoppt.
          2. Wurde der Startmodus von 'Deaktiviert' auf 'Manuell' geaendert,
             wird er wieder auf 'Deaktiviert' zurueckgestellt.
          3. War der Dienst bereits vor dem Schritt aktiv, bleibt er
             unangetastet.

        Fehler beim Stoppen oder Zurueckstellen werden protokolliert, aber
        nicht weitergereicht: Der Wartungsschritt ist zu diesem Zeitpunkt
        bereits abgeschlossen.

    .PARAMETER State
        Zustandsobjekt aus 'Start-VirtualBoxService'.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    if ($null -eq $State -or -not $State.Found) {
        return
    }

    if ($State.Started) {
        try {
            Stop-Service -Name $State.ServiceName -Force -ErrorAction Stop
            "Dienst '$($State.ServiceName)' wieder gestoppt." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        catch {
            "Dienst '$($State.ServiceName)' konnte nicht gestoppt werden: $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }

    if ($State.StartModeChanged -and $State.OriginalStartMode -eq 'Deaktiviert') {
        try {
            Set-Service -Name $State.ServiceName -StartupType Disabled -ErrorAction Stop
            "Dienst '$($State.ServiceName)' wieder auf 'Deaktiviert' gestellt." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        catch {
            "Dienst '$($State.ServiceName)' konnte nicht auf 'Deaktiviert' gestellt werden: $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }
}
