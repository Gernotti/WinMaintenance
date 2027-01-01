function Invoke-DiskCleanup {
    <#
    .SYNOPSIS
        Fuehrt die Datentraegerbereinigung aus.

    .DESCRIPTION
        Aktiviert die VolumeCaches ueber den Registry-Wert StateFlags0001 und
        startet 'cleanmgr.exe /sagerun:1' (inklusive Systemdateien). Die Ausgabe
        wird in die Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log' im
        Benutzerprofil geschrieben.

        Es gilt eine Allowlist: Nur die dort genannten Handler werden
        aktiviert (StateFlags0001 = -1). Alle anderen VolumeCaches - auch neue
        oder unbekannte Handler aus Windows-Updates und von Drittanbietern -
        werden auf 0 gesetzt und damit nicht ausgefuehrt. Das Log nennt beide
        Gruppen.

        Der Handler 'DownloadsFolder' steht bewusst nicht auf der Allowlist:
        cleanmgr wuerde sonst den Inhalt des Downloads-Ordners loeschen. Auch
        'Recycle Bin' fehlt. cleanmgr braucht fuer den Papierkorb gemessen
        mehrere Minuten (Bisect 12.11.2026: 390 s fuer 1,4 GB);
        'Clear-RecycleBin -Force' leert denselben Inhalt in Sekunden. Der
        Papierkorb wird deshalb vor cleanmgr in einem eigenen, versteckten
        PowerShell-Prozess geleert; das Log nennt Anzahl, Dauer und
        freigegebene Datenmenge. Ist der Papierkorb laut Shell bereits leer,
        startet kein Prozess. Nach einem Timeout von 120 Sekunden wird der
        Vorgang genau einmal wiederholt. Bleiben danach Eintraege uebrig,
        nennt das Log die Anzahl und der Schritt scheitert sichtbar in der
        Zusammenfassung; cleanmgr laeuft vorher noch.

        Mit -DeleteOldLogs entfernt der Schritt zusaetzlich alte
        WinMaintenance-Logs, Diagnose-ZIPs und Aufzeichnungen (ConPTY,
        RawANSI, Mitschnitt) im Benutzerprofil (Remove-MaintenanceLogArchive).
        Die Logdatei des laufenden Laufs bleibt erhalten; Aufzeichnungen, die
        noch geschrieben werden, werden uebersprungen.

    .PARAMETER DeleteOldLogs
        Loescht vor cleanmgr alle 'WinMaintenance_*.log', 'WinMaintenance_*.zip',
        'WinMaintenance-ConPTY_*.log', 'WinMaintenance-ConPTY-RawANSI_*.log'
        und 'WinMaintenance-Mitschnitt-*.log' im Benutzerprofil ausser der
        laufenden Logdatei. Standard ist aus.

    .EXAMPLE
        Invoke-DiskCleanup

    .EXAMPLE
        Invoke-DiskCleanup -DeleteOldLogs
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [switch]$DeleteOldLogs,

        [switch]$SkipRecycleBin,

        [switch]$SkipCleanMgr
    )

    try {
        $stopwatch = Start-MaintenanceStep -StepId 11 -Name 'Datentraegerbereinigung'

        $proceed = $PSCmdlet.ShouldProcess('VolumeCaches', 'StateFlags0001 nur fuer die Handler der Allowlist setzen und cleanmgr /sagerun:1 ausfuehren')
        if ($proceed) {
            if (-not $SkipCleanMgr) {
                $cleanFlags = 0xFFFFFFFF
                $disabledFlags = 0
                $statePath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'

                # Allowlist: Nur diese Handler werden aktiviert. Alles, was nicht
                # hier steht - insbesondere neue Handler aus Windows-Updates oder
                # von Drittanbietern - wird auf 0 gesetzt und damit nicht
                # ausgefuehrt. DownloadsFolder wuerde den Downloads-Ordner leeren,
                # 'Recycle Bin' leert der eigene Clear-RecycleBin-Prozess unten
                # deutlich schneller. 'Device Driver Packages' und 'Language Pack'
                # entfernen Treiber bzw. Sprachdateien und fehlen deshalb bewusst.
                $allowedHandlers = @(
                    'Active Setup Temp Folders'
                    'BranchCache'
                    'Content Indexer Cleaner'
                    'D3D Shader Cache'
                    'Delivery Optimization Files'
                    'Diagnostic Data Viewer database files'
                    'Downloaded Program Files'
                    'Feedback Hub Archive log files'
                    'Internet Cache Files'
                    'Offline Pages Files'
                    'Old ChkDsk Files'
                    'Previous Installations'
                    'RetailDemo Offline Content'
                    'Setup Log Files'
                    'System error memory dump files'
                    'System error minidump files'
                    'Temporary Files'
                    'Temporary Setup Files'
                    'Temporary Sync Files'
                    'Thumbnail Cache'
                    'Update Cleanup'
                    'Upgrade Discarded Files'
                    'User file versions'
                    'Windows Defender'
                    'Windows Error Reporting Files'
                    'Windows ESD installation files'
                    'Windows Reset Log Files'
                    'Windows Upgrade Log Files'
                )

                $allowedLookup = @{}
                foreach ($allowedName in $allowedHandlers) {
                    $allowedLookup[$allowedName] = $true
                }

                $handlerEntries = @(Get-ChildItem $statePath)
                $activeHandlers = @()
                $skippedHandlers = @()

                foreach ($handler in $handlerEntries) {
                    $isAllowed = $allowedLookup.ContainsKey($handler.PSChildName)
                    $flagValue = if ($isAllowed) { $cleanFlags } else { $disabledFlags }
                    New-ItemProperty -Path $handler.PsPath -Name 'StateFlags0001' -Value $flagValue -PropertyType DWord -Force | Out-Null
                    if ($isAllowed) {
                        $activeHandlers += $handler
                    }
                    else {
                        $skippedHandlers += $handler
                    }
                }

                Write-MaintenanceLogSection -Name 'Datentraegerbereinigung'

                # Welche Handler cleanmgr tatsaechlich bearbeitet und was die
                # Allowlist ausschliesst, steht sonst nirgends im Log. Bei
                # langsamen Laeufen ist das die wichtigste Information; die Namen
                # werden auf rund 100 Zeichen umbrochen.
                $activeNames = @($activeHandlers | ForEach-Object { $_.PSChildName } | Sort-Object)
                $skippedNames = @($skippedHandlers | ForEach-Object { $_.PSChildName } | Sort-Object)
                "VolumeCaches: $($activeNames.Count) Handler aktiv, $($skippedNames.Count) abgewaehlt (Allowlist)." |
                    Write-MaintenanceLogOutput | Out-Null
                $nameLine = '  '
                foreach ($handlerName in $activeNames) {
                    if ($nameLine.Trim().Length -gt 0 -and ($nameLine.Length + $handlerName.Length + 2) -gt 100) {
                        $nameLine.TrimEnd().TrimEnd(',') | Write-MaintenanceLogOutput | Out-Null
                        $nameLine = '  '
                    }
                    $nameLine += "$handlerName, "
                }
                if ($nameLine.Trim().Length -gt 0) {
                    $nameLine.TrimEnd().TrimEnd(',') | Write-MaintenanceLogOutput | Out-Null
                }
                if ($skippedNames.Count -gt 0) {
                    'Abgewaehlt (nicht in Allowlist):' | Write-MaintenanceLogOutput | Out-Null
                    $skipLine = '  '
                    foreach ($handlerName in $skippedNames) {
                        if ($skipLine.Trim().Length -gt 0 -and ($skipLine.Length + $handlerName.Length + 2) -gt 100) {
                            $skipLine.TrimEnd().TrimEnd(',') | Write-MaintenanceLogOutput | Out-Null
                            $skipLine = '  '
                        }
                        $skipLine += "$handlerName, "
                    }
                    if ($skipLine.Trim().Length -gt 0) {
                        $skipLine.TrimEnd().TrimEnd(',') | Write-MaintenanceLogOutput | Out-Null
                    }
                }

            }

            if ($DeleteOldLogs) {
                $logCleanup = Remove-MaintenanceLogArchive
                "Alte WinMaintenance-Dateien: $($logCleanup.RemovedLog) LOG-, $($logCleanup.RemovedZip) ZIP- und $($logCleanup.RemovedRecording) Aufzeichnungsdatei(en) geloescht, $($logCleanup.FreedMegabytes) MB freigegeben." |
                    Write-MaintenanceLogOutput | Out-Null
                if ($logCleanup.Skipped -gt 0) {
                    "Alte WinMaintenance-Dateien: $($logCleanup.Skipped) Aufzeichnung(en) werden noch geschrieben oder sind in Benutzung und bleiben erhalten." |
                        Write-MaintenanceLogOutput | Out-Null
                }
                if ($logCleanup.Failed -gt 0) {
                    $cleanupWarning = "Datentraegerbereinigung: $($logCleanup.Failed) alte WinMaintenance-Datei(en) konnten nicht geloescht werden."
                    $cleanupWarning | Write-MaintenanceLogOutput | Out-Null
                    Write-MaintenanceEvent -Message $cleanupWarning -EventID (Get-MaintenanceStepEventId -StepId 11 -Kind Warning) -Type Warning
                }
            }

            # Papierkorb in eigenem Prozess leeren. Der Kindprozess laeuft im
            # selben Rechtekontext wie der Wartungslauf (im Vollauf erhoeht).
            # Massgeblich ist die Shell-Sicht (SHQueryRecycleBin): Verwaiste
            # Dateien unter '$Recycle.Bin' zaehlen nicht, sonst scheitert
            # Clear-RecycleBin mit 'Datei nicht gefunden'.
            #
            # Zeitlimit je Versuch: 120 Sekunden. Laeuft es ab, wird der
            # Vorgang genau einmal wiederholt. Bleiben danach Eintraege uebrig,
            # scheitert der Schritt sichtbar in der Zusammenfassung; cleanmgr
            # laeuft vorher noch.
            $recycleTimeoutSeconds = 120
            $recycleMaxAttempts = 2
            $recycleFailureMessage = $null
            $recycleProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            if ($SkipRecycleBin) {
                Write-MaintenanceLogSection -Name 'Papierkorb' | Out-Null
                'Papierkorb: in den Detaileinstellungen abgewaehlt.' | Write-MaintenanceLogOutput | Out-Null
                Write-MaintenanceStepOutcome -Name 'Papierkorb' -Status 'uebersprungen' -Reason 'Unteroption aus.' -ElapsedSeconds 0 | Out-Null
            }
            else {
                Write-MaintenanceLogSection -Name 'Papierkorb' | Out-Null
                $recycleBefore = Get-RecycleBinState
                if ($recycleBefore.ItemCount -eq 0) {
                    'Papierkorb: bereits leer, kein Leeren noetig.' |
                        Write-MaintenanceLogOutput | Out-Null
                }
                else {
                    $recycleStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
                    $recycleAttempts = 0
                    $recycleExitCode = $null
                    $recycleTimedOut = $false
                    $recycleErrorText = ''
                    $recycleSimulated = $false

                    try {
                        for ($attempt = 1; $attempt -le $recycleMaxAttempts; $attempt++) {
                            $recycleAttempts = $attempt
                            $attemptResult = Invoke-RecycleBinClear -TimeoutSeconds $recycleTimeoutSeconds
                            $recycleExitCode = $attemptResult.ExitCode
                            $recycleTimedOut = [bool]$attemptResult.TimedOut
                            $recycleErrorText = [string]$attemptResult.ErrorText
                            $recycleSimulated = [bool]$attemptResult.Simulated

                            $attemptState = Get-RecycleBinState
                            "Papierkorb: Versuch $attempt von $recycleMaxAttempts (Zeitlimit $recycleTimeoutSeconds s): Exit-Code $recycleExitCode, $($attemptState.ItemCount) Eintraege verbleiben." |
                                Write-MaintenanceLogOutput | Out-Null

                            if ($attemptState.ItemCount -eq 0) {
                                break
                            }
                            if (-not $recycleTimedOut) {
                                break
                            }
                            if ($attempt -lt $recycleMaxAttempts) {
                                'Papierkorb: Zeitlimit ueberschritten - Startet einen zweiten Versuch.' |
                                    Write-MaintenanceLogOutput | Out-Null
                            }
                        }
                    }
                    finally {
                        $recycleStopwatch.Stop()
                        $recycleAfter = Get-RecycleBinState
                        $freedMegabytes = [Math]::Round(([Math]::Max([long]0, [long]$recycleBefore.SizeBytes - [long]$recycleAfter.SizeBytes)) / 1MB, 1)
                        $recycleSeconds = [Math]::Round($recycleStopwatch.Elapsed.TotalSeconds, 1)
                        $attemptText = if ($recycleAttempts -gt 1) { "$recycleAttempts Versuche" } else { '1 Versuch' }
                        "Papierkorb: $($recycleBefore.ItemCount) Eintraege vorgefunden, $freedMegabytes MB freigegeben in $recycleSeconds s ($attemptText, Exit-Code $recycleExitCode)." |
                            Write-MaintenanceLogOutput | Out-Null

                        if ($recycleAfter.ItemCount -eq 0) {
                            if ($recycleExitCode -ne 0) {
                                # Live-Fall 18.11.2026: Clear-RecycleBin bricht mit
                                # 'Datei nicht gefunden' ab, obwohl die Shell-Sicht
                                # danach leer ist (verwaiste Eintraege unter
                                # '$Recycle.Bin'). Der Papierkorb ist geleert; der
                                # Exit-Code ist dann kein Fehler.
                                "Papierkorb ist danach leer; Exit-Code $recycleExitCode wird als Erfolg gewertet." |
                                    Write-MaintenanceLogOutput | Out-Null
                            }
                        }
                        elseif (-not $recycleSimulated) {
                            $timeoutText = if ($recycleTimedOut) { "Zeitlimit von $recycleTimeoutSeconds s ueberschritten. " } else { '' }
                            $detailText = if (-not [string]::IsNullOrWhiteSpace($recycleErrorText)) { " $recycleErrorText" } else { '' }
                            $message = ("Papierkorb konnte nicht vollstaendig geleert werden: $($recycleAfter.ItemCount) Eintraege verbleiben nach $attemptText (Exit-Code $recycleExitCode). $timeoutText$detailText").Trim()
                            $message | Write-MaintenanceLogOutput | Out-Null
                            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 11 -Kind Warning) -Type Warning
                            $recycleFailureMessage = $message
                        }
                    }
                }

                if ([string]::IsNullOrWhiteSpace($recycleFailureMessage)) {
                    Write-MaintenanceStepOutcome -Name 'Papierkorb' -Status 'erledigt' -ElapsedSeconds $recycleProgressWatch.Elapsed.TotalSeconds | Out-Null
                }
                else {
                    Write-MaintenanceStepOutcome -Name 'Papierkorb' -Status 'gescheitert' -Reason $recycleFailureMessage -ElapsedSeconds $recycleProgressWatch.Elapsed.TotalSeconds | Out-Null
                }
            }

            $cleanmgrProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            if ($SkipCleanMgr) {
                Write-MaintenanceLogSection -Name 'cleanmgr' | Out-Null
                'cleanmgr: in den Detaileinstellungen abgewaehlt.' | Write-MaintenanceLogOutput | Out-Null
                Write-MaintenanceStepOutcome -Name 'cleanmgr' -Status 'uebersprungen' -Reason 'Unteroption aus.' -ElapsedSeconds 0 | Out-Null
            }
            else {
                Write-MaintenanceLogSection -Name 'cleanmgr' | Out-Null
                # Bekannter cleanmgr-Fehler: /sagerun bleibt am Fortschrittsfenster
                # haengen, bis das Fenster neu gezeichnet oder die Maus bewegt wird.
                # Im versteckten Schrittprozess bleibt das sonst bis zum Watchdog
                # unbemerkt (Laeufe 16./17.12.2026: Abbruch nach dem D:-Durchlauf).
                # Ein Hintergrund-Timer stoesst deshalb waehrend des Laufs
                # regelmaessig Neuzeichnen und WM_MOUSEMOVE an; die Wirkung wird
                # im Log zusammengefasst.
                $cleanmgrKeepAlive = $null
                $cleanmgrRefreshError = ''
                try {
                    try {
                        $cleanmgrKeepAlive = Start-CleanmgrWindowKeepAlive -ProcessName 'cleanmgr' -IntervalMilliseconds 2000
                    }
                    catch {
                        $cleanmgrRefreshError = $_.Exception.Message
                        $cleanmgrKeepAlive = $null
                    }

                    Write-NativeCommandOutput -FilePath (Resolve-SystemToolPath -Name 'cleanmgr.exe') -ArgumentList @('/sagerun:1')
                }
                finally {
                    if ($null -ne $cleanmgrKeepAlive) {
                        try {
                            $cleanmgrRefresh = Stop-CleanmgrWindowKeepAlive -KeepAlive $cleanmgrKeepAlive
                            if (-not [string]::IsNullOrWhiteSpace([string]$cleanmgrRefresh.LastError)) {
                                $cleanmgrRefreshError = [string]$cleanmgrRefresh.LastError
                            }
                            $impulseCount = [int]$cleanmgrRefresh.ImpulseCount
                            $windowTouchCount = [int]$cleanmgrRefresh.WindowTouchCount
                            if ($impulseCount -gt 0) {
                                "cleanmgr-Fenster: $impulseCount Neuzeichnen-Impuls(e) an $windowTouchCount Fensteraufruf(en)." |
                                    Write-MaintenanceLogOutput | Out-Null
                            }
                            elseif (-not [string]::IsNullOrWhiteSpace($cleanmgrRefreshError)) {
                                "cleanmgr-Fenster: Neuzeichnen nicht verfuegbar: $cleanmgrRefreshError" |
                                    Write-MaintenanceLogOutput | Out-Null
                            }
                            else {
                                'cleanmgr-Fenster: kein Fenster waehrend des Laufs gesehen (kein Neuzeichnen noetig).' |
                                    Write-MaintenanceLogOutput | Out-Null
                            }
                        }
                        catch {
                            "cleanmgr-Fenster: Neuzeichnen-Auswertung fehlgeschlagen: $($_.Exception.Message)" |
                                Write-MaintenanceLogOutput | Out-Null
                        }
                    }
                    elseif (-not [string]::IsNullOrWhiteSpace($cleanmgrRefreshError)) {
                        "cleanmgr-Fenster: Neuzeichnen nicht verfuegbar: $cleanmgrRefreshError" |
                            Write-MaintenanceLogOutput | Out-Null
                    }
                }
                Write-MaintenanceStepOutcome -Name 'cleanmgr' -Status 'erledigt' -ElapsedSeconds $cleanmgrProgressWatch.Elapsed.TotalSeconds | Out-Null
            }

            if (-not [string]::IsNullOrWhiteSpace($recycleFailureMessage)) {
                throw (New-MaintenanceFailureException -Message $recycleFailureMessage -Part @('Papierkorb') -FailedPart @('Papierkorb'))
            }
        }

        if ($proceed) {
            Complete-MaintenanceStep -StepId 11 -Name 'Datentraegerbereinigung' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 11 -Name 'Datentraegerbereinigung' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Datentraegerbereinigung' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "Datentraegerbereinigung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 11 -Kind Error) -Type Error
        throw
    }
}
