function Invoke-EpicGamesLauncherUpdate {
    <#
    .SYNOPSIS
        Aktualisiert den Epic Games Launcher und dessen installierte Apps.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Startet den Launcher still
        ('-silent'), wartet auf eine ruhige Phase und vergleicht anschliessend
        die App-Versionen aus 'LauncherInstalled.dat'. Zusaetzlich wird die
        Launcher-Version vorher/nachher verglichen und ein bereitgestelltes
        Selbstupdate im Update-Ordner erkannt. Der Launcher aktualisiert
        sich selbst und die installierten Apps; die Funktion beendet nur die
        Prozesse, die sie selbst gestartet hat.

        Der neue Epic Games Launcher (EGLv2) bleibt als Tray-Anwendung aktiv
        und liest/schreibt auch nach abgeschlossener Update-Pruefung
        regelmaessig wenige Bytes. Die Wartezeit ignoriert deshalb kleine
        E/A-Aenderungen als Hintergrundrauschen (-IoNoiseThresholdBytes),
        damit sie nicht ins Zeitlimit laeuft. Die selbst gestarteten
        Prozesse werden am Ende auch nach einem Zeitlimit beendet.

        Waehrend der Wartezeit blendet 'Wait-GameLauncherIdle -HideWindows'
        die Fenster von Launcher, WebHelper und Updater im Sekundentakt aus.
        Damit bleibt auch ein Popup wie 'Update verfuegbar' unsichtbar.

        Versionsaenderungen werden numerisch verglichen. Meldet der Launcher
        eine aeltere Build-Nummer, erscheint das als Rueckschritt und nicht
        als Update.

        Laeuft der Launcher bereits, wird der Anbieter uebersprungen.

    .PARAMETER TimeoutMinutes
        Hoechste Wartezeit in Minuten.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .EXAMPLE
        Invoke-EpicGamesLauncherUpdate -TimeoutMinutes 5
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [int]$TimeoutMinutes = 5,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepName = 'Epic Games Launcher'
    $installation = Get-EpicGamesLauncherInstallation

    if ($null -eq $installation) {
        $message = 'Epic Games Launcher nicht installiert - Anbieter uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Epic Games Launcher: nicht installiert, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    $running = @(Get-Process -Name 'EpicGamesLauncher' -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
        $message = 'Epic Games Launcher laeuft bereits - Anbieter uebersprungen, um die Sitzung nicht zu beenden.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Epic Games Launcher: laeuft bereits, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('Epic Games Launcher', 'stillen Start ausfuehren und Apps aktualisieren')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    $stopwatch = Start-MaintenanceStep -StepId 10 -Name $stepName
    Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

    $started = Get-Date
    $before = @(Get-EpicInstalledApplication -ManifestPath $installation.ManifestPath)

    try {
        "Epic Games Launcher: $($installation.LauncherPath)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Installierte Version: $($installation.Version) (Launcher $($installation.LauncherVersion))" |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Bekannte Apps und Engines: $($before.Count)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        Start-Process -FilePath $installation.LauncherPath -ArgumentList '-silent' -WindowStyle Hidden | Out-Null
        $wait = Wait-GameLauncherIdle -ProcessName @('EpicGamesLauncher', 'EpicWebHelper', 'EpicGamesUpdater') `
            -TimeoutMinutes $TimeoutMinutes -MinimumSeconds 90 -IdleSeconds 30 -IoNoiseThresholdBytes 65536 -HideWindows

        $after = @(Get-EpicInstalledApplication -ManifestPath $installation.ManifestPath)
        $beforeByName = @{}
        foreach ($app in $before) { $beforeByName[$app.AppName] = $app.Version }

        $changed = @()
        $upgraded = @()
        $downgraded = @()
        foreach ($app in $after) {
            if ($beforeByName.ContainsKey($app.AppName) -and $beforeByName[$app.AppName] -ne $app.Version) {
                $changed += $app
                $previousVersion = [string]$beforeByName[$app.AppName]

                # Nicht jede Versionsaenderung ist ein Update: Epic meldet
                # gelegentlich eine aeltere Build-Nummer (Lauf 29.11.2026,
                # FabPlugin 0.0.23 -> 0.0.21). Numerisch vergleichen und die
                # Richtung im Log nennen.
                $direction = 'geaendert'
                $comparison = Compare-ApplicationVersion -Left $app.Version -Right $previousVersion
                if ($comparison -gt 0) {
                    $direction = 'aktualisiert'
                    $upgraded += $app
                }
                elseif ($comparison -lt 0) {
                    $direction = 'aeltere Version'
                    $downgraded += $app
                }

                "$($app.AppName): $previousVersion -> $($app.Version) ($direction)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }

        $runtime = [TimeSpan]::FromSeconds($wait.ElapsedSeconds).ToString('mm\:ss')
        $launcherState = ''
        $launcherVersionAfter = ''
        try {
            $afterInstallation = Get-EpicGamesLauncherInstallation
            if ($null -ne $afterInstallation) {
                $launcherVersionAfter = [string]$afterInstallation.LauncherVersion
            }
        }
        catch {
            Write-Verbose "Epic-Launcher-Version nach dem Lauf nicht lesbar: $($_.Exception.Message)"
        }
        $launcherVersionBefore = [string]$installation.LauncherVersion
        if (-not [string]::IsNullOrWhiteSpace($launcherVersionAfter) -and
            -not [string]::IsNullOrWhiteSpace($launcherVersionBefore) -and
            $launcherVersionAfter -ne $launcherVersionBefore) {
            $launcherComparison = Compare-ApplicationVersion -Left $launcherVersionAfter -Right $launcherVersionBefore
            if ($launcherComparison -gt 0) {
                $launcherState = 'aktualisiert'
                $launcherDirection = 'aktualisiert'
            }
            elseif ($launcherComparison -lt 0) {
                $launcherState = 'rueckschritt'
                $launcherDirection = 'aeltere Version'
            }
            else {
                $launcherState = 'geaendert'
                $launcherDirection = 'geaendert'
            }
            "Epic Games Launcher: $launcherVersionBefore -> $launcherVersionAfter ($launcherDirection)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            $stagedLauncherVersion = [string](Get-EpicStagedLauncherVersion)
            $installedLauncherVersion = if (-not [string]::IsNullOrWhiteSpace($launcherVersionAfter)) {
                $launcherVersionAfter
            }
            else {
                $launcherVersionBefore
            }
            if (-not [string]::IsNullOrWhiteSpace($stagedLauncherVersion) -and
                -not [string]::IsNullOrWhiteSpace($installedLauncherVersion) -and
                (Compare-ApplicationVersion -Left $stagedLauncherVersion -Right $installedLauncherVersion) -gt 0) {
                $launcherState = 'bereitgestellt'
                "Epic Games Launcher: Update auf $stagedLauncherVersion bereitgestellt; wird beim naechsten Start aktiv." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }

        $parts = @()
        switch ($launcherState) {
            'aktualisiert' { $parts += 'Launcher aktualisiert' }
            'rueckschritt' { $parts += 'Launcher-Rueckschritt' }
            'geaendert' { $parts += 'Launcher geaendert' }
            'bereitgestellt' { $parts += 'Launcher-Update bereitgestellt' }
        }
        if ($changed.Count -gt 0) {
            if ($upgraded.Count -gt 0) { $parts += "$($upgraded.Count) aktualisiert" }
            if ($downgraded.Count -gt 0) { $parts += "$($downgraded.Count) Rueckschritt(e)" }
            $neutralCount = $changed.Count - $upgraded.Count - $downgraded.Count
            if ($neutralCount -gt 0) { $parts += "$neutralCount geaendert" }
        }
        if ($parts.Count -gt 0) {
            "Epic Games Launcher: $($parts -join ', ') (Laufzeit $runtime)." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        elseif ($wait.TimedOut) {
            "Epic Games Launcher: Zeitlimit nach $runtime erreicht; Ergebnis nicht ermittelbar." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            "Epic Games Launcher: keine Aktualisierung erkannt (Laufzeit $runtime)." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        Complete-MaintenanceStep -StepId 10 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Epic-Games-Launcher-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Error) -Type Error
        throw
    }
    finally {
        $stopped = Stop-StartedProcess -ProcessName @('EpicGamesLauncher', 'EpicWebHelper', 'EpicGamesUpdater') `
            -StartedAfter $started
        $stillRunning = @(Get-Process -Name 'EpicGamesLauncher', 'EpicWebHelper', 'EpicGamesUpdater' -ErrorAction SilentlyContinue)
        if ($stillRunning.Count -gt 0) {
            'Epic Games Launcher konnte nicht beendet werden; laeuft weiter.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        elseif (($stopped.Closed + $stopped.Forced) -gt 0) {
            'Epic Games Launcher beendet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }
}
