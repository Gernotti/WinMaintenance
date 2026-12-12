function Clear-WindowsUpdateCache {
    <#
    .SYNOPSIS
        Leert den Windows-Update-Download-Cache sicher.

    .DESCRIPTION
        Stoppt die Windows-Update-Dienste wuauserv (Windows Update) sowie
        best-effort bits (Background Intelligent Transfer Service) und
        dosvc (Delivery Optimization), loescht den Inhalt von
        '%SystemRoot%\SoftwareDistribution\Download' und startet die zuvor
        laufenden Dienste wieder.

        Gesperrte oder gerade verwendete Dateien werden uebersprungen; der
        Schritt gilt dann trotzdem als erledigt, solange der Cache erfolgreich
        geleert werden konnte. Das Verhalten ist somit sicher gegenueber
        laufenden Updates oder ausstehenden Neustarts.

        Der Aufruf erfordert Administratorrechte. Das Wartungsskript fuehrt
        die Funktion im erhoehten Hauptprozess aus.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei
        verwendet.

    .EXAMPLE
        Clear-WindowsUpdateCache

    .EXAMPLE
        Clear-WindowsUpdateCache -LogPath 'C:\Temp\wartung.log'
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepName = 'Windows-Update-Cache leeren'
    $services = @('wuauserv', 'bits', 'dosvc')
    $previousStates = @{}

    try {
        $stopwatch = Start-MaintenanceStep -StepId 18 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        $cacheProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'Update-Cache' -LogPath $LogPath | Out-Null

        if (-not $PSCmdlet.ShouldProcess('Windows-Update-Cache', 'sicher leeren')) {
            Write-MaintenanceStepOutcome -Name 'Update-Cache' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -StepId 18 -Name $stepName -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
            return
        }

        # Dienststatus vor dem Eingriff merken, damit nur zuvor laufende
        # Dienste wieder gestartet werden.
        foreach ($serviceName in $services) {
            $service = Get-Service -Name $serviceName -ErrorAction SilentlyContinue
            if ($service) {
                $previousStates[$serviceName] = $service.Status
            }
        }

        # Zugehoerige Dienste best-effort anhalten.
        $stoppedServices = @()
        foreach ($serviceName in $services) {
            if (-not $previousStates.ContainsKey($serviceName)) {
                "Dienst '$serviceName' nicht gefunden - uebersprungen." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            if ($previousStates[$serviceName] -eq 'Running') {
                try {
                    Stop-Service -Name $serviceName -Force -ErrorAction Stop
                    $stoppedServices += $serviceName
                    "Dienst '$serviceName' gestoppt." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
                catch {
                    "Dienst '$serviceName' konnte nicht gestoppt werden: $($_.Exception.Message)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
            }
            else {
                "Dienst '$serviceName' war bereits gestoppt ($($previousStates[$serviceName]))." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }

        # Download-Cache leeren.
        $cachePath = [Environment]::ExpandEnvironmentVariables('%SystemRoot%\SoftwareDistribution\Download')
        $result = $null
        if (Test-Path -LiteralPath $cachePath) {
            "Leere Cache-Verzeichnis: $cachePath" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $result = Remove-TempDirectoryContent -Path $cachePath
            $mb = [math]::Round($result.FreedBytes / 1MB, 1)
            "$($result.DeletedFiles) Dateien und $($result.DeletedDirectories) Verzeichnisse geloescht, $($result.SkippedItems) Eintraege in Benutzung uebersprungen, $mb MB freigegeben." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            "Cache-Verzeichnis nicht vorhanden - uebersprungen." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        # Zuvor laufende Dienste wieder starten.
        foreach ($serviceName in $stoppedServices) {
            try {
                Start-Service -Name $serviceName -ErrorAction Stop
                "Dienst '$serviceName' wieder gestartet." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            catch {
                "Dienst '$serviceName' konnte nicht gestartet werden: $($_.Exception.Message)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceEvent -Message "Windows-Update-Cache: Dienst '$serviceName' konnte nicht gestartet werden." -EventID (Get-MaintenanceStepEventId -StepId 18 -Kind Warning) -Type Warning
            }
        }

        Write-MaintenanceStepOutcome -Name 'Update-Cache' -Status 'erledigt' -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -StepId 18 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Update-Cache' -Status 'gescheitert' -Reason $_.Exception.Message -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Windows-Update-Cache Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 18 -Kind Error) -Type Error
        throw
    }
}
