function Invoke-UbisoftConnectUpdate {
    <#
    .SYNOPSIS
        Aktualisiert Ubisoft Connect und die darueber verwalteten Spiele.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Startet Ubisoft Connect still
        ('-uplay_silent'), aktiviert fuer die Dauer des Laufs das automatische
        Patchen in 'settings.yaml' und stellt die Benutzereinstellung danach
        wieder her. Der Launcher verwaltet Download und Installation selbst;
        ein Ergebnis je Spiel meldet er nicht zurueck. Das Protokoll nennt
        deshalb Laufzeit und Erkenntnisstand.

        Ubisoft Connect zeigt trotz stillem Start kurz ein Fenster. Waehrend
        der Wartezeit blendet Wait-GameLauncherIdle die Fenster des Launchers
        im Sekundentakt aus (-HideWindows), sodass nichts auf dem Bildschirm
        erscheint.

        Laeuft der Launcher bereits, wird der Schritt uebersprungen, damit
        keine Benutzersitzung beendet wird. Der Aufrufer muss erhoeht sein,
        wenn der Launcher unter 'Program Files' liegt; im Vollwartungslauf ist
        das der Fall.

    .PARAMETER TimeoutMinutes
        Hoechste Wartezeit in Minuten.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .EXAMPLE
        Invoke-UbisoftConnectUpdate -TimeoutMinutes 5
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [int]$TimeoutMinutes = 5,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepName = 'Ubisoft Connect'
    $installation = Get-UbisoftConnectInstallation

    if ($null -eq $installation) {
        $message = 'Ubisoft Connect nicht installiert - Anbieter uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Ubisoft Connect: nicht installiert, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    $running = @(Get-Process -Name 'UbisoftConnect', 'upc' -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
        $message = 'Ubisoft Connect laeuft bereits - Anbieter uebersprungen, um die Sitzung nicht zu beenden.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Ubisoft Connect: laeuft bereits, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('Ubisoft Connect', 'stillen Start ausfuehren und Spiele aktualisieren')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    $stopwatch = Start-MaintenanceStep -StepId 10 -Name $stepName
    Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

    $started = Get-Date
    $autoPatchingChanged = $false

    try {
        "Ubisoft Connect: $($installation.LauncherPath)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Installierte Version: $($installation.Version)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Bekannte Spielordner: $($installation.GameDirectories.Count)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if (Test-Path -LiteralPath $installation.SettingsPath) {
            $original = Update-UbisoftAutoPatchingSetting -Path $installation.SettingsPath -Enabled $true
            if ($null -ne $original) {
                $autoPatchingChanged = $true
                'Auto-Patching war deaktiviert und wird fuer diesen Lauf aktiviert.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            elseif ($installation.AutoPatchingEnabled -eq $true) {
                'Auto-Patching ist bereits aktiv.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            else {
                'Auto-Patching-Einstellung nicht gefunden; Start ohne Aenderung der Einstellungen.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }
        else {
            "Einstellungsdatei fehlt: $($installation.SettingsPath)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        Start-Process -FilePath $installation.LauncherPath -ArgumentList '-uplay_silent' -WindowStyle Hidden | Out-Null
        $wait = Wait-GameLauncherIdle -ProcessName @('UbisoftConnect', 'upc', 'UplayWebCore') `
            -TimeoutMinutes $TimeoutMinutes -MinimumSeconds 90 -IdleSeconds 20 -HideWindows

        if (-not $wait.SawProcess) {
            # Kaltstart kann laenger dauern; ein zweiter Startversuch faengt
            # den Fall ab, bevor der Anbieter als "nicht beobachtet" gilt.
            'Ubisoft Connect: Launcher im ersten Anlauf nicht beobachtet; zweiter Startversuch.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Start-Process -FilePath $installation.LauncherPath -ArgumentList '-uplay_silent' -WindowStyle Hidden | Out-Null
            $repeat = Wait-GameLauncherIdle -ProcessName @('UbisoftConnect', 'upc', 'UplayWebCore') `
                -TimeoutMinutes $TimeoutMinutes -MinimumSeconds 60 -IdleSeconds 20 -HideWindows
            $wait = [pscustomobject]@{
                ElapsedSeconds = [Math]::Round($wait.ElapsedSeconds + $repeat.ElapsedSeconds, 1)
                TimedOut = $repeat.TimedOut
                SawProcess = $repeat.SawProcess
            }
        }

        $runtime = [TimeSpan]::FromSeconds($wait.ElapsedSeconds).ToString('mm\:ss')
        if ($wait.TimedOut) {
            $timeoutMessage = "Ubisoft Connect: Zeitlimit nach $runtime erreicht; Ergebnis nicht ermittelbar, Downloads werden beim naechsten Lauf fortgesetzt."
            $timeoutMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message $timeoutMessage -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
        }
        elseif (-not $wait.SawProcess) {
            "Ubisoft Connect: Launcher nach dem Start nicht beobachtet (Laufzeit $runtime)." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            "Ubisoft Connect: stiller Start und Update-Pruefung nach $runtime abgeschlossen; Ergebnis je Spiel nicht ermittelbar." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        Complete-MaintenanceStep -StepId 10 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Ubisoft-Connect-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Error) -Type Error
        throw
    }
    finally {
        $stopped = Stop-StartedProcess -ProcessName @('UbisoftConnect', 'upc', 'UplayWebCore') -StartedAfter $started
        if (($stopped.Closed + $stopped.Forced) -gt 0) {
            'Ubisoft Connect beendet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if ($autoPatchingChanged) {
            try {
                $restored = Update-UbisoftAutoPatchingSetting -Path $installation.SettingsPath -Enabled $false
                if ($null -ne $restored) {
                    'Auto-Patching wieder auf die Benutzereinstellung zurueckgesetzt.' |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
            }
            catch {
                Write-MaintenanceEvent -Message "Ubisoft-Auto-Patching konnte nicht zurueckgesetzt werden: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Error) -Type Error
                Write-Warning "Auto-Patching konnte nicht zurueckgesetzt werden: $($_.Exception.Message)"
            }
        }
    }
}
