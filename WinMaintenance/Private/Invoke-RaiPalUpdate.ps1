function Invoke-RaiPalUpdate {
    <#
    .SYNOPSIS
        Aktualisiert Rai Pal und stoesst den Spielescan an.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Das Programmupdate uebernimmt
        Update-RaiPalInstallation: Es vergleicht die installierte Version mit
        der neuesten GitHub-Veroeffentlichung und installiert bei Bedarf das
        stille NSIS-Setup aus 'updater-windows.zip'. Danach startet Rai Pal,
        damit der automatische Spielescan die zuvor aktualisierten Staende
        sieht; die Anwendung wird nach der ruhigen Phase wieder beendet. Das
        Rai-Pal-Fenster wird waehrend des Scans ueber
        'Wait-GameLauncherIdle -HideWindows' ausgeblendet.

        Liegt die Installation unter 'Program Files' und laeuft der Aufrufer
        nicht erhoeht, wird nur das Setup ueber eine UAC-Abfrage gestartet -
        ausser 'SuppressElevationPrompt' ist gesetzt. Im Wartungslauf installiert
        der erhoehte Elternprozess das Update vorab, sodass im
        Benutzerkontext keine Rueckfrage mehr anfaellt. Im eingeschraenkten
        Modus ('RestrictedMode') wird ein Update, das Administratorrechte
        verlangt, nicht heruntergeladen: Es gibt eine Warnung, und der
        automatische Spielescan laeuft mit der installierten Version weiter.

        Ist keine Netzwerkverbindung verfuegbar, gilt der Anbieter als
        uebersprungen, nicht als fehlgeschlagen.

    .PARAMETER TimeoutMinutes
        Hoechste Wartezeit fuer Update und Scan in Minuten.

    .PARAMETER SuppressElevationPrompt
        Keine UAC-Abfrage. Ein noetiges Update, das Administratorrechte
        verlangt, gilt dann als fehlgeschlagen statt still zu warten, sofern
        nicht 'RestrictedMode' gesetzt ist.

    .PARAMETER RestrictedMode
        Eingeschraenkter Benutzermodus ohne UAC. Ein Programm-Update, das
        Administratorrechte verlangt, wird mit Warnung uebersprungen; der
        Spielescan wird trotzdem ausgefuehrt.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .EXAMPLE
        Invoke-RaiPalUpdate -TimeoutMinutes 5
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [int]$TimeoutMinutes = 5,

        [switch]$SuppressElevationPrompt,

        [switch]$RestrictedMode,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepName = 'Rai Pal'
    $installation = Get-RaiPalInstallation

    if ($null -eq $installation) {
        $message = 'Rai Pal nicht installiert - Anbieter uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Rai Pal: nicht installiert, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    $running = @(Get-Process -Name 'Rai-Pal', 'RaiPal' -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
        $message = 'Rai Pal laeuft bereits - Anbieter uebersprungen, um die Sitzung nicht zu beenden.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Rai Pal: laeuft bereits, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('Rai Pal', 'aktualisieren und Spielescan anstossen')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    $stopwatch = Start-MaintenanceStep -StepId 10 -Name $stepName
    Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

    $started = Get-Date

    try {
        $install = Update-RaiPalInstallation -Installation $installation -SuppressElevationPrompt:($SuppressElevationPrompt -or $RestrictedMode) -RestrictedMode:$RestrictedMode -LogPath $LogPath

        if ($install.Status -eq 'offline' -or $install.Status -eq 'abgebrochen') {
            Complete-MaintenanceStep -StepId 10 -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $install.Message -LogPath $LogPath
            Write-MaintenanceEvent -Message $install.Message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
            Write-Warning $install.Message
            return
        }

        $updateSkipped = $false
        $availableVersion = ''
        if ($install.Status -eq 'erhoeht-erforderlich') {
            if (-not $RestrictedMode) {
                # Ohne Erhoehung laesst sich die Installation unter Program Files
                # nicht beschreiben; im erhoehten Lauf ist das ein Fehler des
                # Schritts, keine stille Auslassung.
                throw $install.Message
            }
            $updateSkipped = $true
            if ($null -ne $install.PSObject.Properties['AvailableVersion']) {
                $availableVersion = [string]$install.AvailableVersion
            }
            Write-MaintenanceEvent -Message $install.Message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
            Write-Warning $install.Message
        }

        $updated = $install.Status -eq 'aktualisiert'

        # Scan anstossen: Rai Pal scannt beim Start automatisch.
        Start-Process -FilePath $installation.ExePath -WindowStyle Hidden | Out-Null
        $scanTimeout = [Math]::Max(1, [Math]::Min(4, $TimeoutMinutes - 2))
        $wait = Wait-GameLauncherIdle -ProcessName @('Rai-Pal', 'RaiPal') -TimeoutMinutes $scanTimeout `
            -MinimumSeconds 30 -IdleSeconds 15 -LogPath $installation.LogPath -HideWindows

        $runtime = [TimeSpan]::FromSeconds($wait.ElapsedSeconds).ToString('mm\:ss')
        if ($wait.TimedOut) {
            "Rai Pal: Scan nach $runtime noch nicht abgeschlossen; Anwendung wird beendet." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            "Rai Pal: Scan nach $runtime angestossen und abgewartet." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if ($updated) {
            "Rai Pal: aktualisiert auf $($install.Version)." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        elseif ($updateSkipped) {
            $versionText = if ([string]::IsNullOrWhiteSpace($availableVersion)) { 'Update' } else { "Update $availableVersion" }
            "Rai Pal: Version $($installation.Version) beibehalten ($versionText verfuegbar, Programm-Update uebersprungen)." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            "Rai Pal: bereits aktuell ($($installation.Version))." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        Complete-MaintenanceStep -StepId 10 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Rai-Pal-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Error) -Type Error
        throw
    }
    finally {
        $stopped = Stop-StartedProcess -ProcessName @('Rai-Pal', 'RaiPal') -StartedAfter $started
        if (($stopped.Closed + $stopped.Forced) -gt 0) {
            'Rai Pal beendet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }
}
