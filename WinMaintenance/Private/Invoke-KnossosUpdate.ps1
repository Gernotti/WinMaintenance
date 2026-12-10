function Invoke-KnossosUpdate {
    <#
    .SYNOPSIS
        Aktualisiert Knossos.NET, die installierten Kampagnen und die FSO-Engine.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Startet Knossos.NET, wartet auf eine
        ruhige Phase und beendet den Prozess nur, wenn ihn dieser Lauf
        gestartet hat. Knossos.NET prueft beim Start auf Aktualisierungen des
        Launchers, der installierten Kampagnen (Mods) und der FSO-Engine
        ('auto_update' und 'auto_update_fso_builds' in den Einstellungen).

        Laeuft der Launcher bereits, wird der Anbieter uebersprungen, damit
        keine Benutzersitzung beendet wird. Waehrend der Wartezeit blendet
        Wait-GameLauncherIdle die Fenster im Sekundentakt aus (-HideWindows).

    .PARAMETER TimeoutMinutes
        Hoechste Wartezeit in Minuten.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .EXAMPLE
        Invoke-KnossosUpdate -TimeoutMinutes 5
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [int]$TimeoutMinutes = 5,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepName = 'Knossos.NET'
    $installation = Get-KnossosInstallation

    if ($null -eq $installation) {
        $message = 'Knossos.NET nicht installiert - Anbieter uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Knossos.NET: nicht installiert, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 12 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    $running = @(Get-Process -Name 'Knossos.NET' -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
        $message = 'Knossos.NET laeuft bereits - Anbieter uebersprungen, um die Sitzung nicht zu beenden.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Knossos.NET: laeuft bereits, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 12 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('Knossos.NET', 'starten und Launcher, Kampagnen und Engine aktualisieren')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    $stopwatch = Start-MaintenanceStep -StepId 12 -Name $stepName
    Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

    $started = Get-Date
    $logPaths = @()
    if (-not [string]::IsNullOrWhiteSpace($installation.LogPath)) {
        $logPaths += $installation.LogPath
    }
    $waitTimedOut = $false

    try {
        "Knossos.NET: $($installation.ExePath)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Installierte Version: $($installation.Version)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        Start-Process -FilePath $installation.ExePath -WindowStyle Hidden | Out-Null
        if ($logPaths.Count -gt 0) {
            $wait = Wait-GameLauncherIdle -ProcessName @('Knossos.NET') `
                -TimeoutMinutes $TimeoutMinutes -MinimumSeconds 90 -IdleSeconds 30 `
                -LogPath $logPaths -HideWindows
        }
        else {
            $wait = Wait-GameLauncherIdle -ProcessName @('Knossos.NET') `
                -TimeoutMinutes $TimeoutMinutes -MinimumSeconds 90 -IdleSeconds 30 -HideWindows
        }
        $waitTimedOut = [bool]$wait.TimedOut

        $runtime = [TimeSpan]::FromSeconds($wait.ElapsedSeconds).ToString('mm\:ss')
        if ($wait.TimedOut) {
            "Knossos.NET: Zeitlimit nach $runtime erreicht; Ergebnis nicht ermittelbar, Downloads werden beim naechsten Lauf fortgesetzt." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        elseif (-not $wait.SawProcess) {
            "Knossos.NET: Launcher nach dem Start nicht beobachtet (Laufzeit $runtime)." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            "Knossos.NET: Start und Update-Pruefung nach $runtime abgeschlossen (Launcher, Kampagnen, Engine)." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        Complete-MaintenanceStep -StepId 12 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Knossos.NET-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 12 -Kind Error) -Type Error
        throw
    }
    finally {
        $stopped = Stop-StartedProcess -ProcessName @('Knossos.NET') -StartedAfter $started -GracefulOnly:$waitTimedOut
        if ($waitTimedOut) {
            $stillRunning = @(Get-Process -Name 'Knossos.NET' -ErrorAction SilentlyContinue)
            if ($stillRunning.Count -gt 0) {
                'Knossos.NET laeuft nach dem Zeitlimit weiter; der naechste Lauf prueft erneut.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }
        elseif (($stopped.Closed + $stopped.Forced) -gt 0) {
            'Knossos.NET beendet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }
}

# Namensvariante fuer Aufrufer, die den Produktnamen 'Knossos.NET' ausgeschrieben
# verwenden. Zeigt auf dieselbe Implementierung.
Set-Alias -Name 'Invoke-KnossosNetUpdate' -Value 'Invoke-KnossosUpdate' -Force
