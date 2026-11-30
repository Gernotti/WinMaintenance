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
        startet kein Prozess.

        Mit -DeleteOldLogs entfernt der Schritt zusaetzlich alte
        WinMaintenance-Logs und Diagnose-ZIPs im Benutzerprofil
        (Remove-MaintenanceLogArchive). Die Logdatei des laufenden Laufs
        bleibt erhalten.

    .PARAMETER DeleteOldLogs
        Loescht vor cleanmgr alle 'WinMaintenance_*.log' und
        'WinMaintenance_*.zip' im Benutzerprofil ausser der laufenden
        Logdatei. Standard ist aus.

    .EXAMPLE
        Invoke-DiskCleanup

    .EXAMPLE
        Invoke-DiskCleanup -DeleteOldLogs
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [switch]$DeleteOldLogs
    )

    try {
        $stopwatch = Start-MaintenanceStep -StepId 1 -Name 'Datentraegerbereinigung'

        $proceed = $PSCmdlet.ShouldProcess('VolumeCaches', 'StateFlags0001 nur fuer die Handler der Allowlist setzen und cleanmgr /sagerun:1 ausfuehren')
        if ($proceed) {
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

            if ($DeleteOldLogs) {
                $logCleanup = Remove-MaintenanceLogArchive
                "Alte WinMaintenance-Logs: $($logCleanup.RemovedLog) LOG- und $($logCleanup.RemovedZip) ZIP-Datei(en) geloescht, $($logCleanup.FreedMegabytes) MB freigegeben." |
                    Write-MaintenanceLogOutput | Out-Null
                if ($logCleanup.Failed -gt 0) {
                    $cleanupWarning = "Datentraegerbereinigung: $($logCleanup.Failed) alte WinMaintenance-Datei(en) konnten nicht geloescht werden."
                    $cleanupWarning | Write-MaintenanceLogOutput | Out-Null
                    Write-MaintenanceEvent -Message $cleanupWarning -EventID (Get-MaintenanceStepEventId -StepId 1 -Kind Warning) -Type Warning
                }
            }

            # Papierkorb in eigenem Prozess leeren. Der Kindprozess laeuft im
            # selben Rechtekontext wie der Wartungslauf (im Vollauf erhoeht).
            # Massgeblich ist die Shell-Sicht (SHQueryRecycleBin): Verwaiste
            # Dateien unter '$Recycle.Bin' zaehlen nicht, sonst scheitert
            # Clear-RecycleBin mit 'Datei nicht gefunden'.
            $recycleBefore = Get-RecycleBinState
            if ($recycleBefore.ItemCount -eq 0) {
                'Papierkorb: bereits leer, kein Leeren noetig.' |
                    Write-MaintenanceLogOutput | Out-Null
            }
            else {
                $recycleStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
                $recycleOutput = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_recycle_' + [guid]::NewGuid().ToString('N') + '.out')
                $recycleError = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_recycle_' + [guid]::NewGuid().ToString('N') + '.err')
                $recycleExitCode = $null

                try {
                    if ($env:WINMAINTENANCE_TEST_RECYCLE_BIN -eq '1') {
                        # Integrationstest: keinen echten Clear-RecycleBin-Prozess starten.
                        $recycleExitCode = 0
                    }
                    else {
                        $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
                        $recycleProcess = Start-Process -FilePath $powerShellPath `
                            -ArgumentList '-NoProfile -NonInteractive -Command "Clear-RecycleBin -Force -ErrorAction Stop"' `
                            -WindowStyle Hidden -PassThru `
                            -RedirectStandardOutput $recycleOutput -RedirectStandardError $recycleError

                        if ($recycleProcess.WaitForExit(120000)) {
                            $recycleExitCode = $recycleProcess.ExitCode
                        }
                        else {
                            & taskkill.exe /PID $recycleProcess.Id /T /F *> $null
                            $recycleExitCode = -1
                        }
                    }
                }
                catch {
                    $recycleExitCode = -1
                    "Papierkorb: Prozess konnte nicht gestartet werden: $($_.Exception.Message)" |
                        Write-MaintenanceLogOutput | Out-Null
                }
                finally {
                    $recycleStopwatch.Stop()
                    $recycleAfter = Get-RecycleBinState
                    $freedMegabytes = [Math]::Round(([Math]::Max([long]0, [long]$recycleBefore.SizeBytes - [long]$recycleAfter.SizeBytes)) / 1MB, 1)
                    $recycleSeconds = [Math]::Round($recycleStopwatch.Elapsed.TotalSeconds, 1)
                    "Papierkorb: $($recycleBefore.ItemCount) Eintraege vorgefunden, $freedMegabytes MB freigegeben in $recycleSeconds s (Exit-Code $recycleExitCode)." |
                        Write-MaintenanceLogOutput | Out-Null

                    if ($null -ne $recycleExitCode -and $recycleExitCode -ne 0) {
                        if ($recycleAfter.ItemCount -eq 0) {
                            # Live-Fall 18.11.2026: Clear-RecycleBin bricht mit
                            # 'Datei nicht gefunden' ab, obwohl die Shell-Sicht
                            # danach leer ist (verwaiste Eintraege unter
                            # '$Recycle.Bin'). Der Papierkorb ist geleert; der
                            # Exit-Code ist dann kein Fehler.
                            "Papierkorb ist danach leer; Exit-Code $recycleExitCode wird als Erfolg gewertet." |
                                Write-MaintenanceLogOutput | Out-Null
                        }
                        else {
                            $errorText = ''
                            if (Test-Path -LiteralPath $recycleError) {
                                $errorText = ([IO.File]::ReadAllText($recycleError)).Trim()
                            }
                            $message = "Papierkorb konnte nicht vollstaendig geleert werden (Exit-Code $recycleExitCode)."
                            if (-not [string]::IsNullOrWhiteSpace($errorText)) {
                                $message = "$message $errorText"
                            }
                            $message | Write-MaintenanceLogOutput | Out-Null
                            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 1 -Kind Warning) -Type Warning
                        }
                    }

                    Remove-Item -LiteralPath $recycleOutput, $recycleError -Force -ErrorAction SilentlyContinue
                }
            }

            Write-NativeCommandOutput -FilePath (Resolve-SystemToolPath -Name 'cleanmgr.exe') -ArgumentList @('/sagerun:1')
        }

        if ($proceed) {
            Complete-MaintenanceStep -StepId 1 -Name 'Datentraegerbereinigung' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 1 -Name 'Datentraegerbereinigung' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Datentraegerbereinigung' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "Datentraegerbereinigung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 1 -Kind Error) -Type Error
        throw
    }
}
