function Update-ChocolateyPackage {
    <#
    .SYNOPSIS
        Aktualisiert alle Chocolatey-Pakete.

    .DESCRIPTION
        Ruft 'choco upgrade all -y' auf und schreibt die Ausgabe in die
        Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log' im Benutzerprofil.
        Laeuft der aufrufende Prozess nicht erhoeht, wird choco ueber
        'Start-Process -Verb RunAs' in einem erhoehten Prozess ausgefuehrt
        (UAC-Bestaetigung erforderlich). Fehlt choco, wird der Schritt mit
        einer Warnung uebersprungen.

        Manche Setups starten nach dem Upgrade ihre Anwendung selbst (z. B.
        Ollama mit Tray-App und Server). Solche Programme beendet der Schritt
        wieder, sofern sie nicht schon vor dem Upgrade liefen
        (Get-InstallerStartedApplication, Stop-InstallerStartedApplication).
        Das Log nennt jede beendete Anwendung.

    .EXAMPLE
        Update-ChocolateyPackage
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    $chocoCommand = Get-Command -Name 'choco' -ErrorAction SilentlyContinue
    if (-not $chocoCommand) {
        $message = 'Chocolatey (choco) nicht gefunden - Schritt uebersprungen.'
        Write-MaintenanceLogSection -Name 'Chocolatey Upgrade' | Out-Null
        Write-MaintenanceStepOutcome -Name 'Chocolatey Upgrade' -Status 'uebersprungen' -Reason $message
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 6 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -StepId 6 -Name 'Chocolatey Upgrade'

        $proceed = $PSCmdlet.ShouldProcess('Chocolatey-Pakete', 'choco upgrade all -y')
        if ($proceed) {
            Write-MaintenanceLogSection -Name 'Chocolatey Upgrade'

            # Welche Anwendungen schon vorher liefen, entscheidet nach dem
            # Upgrade, ob ein vom Setup gestartetes Programm wieder beendet
            # wird. Eine bestehende Sitzung des Benutzers bleibt unangetastet.
            $installerApplications = @(Get-InstallerStartedApplication)
            $installerProcessNames = @($installerApplications | ForEach-Object { $_.ProcessName })
            $installerRunningBefore = @()
            if ($installerProcessNames.Count -gt 0) {
                $installerRunningBefore = @(Get-Process -Name $installerProcessNames -ErrorAction SilentlyContinue |
                        ForEach-Object { $_.ProcessName })
            }
            $upgradeStartedAt = Get-Date

            # Einmaliger Choco-Lauf, getrennt vom Fehlerpfad: Exit-Code 1618
            # (ein anderer Installationsvorgang laeuft) wird nach dem Warten
            # auf dessen Ende genau einmal wiederholt.
            $runChocoUpgrade = {
                if ($script:MaintenanceForceCurrentContext -or (Test-IsElevated)) {
                    Write-NativeCommandOutput -FilePath 'choco' -ArgumentList @('upgrade', 'all', '-y')

                    if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                        return [int]$LASTEXITCODE
                    }
                    return 0
                }

                if ($chocoCommand.CommandType -ne 'Application') {
                    throw "choco ist keine ausfuehrbare Datei ('$($chocoCommand.CommandType)') und kann nicht erhoeht gestartet werden."
                }

                return [int](Invoke-ElevatedCommand -FilePath $chocoCommand.Source -ArgumentList @('upgrade', 'all', '-y') -LogFile $script:MaintenanceLogFile -WorkingDirectory $env:USERPROFILE)
            }

            $updateProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            $updateProgressStatus = 'erledigt'
            $updateProgressReason = ''
            Write-MaintenanceLogSection -Name 'Paket-Update' | Out-Null
            try {
                $chocoExitCode = & $runChocoUpgrade

                if ($chocoExitCode -eq 1618) {
                    'Chocolatey meldet Exit-Code 1618 (ein anderer Installationsvorgang laeuft). Warte auf das Ende des Installers und wiederhole das Upgrade einmal.' |
                        Write-MaintenanceLogOutput -LogPath $script:MaintenanceLogFile | Out-Null

                    if (Wait-MsiInstallIdle -TimeoutSeconds 180 -LogPath $script:MaintenanceLogFile -Context 'Chocolatey-Wiederholung') {
                        $chocoExitCode = & $runChocoUpgrade
                    }
                }

                if ($chocoExitCode -eq 1618) {
                    $pendingReboot = Test-PendingReboot
                    $rebootHint = if ($pendingReboot.Pending) {
                        " Ein Neustart ist ausstehend ($($pendingReboot.Reasons -join ', '))."
                    }
                    else {
                        ' Ein Neustart ist nicht erforderlich; der externe Installationsvorgang muss enden.'
                    }

                    $skipReason = "Chocolatey: Ein externer Installationsvorgang blockiert mindestens ein Paket (Exit-Code 1618).$rebootHint Beim naechsten Lauf erneut versuchen."
                    $skipReason | Write-MaintenanceLogOutput -LogPath $script:MaintenanceLogFile | Out-Null
                    Write-MaintenanceEvent -Message $skipReason -EventID (Get-MaintenanceStepEventId -StepId 6 -Kind Warning) -Type Warning
                    $updateProgressStatus = 'uebersprungen'
                    $updateProgressReason = $skipReason
                    Write-MaintenanceStepOutcome -Name 'Paket-Update' -Status $updateProgressStatus -Reason $updateProgressReason -ElapsedSeconds $updateProgressWatch.Elapsed.TotalSeconds | Out-Null
                    $updateProgressWatch = $null
                    Complete-MaintenanceStep -StepId 6 -Name 'Chocolatey Upgrade' -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $skipReason
                    return
                }

                if ($chocoExitCode -ne 0) {
                    throw "choco upgrade all -y ist mit Exit-Code $chocoExitCode fehlgeschlagen."
                }
            }
            catch {
                $updateProgressStatus = 'gescheitert'
                $updateProgressReason = $_.Exception.Message
                throw
            }
            finally {
                if ($null -ne $updateProgressWatch) {
                    if ($updateProgressStatus -eq 'erledigt') {
                        Write-MaintenanceStepOutcome -Name 'Paket-Update' -Status $updateProgressStatus -ElapsedSeconds $updateProgressWatch.Elapsed.TotalSeconds | Out-Null
                    }
                    else {
                        Write-MaintenanceStepOutcome -Name 'Paket-Update' -Status $updateProgressStatus -Reason $updateProgressReason -ElapsedSeconds $updateProgressWatch.Elapsed.TotalSeconds | Out-Null
                    }
                    $updateProgressWatch = $null
                }

                # Ein fehlgeschlagenes Upgrade kann die Anwendung trotzdem
                # gestartet haben; die Bereinigung laeuft daher immer.
                $cleanupProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
                Write-MaintenanceLogSection -Name 'Nachbereinigung' | Out-Null
                Stop-InstallerStartedApplication -StartedAfter $upgradeStartedAt `
                    -RunningBefore $installerRunningBefore -LogPath $script:MaintenanceLogFile
                Write-MaintenanceStepOutcome -Name 'Nachbereinigung' -Status 'erledigt' -ElapsedSeconds $cleanupProgressWatch.Elapsed.TotalSeconds | Out-Null
            }
        }

        if ($proceed) {
            Complete-MaintenanceStep -StepId 6 -Name 'Chocolatey Upgrade' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 6 -Name 'Chocolatey Upgrade' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Chocolatey Upgrade' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "Chocolatey Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 6 -Kind Error) -Type Error
        throw
    }
}
