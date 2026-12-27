function Invoke-MetaHorizonUpdate {
    <#
    .SYNOPSIS
        Aktualisiert Meta Horizon Link und die installierte Spielebibliothek.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Startet den Meta-Horizon-Client
        versteckt im Benutzerkontext. Der Client prueft beim Start selbst
        auf Aktualisierungen des Kernpakets (oculus-client) und der
        installierten Spielebibliothek; die eigentlichen Paketwechsel
        uebernimmt der Dienst OVRLibraryService ueber OVRLibrarian.

        Vor und nach dem Start werden die Kernversion aus dem Manifest
        'Manifests\oculus-client.json' und die installierten Anwendungen aus
        'Software\Manifests\*.json' gelesen. Aenderungen an Version oder
        VersionCode werden mit alter und neuer Version protokolliert.

        Die Wartezeit ignoriert kleine E/A-Aenderungen des Clients als
        Hintergrundrauschen (-IoNoiseThresholdBytes 64 KiB), damit ein
        weiterlaufender Client die ruhige Phase nicht verhindert. Ein
        Zeitlimit wird als Warnung protokolliert.

        Laeuft bereits ein Prozess aus der Installation (Client,
        OVRLibrarian, OculusDash oder ein installiertes Spiel unter
        'Software\Software'), wird der Anbieter uebersprungen, damit keine
        Benutzersitzung beendet wird. Waehrend der Wartezeit blendet
        Wait-GameLauncherIdle die Fenster im Sekundentakt aus
        (-HideWindows). Beendet werden nur UI-Prozesse, die dieser Lauf
        selbst gestartet hat (Client, OVRLibrarian, OculusDash,
        OculusClient und RemoteDesktopCompanion). OVRServer_x64 bleibt
        bewusst unangetastet: Der Dienst OVRService startet ihn nach einem
        Beenden sofort neu und startet dabei Client.exe sichtbar erneut.
        Nach dem Beenden blendet ein kurzer Nachlauf neu gestartete
        UI-Prozesse aus und beendet sie erneut.

    .PARAMETER TimeoutMinutes
        Hoechste Wartezeit in Minuten.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .EXAMPLE
        Invoke-MetaHorizonUpdate -TimeoutMinutes 3
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [int]$TimeoutMinutes = 3,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepName = 'Meta Horizon Link'
    $installation = Get-MetaHorizonInstallation

    if ($null -eq $installation) {
        $message = 'Meta Horizon Link nicht installiert - Anbieter uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Meta Horizon Link: nicht installiert, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 8 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    $installPath = if ($null -ne $installation.PSObject.Properties['InstallPath']) { [string]$installation.InstallPath } else { '' }
    $clientPath = if ($null -ne $installation.PSObject.Properties['ClientPath']) { [string]$installation.ClientPath } else { '' }
    $logFilePath = if ($null -ne $installation.PSObject.Properties['LogPath']) { [string]$installation.LogPath } else { '' }
    $installVersion = if ($null -ne $installation.PSObject.Properties['Version']) { [string]$installation.Version } else { '' }
    $clientVersion = if ($null -ne $installation.PSObject.Properties['ClientVersion']) { [string]$installation.ClientVersion } else { '' }

    if ([string]::IsNullOrWhiteSpace($clientPath) -or -not (Test-Path -LiteralPath $clientPath -PathType Leaf)) {
        $message = 'Meta Horizon Link: Client.exe nicht gefunden - Anbieter uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Meta Horizon Link: Client.exe nicht gefunden, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 8 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    $running = @(Get-MetaHorizonRunningProcess -InstallPath $installPath)
    if ($running.Count -gt 0) {
        $message = 'Meta Horizon Link oder ein installiertes Spiel laeuft bereits - Anbieter uebersprungen, um die Sitzung nicht zu beenden.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Meta Horizon Link: laeuft bereits, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 8 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('Meta Horizon Link', 'Client starten und Programm sowie Spielebibliothek aktualisieren')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    $stopwatch = Start-MaintenanceStep -StepId 8 -Name $stepName
    Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

    $started = Get-Date

    try {
        "Meta Horizon Link: $installPath" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Installierte Version: $installVersion (Client $clientVersion)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $coreBefore = $null
        if (-not [string]::IsNullOrWhiteSpace($installPath)) {
            $coreBefore = Get-MetaHorizonCoreState -InstallPath $installPath
        }
        if ($null -ne $coreBefore) {
            "Kern (oculus-client): Version $($coreBefore.Version), Code $($coreBefore.VersionCode)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        $applicationsBefore = @()
        if (-not [string]::IsNullOrWhiteSpace($installPath)) {
            $applicationsBefore = @(Get-MetaHorizonLibraryApplication -InstallPath $installPath)
        }
        "Bibliothek: $($applicationsBefore.Count) installierte Anwendung(en) vor dem Start." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        foreach ($application in $applicationsBefore) {
            "  - $($application.Name): $($application.Version) (Code $($application.VersionCode))" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        $logPaths = @()
        if (-not [string]::IsNullOrWhiteSpace($logFilePath)) {
            $logPaths += $logFilePath
            $logDirectory = Split-Path -Parent $logFilePath
            if (-not [string]::IsNullOrWhiteSpace($logDirectory)) {
                foreach ($candidate in @('OVRLibrarian.log', 'OVRLibraryService.log')) {
                    $candidatePath = Join-Path $logDirectory $candidate
                    if ($candidatePath -ne $logFilePath) {
                        $logPaths += $candidatePath
                    }
                }
            }
        }

        Start-Process -FilePath $clientPath -WindowStyle Hidden | Out-Null
        if ($logPaths.Count -gt 0) {
            $wait = Wait-GameLauncherIdle -ProcessName @('Client', 'OVRLibrarian') `
                -TimeoutMinutes $TimeoutMinutes -MinimumSeconds 45 -IdleSeconds 20 `
                -IoNoiseThresholdBytes 65536 -LogPath $logPaths -HideWindows
        }
        else {
            $wait = Wait-GameLauncherIdle -ProcessName @('Client', 'OVRLibrarian') `
                -TimeoutMinutes $TimeoutMinutes -MinimumSeconds 45 -IdleSeconds 20 `
                -IoNoiseThresholdBytes 65536 -HideWindows
        }

        $runtime = [TimeSpan]::FromSeconds($wait.ElapsedSeconds).ToString('mm\:ss')
        if ($wait.TimedOut) {
            $timeoutMessage = "Meta Horizon Link: Zeitlimit nach $runtime erreicht; Synchronisierung nicht abgeschlossen."
            $timeoutMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message $timeoutMessage -EventID (Get-MaintenanceStepEventId -StepId 8 -Kind Warning) -Type Warning
        }
        elseif (-not $wait.SawProcess) {
            "Meta Horizon Link: Client nach dem Start nicht beobachtet (Laufzeit $runtime)." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            "Meta Horizon Link: Start und Update-Pruefung nach $runtime abgeschlossen." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        $coreAfter = $null
        if (-not [string]::IsNullOrWhiteSpace($installPath)) {
            $coreAfter = Get-MetaHorizonCoreState -InstallPath $installPath
        }
        $coreChanged = $false
        if ($null -ne $coreBefore -and $null -ne $coreAfter) {
            $versionChanged = [string]$coreBefore.Version -ne [string]$coreAfter.Version
            $codeChanged = [string]$coreBefore.VersionCode -ne [string]$coreAfter.VersionCode
            if ($versionChanged -or $codeChanged) {
                $coreChanged = $true
                "Meta Horizon Link: Kern aktualisiert: $($coreBefore.Version) (Code $($coreBefore.VersionCode)) -> $($coreAfter.Version) (Code $($coreAfter.VersionCode))" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }

        $applicationsAfter = @()
        if (-not [string]::IsNullOrWhiteSpace($installPath)) {
            $applicationsAfter = @(Get-MetaHorizonLibraryApplication -InstallPath $installPath)
        }
        $beforeByName = @{}
        foreach ($application in $applicationsBefore) {
            $beforeByName[[string]$application.Name] = $application
        }
        $updatedApplications = @()
        foreach ($application in $applicationsAfter) {
            $key = [string]$application.Name
            if (-not $beforeByName.ContainsKey($key)) {
                $updatedApplications += "$key (neu: $($application.Version))"
                continue
            }
            $previous = $beforeByName[$key]
            if ([string]$previous.Version -ne [string]$application.Version -or
                [string]$previous.VersionCode -ne [string]$application.VersionCode) {
                $updatedApplications += "$key ($($previous.Version) -> $($application.Version))"
            }
        }
        foreach ($updated in $updatedApplications) {
            "  Bibliothek aktualisiert: $updated" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        $coreStatus = if ($coreChanged) { 'aktualisiert' } else { 'unveraendert' }
        "Meta Horizon Link: Kern $coreStatus; Bibliothek: $($updatedApplications.Count) von $($applicationsAfter.Count) Anwendungen aktualisiert." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        Complete-MaintenanceStep -StepId 8 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Meta-Horizon-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 8 -Kind Error) -Type Error
        throw
    }
    finally {
        $cleanupNames = @('Client', 'OVRLibrarian', 'OculusDash', 'OculusClient', 'RemoteDesktopCompanion')
        $closedTotal = 0
        $forcedTotal = 0
        # OVRServer_x64 bleibt dem Dienst ueberlassen: Ein Beenden startet den
        # Dienst neu, der OVRServer_x64 und kurz danach ein sichtbares
        # Client.exe erneut startet. Deshalb nur UI-Prozesse beenden und in
        # einem kurzen Nachlauf neu auftauchende Fenster erneut ausblenden
        # und beenden.
        for ($attempt = 0; $attempt -lt 4; $attempt++) {
            Hide-GameLauncherWindow -ProcessName $cleanupNames | Out-Null
            $stopped = Stop-StartedProcess -ProcessName $cleanupNames -StartedAfter $started
            $closedTotal += [int]$stopped.Closed
            $forcedTotal += [int]$stopped.Forced
            if ($attempt -lt 3) {
                Start-Sleep -Milliseconds 750
            }
        }
        Hide-GameLauncherWindow -ProcessName $cleanupNames | Out-Null
        if (($closedTotal + $forcedTotal) -gt 0) {
            'Meta Horizon Link beendet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }
}
