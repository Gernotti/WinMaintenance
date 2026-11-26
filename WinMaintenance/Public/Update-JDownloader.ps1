function Update-JDownloader {
    <#
    .SYNOPSIS
        Aktualisiert JDownloader 2 ohne Downloads zu starten.

    .DESCRIPTION
        Startet JDownloader headless ('java -Djava.awt.headless=true -jar
        JDownloader.jar -forceupdate'), wartet auf einen Revisionswechsel und
        beendet den Prozess wieder. Dabei werden keine Downloads verarbeitet:
        Fuer die Dauer des Laufs steht 'autostartdownloadoption' auf 'NEVER'
        und die Linkgrabber-Autostartfunktion ist aus; beide Einstellungen
        werden anschliessend wiederhergestellt.

        Laeuft JDownloader bereits, wird der Schritt uebersprungen, damit keine
        laufende Sitzung beendet wird. Fehlt die Installation, wird der Schritt
        mit einer Warnung uebersprungen. Lehnt der JDownloader-Server eine
        Anfrage ab (HTTP 400/403/5xx), wiederholt der Updater sie je nach
        Fehler ueber einen anderen Endpunkt. Eine Ablehnung gilt deshalb erst
        dann als Warnung, wenn keine abgeschlossene Pruefung folgt; sonst
        bleibt die Revision unveraendert und der Schritt meldet 'bereits
        aktuell'.

        Der Ablauf laeuft im Benutzerkontext. Ist der Aufrufer erhoeht, wird
        der gesamte Schritt de-eleviert ausgefuehrt, damit die Konfiguration
        nicht mit Administratorrechten geschrieben wird. Startet der Updater
        nach der Pruefung eine Nachfolgeinstanz ('-afterupdate'), wird sie im
        Anschluss beendet, damit kein verwaister Headless-Prozess bleibt und
        der Kontext-Wrapper nicht blockiert.

    .PARAMETER Path
        Optionaler Installationsordner von JDownloader.

    .PARAMETER TimeoutMinutes
        Maximale Wartezeit auf den Abschluss des Updates (Standard 5 Minuten).

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Tageslogdatei verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute De-Elevation im Kindprozess.

    .EXAMPLE
        Update-JDownloader
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$Path,

        [int]$TimeoutMinutes = 5,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation
    )

    $stepName = 'JDownloader'
    $installation = Get-JDownloaderInstallation -Path $Path
    if ($null -eq $installation) {
        $message = 'JDownloader nicht gefunden - Schritt uebersprungen.'
        $skipStopwatch = Start-MaintenanceStep -StepId 13 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $skipStopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if ($installation.Running) {
        $message = 'JDownloader laeuft bereits - Schritt uebersprungen, um die Sitzung nicht zu beenden.'
        $skipStopwatch = Start-MaintenanceStep -StepId 13 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $skipStopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if ([string]::IsNullOrWhiteSpace($installation.JavaPath)) {
        $message = 'Keine java.exe fuer JDownloader gefunden - Schritt uebersprungen.'
        $skipStopwatch = Start-MaintenanceStep -StepId 13 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $skipStopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('JDownloader', 'Updater headless ausfuehren und Downloads fuer den Lauf deaktivieren')) {
        $skipStopwatch = Start-MaintenanceStep -StepId 13 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $skipStopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        $tempDirectory = Join-Path $env:TEMP ('WinMaintenance_JDownloader_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'jdownloader-update.ps1'
        $childLog = Join-Path $tempDirectory 'child.log'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path
        $escapedLogPath = $LogPath.Replace("'", "''")

        $pathArgument = ''
        if ($Path) {
            $escapedPath = $Path.Replace("'", "''")
            $pathArgument = "-Path '$escapedPath'"
        }

        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -Call "Update-JDownloader -SkipElevation $pathArgument -TimeoutMinutes $TimeoutMinutes -LogPath '$escapedLogPath'"
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        try {
            $exitCode = Invoke-UnelevatedScript -ScriptPath $childScript -LogFile $childLog -TimeoutMinutes ([Math]::Max(5, $TimeoutMinutes + 5))
            if ($exitCode -ne 0) {
                throw (New-MaintenanceContextFailureException -FunctionName 'JDownloader-Update' -ExitCode $exitCode -ChildLog $childLog)
            }
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -StepId 13 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

        $revisionBefore = $installation.Revision
        $buildText = if ([string]::IsNullOrWhiteSpace($installation.BuildDate)) { 'unbekannt' } else { $installation.BuildDate }
        "JDownloader: $($installation.Path)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Revision vorher: $revisionBefore (Build $buildText); java: $($installation.JavaPath)" |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $settingsPath = Join-Path $installation.Path 'cfg\org.jdownloader.settings.GeneralSettings.json'
        $linkgrabberPath = Join-Path $installation.Path 'cfg\org.jdownloader.gui.views.linkgrabber.addlinksdialog.LinkgrabberSettings.json'
        if (-not (Test-Path -LiteralPath $settingsPath)) {
            throw "JDownloader-Konfiguration fehlt: $settingsPath"
        }

        $settingsOriginal = [IO.File]::ReadAllText($settingsPath)
        $settingsDisabled = $settingsOriginal -replace '("autostartdownloadoption"\s*:\s*")[^"]*(")', '${1}NEVER${2}'
        if ($settingsDisabled -eq $settingsOriginal) {
            throw "Einstellung 'autostartdownloadoption' nicht gefunden; Update wird nicht gestartet, damit keine Downloads beginnen."
        }

        $linkgrabberOriginal = $null
        $linkgrabberDisabled = $null
        if (Test-Path -LiteralPath $linkgrabberPath) {
            $linkgrabberOriginal = [IO.File]::ReadAllText($linkgrabberPath)
            $linkgrabberDisabled = $linkgrabberOriginal -replace '("linkgrabberautostartenabled"\s*:\s*)true', '${1}false'
        }

        $outputLog = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_jd_' + [guid]::NewGuid().ToString('N') + '.out')
        $errorLog = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_jd_' + [guid]::NewGuid().ToString('N') + '.err')
        $process = $null
        $updated = $false
        $serverRejected = $null
        $rejectSince = $null
        $checkCompleted = $false

        try {
            [IO.File]::WriteAllText($settingsPath, $settingsDisabled, (New-Object Text.UTF8Encoding $false))
            if ($null -ne $linkgrabberDisabled) {
                [IO.File]::WriteAllText($linkgrabberPath, $linkgrabberDisabled, (New-Object Text.UTF8Encoding $false))
            }
            'Downloads fuer den Lauf deaktiviert (autostartdownloadoption=NEVER).' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            $logsRoot = Join-Path $installation.Path 'logs'
            $logsBefore = @()
            if (Test-Path -LiteralPath $logsRoot) {
                $logsBefore = @(Get-ChildItem -LiteralPath $logsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
            }

            $process = Start-Process -FilePath $installation.JavaPath `
                -ArgumentList @('-Djava.awt.headless=true', '-jar', 'JDownloader.jar', '-forceupdate') `
                -WorkingDirectory $installation.Path -WindowStyle Hidden -PassThru `
                -RedirectStandardOutput $outputLog -RedirectStandardError $errorLog

            $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
            while ($true) {
                # Watchdog-freier Modus: Die Frist wird weiter gemessen,
                # aber nicht ausgewertet, solange der Watchdog aus ist.
                if (-not (Test-MaintenanceWatchdogDisabled) -and (Get-Date) -ge $deadline) {
                    break
                }
                Start-Sleep -Seconds 5

                $currentRevision = $null
                $revPath = Join-Path $installation.Path 'update\versioninfo\JD\rev'
                if (Test-Path -LiteralPath $revPath) {
                    $currentRevision = ([IO.File]::ReadAllText($revPath)).Trim()
                }
                if (-not [string]::IsNullOrWhiteSpace($currentRevision) -and $currentRevision -ne $revisionBefore) {
                    $updated = $true
                    break
                }

                $sessionLog = $null
                if (Test-Path -LiteralPath $logsRoot) {
                    $sessionLog = Get-ChildItem -LiteralPath $logsRoot -Directory -ErrorAction SilentlyContinue |
                        Where-Object { $logsBefore -notcontains $_.Name } |
                        Sort-Object LastWriteTime -Descending |
                        Select-Object -First 1
                }
                if ($null -ne $sessionLog) {
                    $updateLog = Join-Path $sessionLog.FullName 'org.jdownloader.update.UpdateManager.log.0'
                    if (Test-Path -LiteralPath $updateLog) {
                        $logText = ''
                        try {
                            # JDownloader haelt die Logdatei offen; mit
                            # FileShare.ReadWrite lesen, ohne den Prozess zu stoeren.
                            $stream = [IO.File]::Open($updateLog, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
                            try {
                                $reader = New-Object IO.StreamReader($stream)
                                $logText = $reader.ReadToEnd()
                                $reader.Dispose()
                            }
                            finally {
                                $stream.Dispose()
                            }
                        }
                        catch {
                            $logText = ''
                        }
                        $updateState = Get-JDownloaderUpdateLogState -Text $logText
                        if ($updateState.Completed) {
                            # Pruefung abgeschlossen: Ergebnis steht fest, auch
                            # wenn keine neue Revision bereitsteht.
                            $checkCompleted = $true
                            break
                        }
                        if ($null -ne $updateState.ServerRejected) {
                            # Eine Ablehnung kann der Updater ueber einen
                            # anderen Endpunkt wiederholen. Erst wenn binnen
                            # 15 Sekunden keine abgeschlossene Pruefung folgt,
                            # gilt sie als endgueltig.
                            if ($null -eq $serverRejected) {
                                $serverRejected = $updateState.ServerRejected
                                $rejectSince = Get-Date
                            }
                            elseif ($null -ne $rejectSince -and
                                ((Get-Date) - $rejectSince).TotalSeconds -ge 15) {
                                break
                            }
                        }
                    }
                }

                if ($process.HasExited) {
                    break
                }
            }
        }
        finally {
            if ($null -ne $process -and -not $process.HasExited) {
                & taskkill.exe /PID $process.Id /T /F *> $null
                Start-Sleep -Seconds 2
            }

            # Der Updater startet nach der Pruefung ggf. eine Nachfolgeinstanz
            # ('-afterupdate'). Sie erbt die Ausgabe-Handles des Kindprozesses
            # und blockiert sonst den Kontext-Wrapper bis zum Watchdog.
            if ($null -ne $process) {
                $null = Stop-JDownloaderAfterUpdateProcess -ExcludeProcessId @($process.Id)
            }

            [IO.File]::WriteAllText($settingsPath, $settingsOriginal, (New-Object Text.UTF8Encoding $false))
            if ($null -ne $linkgrabberOriginal) {
                [IO.File]::WriteAllText($linkgrabberPath, $linkgrabberOriginal, (New-Object Text.UTF8Encoding $false))
            }
            'Download-Einstellungen wiederhergestellt.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            Remove-Item -LiteralPath $outputLog, $errorLog -Force -ErrorAction SilentlyContinue
        }

        $revisionAfter = $revisionBefore
        $revPath = Join-Path $installation.Path 'update\versioninfo\JD\rev'
        if (Test-Path -LiteralPath $revPath) {
            $revisionAfter = ([IO.File]::ReadAllText($revPath)).Trim()
        }

        if ($updated -or ($revisionAfter -ne $revisionBefore)) {
            "JDownloader aktualisiert: Revision $revisionBefore -> $revisionAfter." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message "JDownloader aktualisiert: Revision $revisionBefore -> $revisionAfter." -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Info) -Type Information
        }
        elseif ($null -ne $serverRejected -and -not $checkCompleted) {
            $message = "JDownloader: Update-Anfrage vom Server abgelehnt (HTTP $serverRejected); Revision bleibt $revisionBefore."
            $message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
        }
        else {
            "JDownloader: bereits aktuell (Revision $revisionBefore)." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "JDownloader Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Error) -Type Error
        throw
    }
}
