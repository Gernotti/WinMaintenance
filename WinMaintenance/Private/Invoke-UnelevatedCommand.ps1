function Invoke-UnelevatedCommand {
    <#
    .SYNOPSIS
        Fuehrt einen Befehl im Benutzerkontext aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Legt ueber die
        Task-Scheduler-COM-API eine temporaere Aufgabe mit RunLevel 'Limited'
        und dem interaktiven Benutzertoken an, fuehrt den Wrapper aus, wartet
        auf den Exit-Code und entfernt die Aufgabe anschliessend wieder.
        Die Ausgabe wird an die angegebene Logdatei angehaengt. So kann ein
        erhoeht gestartetes Wartungsskript einen Befehl gezielt ohne
        Administratorrechte ausfuehren (z. B. Conda).

        Der Kindprozess laeuft ohne Fenster: 'powershell -WindowStyle Hidden'
        genuegt nicht, wenn Windows Terminal das Standardterminal ist - Windows
        zeigt dann ein leeres Terminalfenster im Vordergrund. Gestartet wird
        deshalb ueber 'conhost.exe --headless' (siehe Get-ContextTaskAction).

    .PARAMETER FilePath
        Vollstaendiger Pfad der auszufuehrenden Datei.

    .PARAMETER ArgumentList
        Argumente fuer die auszufuehrende Datei.

    .PARAMETER LogFile
        Zieldatei fuer die Ausgabe des Befehls.

    .PARAMETER WorkingDirectory
        Arbeitsverzeichnis des Benutzerprozesses.

    .PARAMETER TimeoutMinutes
        Maximale Wartezeit auf den Abschluss in Minuten (Standard 60).

    .EXAMPLE
        Invoke-UnelevatedCommand -FilePath 'C:\ProgramData\miniconda3\Scripts\conda.exe' -ArgumentList @('update', 'conda', '-y') -LogFile "$env:USERPROFILE\WinMaintenance_2026-10-25.log"

    .OUTPUTS
        Int32. Exit-Code des ausgefuhrten Befehls.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [string[]]$ArgumentList = @(),

        [Parameter(Mandatory = $true)]
        [string]$LogFile,

        [string]$WorkingDirectory = $env:USERPROFILE,

        [int]$TimeoutMinutes = 60,

        [string]$WatchdogStatusPath = ''
    )

    $runId = [string]$env:WINMAINTENANCE_RUN_ID
    $pidPrefix = if ([string]::IsNullOrWhiteSpace($runId)) {
        'WinMaintenance_ContextPid_'
    }
    else {
        'WinMaintenance_ContextPid_' + $runId + '_'
    }
    $pidPath = Join-Path (Get-MaintenanceTempRoot) ($pidPrefix + [guid]::NewGuid().ToString('N') + '.pid')

    # Der Wrapper haengt am Hauptprozess des Wartungslaufs, damit ein
    # geschlossenes PowerShell-Fenster den Prozessbaum beendet. Ohne
    # Hauptprozess-Kennung (direkter Funktionsaufruf) gilt der Aufrufer.
    $parentProcessId = $PID
    $mainProcessIdText = [string]$env:WINMAINTENANCE_MAIN_PID
    $parsedMainProcessId = 0
    if (-not [string]::IsNullOrWhiteSpace($mainProcessIdText) -and
        [int]::TryParse($mainProcessIdText, [ref]$parsedMainProcessId) -and
        $parsedMainProcessId -gt 0) {
        $parentProcessId = $parsedMainProcessId
    }

    # Der Task-Scheduler-Prozess erbt die Umgebung des Wartungslaufs nicht.
    # Signaldateien und Laufkennung werden deshalb in den Wrapper geschrieben.
    $environment = @{}
    foreach ($environmentName in @(
            'WINMAINTENANCE_ABORT_SIGNAL',
            'WINMAINTENANCE_SKIP_SIGNAL',
            'WINMAINTENANCE_WATCHDOG_SIGNAL',
            'WINMAINTENANCE_RUN_ID',
            'WINMAINTENANCE_MAIN_PID',
            'WINMAINTENANCE_DIAGNOSTIC_CAPTURE',
            'WINMAINTENANCE_STEP_DONE_MARKER',
            'WINMAINTENANCE_SECRETS_FILE',
            'WINMAINTENANCE_TEMP_ROOT',
            'PSModulePath')) {
        $environmentValue = [Environment]::GetEnvironmentVariable($environmentName)
        if (-not [string]::IsNullOrWhiteSpace($environmentValue)) {
            $environment[$environmentName] = $environmentValue
        }
    }

    $context = New-ContextCommandWrapper -FilePath $FilePath -ArgumentList $ArgumentList -WorkingDirectory $WorkingDirectory `
        -EnvironmentVariables $environment -PidPath $pidPath -ParentProcessId $parentProcessId
    $powerShellPath = (Get-CurrentPowerShellExecutable).Path
    $currentUser = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    # Lauf-Kennung aus dem Wartungsskript: Damit kann die Bereinigung genau die
    # Aufgaben dieses Laufs entfernen und laesst fremde/parallele Laeufe in
    # Ruhe. Ohne Kennung bleibt der bisherige Name.
    if ([string]::IsNullOrWhiteSpace($runId)) {
        $taskName = 'WinMaintenance_Context_' + [guid]::NewGuid().ToString('N')
    }
    else {
        $taskName = 'WinMaintenance_Context_' + $runId + '_' + [guid]::NewGuid().ToString('N')
    }
    $taskService = $null
    $taskFolder = $null
    $wrapperHandle = $null

    try {
        # Inhaltsbindung: Die Wrapperdatei bleibt waehrend der Aufgabe zum
        # Schreiben gesperrt; ein Ersetzen zwischen Staging und Start ist
        # damit ausgeschlossen.
        $wrapperHandle = [IO.File]::Open($context.WrapperPath, 'Open', 'Read', [IO.FileShare]::Read)

        $taskService = New-Object -ComObject Schedule.Service
        $taskService.Connect()
        $taskFolder = $taskService.GetFolder('\')

        $definition = $taskService.NewTask(0)
        $definition.RegistrationInfo.Description = 'WinMaintenance: Befehl im Benutzerkontext'
        $definition.Principal.UserId = $currentUser
        $definition.Principal.LogonType = 3   # TASK_LOGON_INTERACTIVE_TOKEN
        $definition.Principal.RunLevel = 0    # TASK_RUNLEVEL_LUA (Limited)
        $definition.Settings.Hidden = $true
        # Die harte Aufgabenfrist ist nur ein Sicherheitsnetz fuer einen
        # abgestuerzten Elternprozess. Den eigentlichen Watchdog erzwingt die
        # Schleife unten; dadurch wirkt ein Umschalten mit 't' auch dann, wenn
        # die Aufgabe bereits laeuft. Ist der Watchdog von Anfang an aus,
        # bleibt die Aufgabe ohne Zeitgrenze.
        if (Test-MaintenanceWatchdogDisabled) {
            $definition.Settings.ExecutionTimeLimit = 'PT0S'
        }
        else {
            $definition.Settings.ExecutionTimeLimit = 'PT24H'
        }
        $definition.Settings.StartWhenAvailable = $true
        $definition.Settings.DisallowStartIfOnBatteries = $false
        $definition.Settings.StopIfGoingOnBatteries = $false

        $action = $definition.Actions.Create(0)  # TASK_ACTION_EXEC
        # Fensterlos starten: '-WindowStyle Hidden' allein zeigt auf Systemen
        # mit Windows Terminal als Standardterminal ein leeres Terminalfenster.
        $taskAction = Get-ContextTaskAction -PowerShellPath $powerShellPath -WrapperPath $context.WrapperPath
        $action.Path = $taskAction.Path
        $action.Arguments = $taskAction.Arguments
        $action.WorkingDirectory = $WorkingDirectory

        # 6 = TASK_CREATE_OR_UPDATE, 3 = TASK_LOGON_INTERACTIVE_TOKEN
        $registeredTask = $taskFolder.RegisterTaskDefinition($taskName, $definition, 6, $currentUser, $null, 3)
        $runningTask = $registeredTask.Run($null)

        $startedAt = Get-Date
        $deadline = $startedAt.AddMinutes($TimeoutMinutes)
        $watchdogExtended = $false
        $started = $false
        $timedOut = $false
        $skipStage = 0
        $skipSoftDeadline = $null
        $lastSkipKey = [DateTime]::MinValue

        while (-not (Test-Path -LiteralPath $context.ExitCodePath)) {
            # Ueberspringen aus der Signaldatei uebernehmen. Den Zustand liest
            # auch der Elternprozess; so wirkt 'n' unabhaengig davon, welcher
            # Prozess die Taste tatsaechlich abbekommt. Eine gesetzte
            # Abbruchstufe hat Vorrang; beim Wechsel zu 'n' steht sie auf 0.
            $signalAbortStage = Get-MaintenanceAbortStage
            $signalSkipStage = if ($signalAbortStage -gt 0) { 0 } else { Get-MaintenanceSkipStage }
            if ($signalSkipStage -ne $skipStage) {
                if ($signalSkipStage -gt $skipStage) {
                    $lastSkipKey = Get-Date
                }
                $skipStage = $signalSkipStage
                if ($skipStage -eq 0) {
                    $skipSoftDeadline = $null
                }
                elseif ($skipStage -eq 1 -and $null -eq $skipSoftDeadline) {
                    $skipSoftDeadline = (Get-Date).AddSeconds(30)
                }
                elseif ($skipStage -ge 2) {
                    $timedOut = $true
                    throw (New-Object System.OperationCanceledException((Get-MaintenanceSkipMessage -Stage 2)))
                }
            }

            # Benutzerabbruch auch waehrend des de-elevierten Schritts lesen.
            try {
                if (-not [Console]::IsInputRedirected -and [Console]::KeyAvailable) {
                    $abortKey = [Console]::ReadKey($true)
                    # Taste 't' schaltet den Watchdog auch waehrend eines
                    # de-elevierten Schritts um. Der Zustand steht in der
                    # Signaldatei; die Hauptschleife liest ihn dort ebenfalls.
                    if ($abortKey.Key -eq 'T') {
                        $watchdogSignalPath = $env:WINMAINTENANCE_WATCHDOG_SIGNAL
                        if (-not [string]::IsNullOrWhiteSpace($watchdogSignalPath)) {
                            $disabledNow = Test-MaintenanceWatchdogDisabled -SignalPath $watchdogSignalPath
                            $disabledNext = -not $disabledNow
                            $signalValue = if ($disabledNext) { '1' } else { '0' }
                            Set-Content -LiteralPath $watchdogSignalPath -Value $signalValue -Encoding Ascii
                            $watchdogMessage = if ($disabledNext) {
                                'Watchdog deaktiviert: Wartungsschritte duerfen beliebig lange laufen (nochmal t aktiviert ihn wieder).'
                            }
                            else {
                                'Watchdog aktiviert: Die Zeitlimits der Wartungsschritte gelten wieder.'
                            }
                            Write-Host $watchdogMessage -ForegroundColor Yellow
                            try { $watchdogMessage | Write-MaintenanceLogOutput -LogPath $LogFile | Out-Null } catch { Write-Verbose "Watchdog-Meldung nicht protokollierbar: $($_.Exception.Message)" }
                            try { Write-MaintenanceEvent -Message $watchdogMessage -EventID 2013 -Type Information } catch { Write-Verbose "Watchdog-Ereignis nicht schreibbar: $($_.Exception.Message)" }
                        }
                    }
                    if ($abortKey.Key -eq 'N') {
                        $skipSignalPath = $env:WINMAINTENANCE_SKIP_SIGNAL
                        if (-not [string]::IsNullOrWhiteSpace($skipSignalPath)) {
                            $abortSignalForSkip = Get-MaintenanceAbortStage
                            if ($abortSignalForSkip -ge 4) {
                                $skipBlockedMessage = 'Ueberspringen nicht mehr moeglich: Abbruch Stufe 4 beendet den Prozessbaum bereits.'
                                Write-Host $skipBlockedMessage -ForegroundColor Yellow
                                try { $skipBlockedMessage | Write-MaintenanceLogOutput -LogPath $LogFile | Out-Null } catch { Write-Verbose "Skip-Meldung nicht protokollierbar: $($_.Exception.Message)" }
                                try { Write-MaintenanceEvent -Message $skipBlockedMessage -EventID 2015 -Type Information } catch { Write-Verbose "Skip-Ereignis nicht schreibbar: $($_.Exception.Message)" }
                            }
                            else {
                                $skipSwitchedFromAbort = $false
                                if ($abortSignalForSkip -ge 1) {
                                    $abortSignalPathForSwitch = $env:WINMAINTENANCE_ABORT_SIGNAL
                                    if (-not [string]::IsNullOrWhiteSpace($abortSignalPathForSwitch)) {
                                        Set-Content -LiteralPath $abortSignalPathForSwitch -Value '0' -Encoding Ascii
                                    }
                                    $skipStage = 0
                                    $lastSkipKey = [DateTime]::MinValue
                                    $skipSwitchedFromAbort = $true
                                }
                                $skipNow = Get-Date
                                if (($skipNow - $lastSkipKey).TotalSeconds -gt 2) {
                                    $skipStage = 1
                                }
                                else {
                                    $skipStage = [Math]::Min(2, $skipStage + 1)
                                }
                                $lastSkipKey = $skipNow
                                Set-Content -LiteralPath $skipSignalPath -Value $skipStage -Encoding Ascii

                                $skipMessage = if ($skipSwitchedFromAbort) {
                                    'Abbruch durch Ueberspringen ersetzt: ' + (Get-MaintenanceSkipMessage -Stage $skipStage)
                                }
                                else {
                                    Get-MaintenanceSkipMessage -Stage $skipStage
                                }
                                Write-Host $skipMessage -ForegroundColor Yellow
                                try { $skipMessage | Write-MaintenanceLogOutput -LogPath $LogFile | Out-Null } catch { Write-Verbose "Ueberspring-Meldung nicht protokollierbar: $($_.Exception.Message)" }
                                try { Write-MaintenanceEvent -Message $skipMessage -EventID 2014 -Type Warning } catch { Write-Verbose "Ueberspring-Ereignis nicht schreibbar: $($_.Exception.Message)" }

                                if ($skipStage -ge 2) {
                                    $timedOut = $true
                                    throw (New-Object System.OperationCanceledException($skipMessage))
                                }
                                $skipSoftDeadline = (Get-Date).AddSeconds(30)
                            }
                        }
                    }

                    $signalPath = $env:WINMAINTENANCE_ABORT_SIGNAL
                    if (-not [string]::IsNullOrWhiteSpace($signalPath)) {
                        if ($abortKey.Key -eq 'C') {
                            $currentSkipStage = [Math]::Max($skipStage, (Get-MaintenanceSkipStage))
                            if ($currentSkipStage -ge 2) {
                                $abortBlockedMessage = 'Abbruch nicht mehr moeglich: Ueberspringen Stufe 2 beendet den Schritt bereits.'
                                Write-Host $abortBlockedMessage -ForegroundColor Yellow
                                try { $abortBlockedMessage | Write-MaintenanceLogOutput -LogPath $LogFile | Out-Null } catch { Write-Verbose "Abbruch-Meldung nicht protokollierbar: $($_.Exception.Message)" }
                                try { Write-MaintenanceEvent -Message $abortBlockedMessage -EventID 2015 -Type Information } catch { Write-Verbose "Abbruch-Ereignis nicht schreibbar: $($_.Exception.Message)" }
                            }
                            else {
                                if ($currentSkipStage -ge 1) {
                                    $skipSignalPathForAbort = $env:WINMAINTENANCE_SKIP_SIGNAL
                                    if (-not [string]::IsNullOrWhiteSpace($skipSignalPathForAbort)) {
                                        Set-Content -LiteralPath $skipSignalPathForAbort -Value '0' -Encoding Ascii
                                    }
                                    $skipStage = 0
                                    $skipSoftDeadline = $null
                                    $lastSkipKey = [DateTime]::MinValue
                                }
                                $abortStage = 0
                                if (Test-Path -LiteralPath $signalPath) {
                                    $abortText = (Get-Content -LiteralPath $signalPath -Raw).Trim()
                                    $parsedAbortStage = 0
                                    if ([int]::TryParse($abortText, [ref]$parsedAbortStage)) {
                                        $abortStage = [Math]::Max(0, [Math]::Min(4, $parsedAbortStage))
                                    }
                                }
                                if ($abortKey.Modifiers -band [ConsoleModifiers]::Control) {
                                    $abortStage = 4
                                }
                                else {
                                    $abortStage = [Math]::Min(4, $abortStage + 1)
                                }
                                if ($abortStage -gt 0) {
                                    Set-Content -LiteralPath $signalPath -Value $abortStage -Encoding Ascii
                                }
                            }
                        }
                        $abortStage = 0
                        if (Test-Path -LiteralPath $signalPath) {
                            $abortText = (Get-Content -LiteralPath $signalPath -Raw).Trim()
                            $parsedAbortStage = 0
                            if ([int]::TryParse($abortText, [ref]$parsedAbortStage)) {
                                $abortStage = [Math]::Max(0, [Math]::Min(4, $parsedAbortStage))
                            }
                        }
                        if ($abortStage -ge 3) {
                            $timedOut = $true
                            throw "Benutzerabbruch Stufe ${abortStage}: Aufgabe im Benutzerkontext wird beendet."
                        }
                    }
                }
            }
            catch {
                if ($timedOut) { throw }
                Write-Verbose "Tastaturabfrage im Benutzerkontext fehlgeschlagen: $($_.Exception.Message)"
            }

            # Sanftes Ueberspringen: Nach der Karenz wird die Aufgabe beendet.
            if ($null -ne $skipSoftDeadline -and (Get-Date) -gt $skipSoftDeadline) {
                $timedOut = $true
                throw (New-Object System.OperationCanceledException((Get-MaintenanceSkipMessage -Stage 1)))
            }

            if ($runningTask.State -eq 4) {
                $started = $true
            }
            elseif ($started) {
                # Aufgabe ist beendet, hat aber keinen Exit-Code hinterlassen.
                Start-Sleep -Seconds 1
                if (-not (Test-Path -LiteralPath $context.ExitCodePath)) {
                    throw 'Die temporaere Aufgabe wurde ohne Exit-Code beendet.'
                }
                break
            }

            # Die Anzahl gefundener Updates wird einmalig gelesen und erhoeht
            # das Budget um drei Minuten je Update.
            if (-not $watchdogExtended -and -not [string]::IsNullOrWhiteSpace($WatchdogStatusPath) -and (Test-Path -LiteralPath $WatchdogStatusPath)) {
                $dynamicSeconds = Get-StoreWatchdogTimeoutSeconds -WatchdogStatePath $WatchdogStatusPath -BaseTimeoutSeconds ($TimeoutMinutes * 60)
                $deadline = $startedAt.AddSeconds($dynamicSeconds)
                $watchdogExtended = $true
                Write-Verbose "Store-Watchdog auf $dynamicSeconds Sekunden erhoeht."
            }

            # Im Watchdog-freien Modus bleibt die Zeitmessung aktiv; die
            # automatische Abbruchaktion entfaellt. Der Zustand wird in jeder
            # Schleife neu gelesen, damit ein spaeteres 't' wieder greift.
            if ((Get-Date) -gt $deadline -and -not (Test-MaintenanceWatchdogDisabled)) {
                $timedOut = $true
                throw "Zeitueberschreitung beim Warten auf den Benutzerkontext ($TimeoutMinutes Minuten)."
            }

            Start-Sleep -Seconds 2
        }

        $exitCode = [int]((Get-Content -LiteralPath $context.ExitCodePath -Raw).Trim())

        if (Test-Path -LiteralPath $context.LogPath) {
            $stagingContent = [IO.File]::ReadAllText($context.LogPath)
            [IO.File]::AppendAllText($LogFile, $stagingContent, (New-Object Text.UTF8Encoding($true)))
        }
        if (Test-Path -LiteralPath $context.ErrorLogPath) {
            $stagingError = [IO.File]::ReadAllText($context.ErrorLogPath)
            [IO.File]::AppendAllText($LogFile, $stagingError, (New-Object Text.UTF8Encoding($true)))
        }

        return $exitCode
    }
    catch {
        # Ueberspringen wird als eigene Abbruchursache an den Aufrufer
        # weitergereicht, damit er den Schritt als uebersprungen verbucht.
        if ($_.Exception -is [System.OperationCanceledException]) { throw }
        throw "Befehl im Benutzerkontext konnte nicht ausgefuehrt werden: $($_.Exception.Message)"
    }
    finally {
        # Bei Abbruch, Ueberspringen oder Watchdog die Staging-Protokolle fuer
        # das Diagnose-Paket sichern, bevor der Ordner verschwindet.
        if ($timedOut) {
            Save-MaintenanceDiagnosticCapture -SourcePath $context.Directory -Label 'benutzerkontext'
        }
        if ($timedOut -and $runningTask) {
            try { $runningTask.Stop() } catch { Write-Verbose "Temporaere Aufgabe konnte nicht gestoppt werden: $($_.Exception.Message)" }
        }
        if ($timedOut -and $registeredTask) {
            try { $registeredTask.Stop(0) } catch { Write-Verbose "Temporaere Aufgabe konnte nicht gestoppt werden: $($_.Exception.Message)" }
        }
        # Der Wrapper hat seine PID hinterlegt. 'Stop-ScheduledTask' beendet
        # nur die Aufgabeninstanz, nicht zwingend den Enkelbaum (Lauf
        # 10.12.2026: Spiele-Launcher liefen weiter). Deshalb den gemeldeten
        # Prozessbaum zusaetzlich gewaltsam beenden.
        if ($timedOut -and -not [string]::IsNullOrWhiteSpace($pidPath) -and (Test-Path -LiteralPath $pidPath)) {
            $childPid = 0
            try {
                $childPid = [int]((Get-Content -LiteralPath $pidPath -Raw).Trim())
            }
            catch {
                Write-Verbose "Wrapper-PID nicht lesbar: $($_.Exception.Message)"
            }
            if ($childPid -gt 0) {
                try {
                    & taskkill.exe /PID $childPid /T /F *> $null
                    Write-Verbose "Prozessbaum des Benutzerkontexts ($childPid) beendet."
                }
                catch {
                    Write-Verbose "Prozessbaum $childPid nicht beendbar: $($_.Exception.Message)"
                }
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($pidPath)) {
            Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue
        }
        if ($taskFolder) {
            try {
                $taskFolder.DeleteTask($taskName, 0)
            }
            catch {
                Write-Verbose "Temporaere Aufgabe '$taskName' konnte nicht entfernt werden: $($_.Exception.Message)"
            }
        }
        if ($null -ne $wrapperHandle) {
            $wrapperHandle.Dispose()
        }
        Remove-Item -LiteralPath $context.Directory -Recurse -Force -ErrorAction SilentlyContinue
    }
}
