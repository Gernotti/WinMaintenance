function Invoke-UserScript {
    <#
    .SYNOPSIS
        Fuehrt benutzereigene Skripte aus.

    .DESCRIPTION
        Fuehrt die aktivierten Eintraege der konfigurierten Skriptliste als
        jeweils eigenen Prozess aus. PowerShell-Skripte laufen mit der
        laufenden PowerShell-Engine, Batchdateien mit cmd.exe und
        VBScript-/JScript-/WSF-Dateien mit cscript.exe.

        Skripte mit Admin-Kennzeichnung laufen im erhoehten Kontext; ohne
        verfuegbare Erhoehung werden sie mit Warnung uebersprungen. Skripte
        ohne Admin-Kennzeichnung laufen im Benutzerkontext und werden bei
        erhoehtem Wartungslauf dafuer de-eleviert.

        Jedes Skript hat ein eigenes Zeitlimit (Standard 10 Minuten), laeuft
        im eigenen Skriptverzeichnis und wird mit Ausgabe, Exit-Code, Laufzeit
        und Timeout-Abbruch protokolliert. Nach einem Fehler oder Timeout
        laufen die uebrigen Skripte weiter; am Ende scheitert der Schritt,
        wenn mindestens ein Skript fehlgeschlagen oder in ein Timeout
        gelaufen ist.

    .PARAMETER Scripts
        Liste der Skripteintraege mit Name, Path, Admin, Enabled und optional
        Parameters.

    .PARAMETER TimeoutMinutes
        Zeitlimit je Skript in Minuten (Standard 10).

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .EXAMPLE
        Invoke-UserScript -Scripts $script:userScripts

    .OUTPUTS
        PSCustomObject mit der Gesamtbilanz.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()]
        [object[]]$Scripts = @(),

        [double]$TimeoutMinutes = 10,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $result = [pscustomobject]@{
        Executed = 0
        Failed = 0
        Skipped = 0
        TimedOut = 0
        ElapsedSeconds = 0.0
    }

    $enabledScripts = @($Scripts | Where-Object { $null -ne $_ -and [bool]$_.enabled })
    if ($enabledScripts.Count -eq 0) {
        Write-MaintenanceLogSection -Name 'Benutzereigene Skripts' -LogPath $LogPath | Out-Null
        'Keine benutzereigenen Skripte aktiviert - nichts zu tun.' |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        return $result
    }

    $targetText = (@($enabledScripts | ForEach-Object { [string]$_.name }) -join ', ')
    if (-not $PSCmdlet.ShouldProcess($targetText, 'benutzereigene Skripte ausfuehren')) {
        Write-MaintenanceLogSection -Name 'Benutzereigene Skripts' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'Benutzereigene Skripts' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath | Out-Null
        return $result
    }

    $effectiveTimeoutMinutes = if ($TimeoutMinutes -gt 0) { $TimeoutMinutes } else { 10 }
    $childOutputEncoding = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
    $warnings = @()
    $failedScripts = @()
    $nameList = @($enabledScripts | ForEach-Object { [string]$_.name })
    $stopwatch = Start-MaintenanceStep -StepId 16 -Name 'Benutzereigene Skripts'

    try {
        Write-MaintenanceLogSection -Name 'Benutzereigene Skripts' -LogPath $LogPath | Out-Null
        "Zeitlimit je Skript: $effectiveTimeoutMinutes Minuten." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        foreach ($entry in $enabledScripts) {
            if (Test-MaintenanceAbortRequested) {
                'Benutzereigene Skripts: restliche Skripte wegen Benutzerabbruch uebersprungen.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                break
            }

            $scriptName = [string]$entry.name
            if ([string]::IsNullOrWhiteSpace($scriptName)) { $scriptName = [IO.Path]::GetFileNameWithoutExtension([string]$entry.path) }
            $needsAdmin = [bool]$entry.admin
            $modeText = if ($needsAdmin) { 'Admin' } else { 'Benutzer' }
            $check = Test-UserScriptPath -Path ([string]$entry.path)
            if (-not $check.Valid) {
                $result.Failed++
                $failedScripts += $scriptName
                $warning = "Skript '$scriptName' ungueltig: $($check.Reason)."
                $warning | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $warnings += $warning
                continue
            }

            $scriptParameters = ''
            if ($entry.PSObject.Properties.Name -contains 'parameters') { $scriptParameters = [string]$entry.parameters }
            $command = Get-UserScriptCommand -Path $check.Path -Parameters $scriptParameters
            if (-not $command.Valid) {
                $result.Failed++
                $failedScripts += $scriptName
                $warning = "Skript '$scriptName' nicht ausfuehrbar: $($command.Reason)."
                $warning | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $warnings += $warning
                continue
            }

            $scriptDirectory = Split-Path -Parent $check.Path
            $parameterText = if ([string]::IsNullOrWhiteSpace($scriptParameters)) { 'keine' } else { $scriptParameters }
            "--- Benutzereigenes Skript '$scriptName' ($modeText, Parameter: $parameterText): $($check.Path) ---" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            if ($needsAdmin -and -not (Test-IsElevated)) {
                $result.Skipped++
                $warning = "Skript '$scriptName' benoetigt Admin-Rechte und wird ohne Erhoehung uebersprungen."
                $warning | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $warnings += $warning
                continue
            }

            $scriptStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                if (-not $needsAdmin -and (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
                    $deElevatedTimeout = [Math]::Max(1, [int][Math]::Ceiling($effectiveTimeoutMinutes))
                    $exitCode = Invoke-UnelevatedCommand -FilePath $command.FilePath -ArgumentList @($command.Arguments) -LogFile $LogPath -WorkingDirectory $scriptDirectory -TimeoutMinutes $deElevatedTimeout
                    $scriptStopwatch.Stop()
                    $seconds = [Math]::Round($scriptStopwatch.Elapsed.TotalSeconds, 1)
                    if ($exitCode -eq 0) {
                        $result.Executed++
                        "Skript '$scriptName' beendet (Exit-Code 0, $seconds s, Benutzerkontext)." |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    }
                    else {
                        $result.Failed++
                        $failedScripts += $scriptName
                        "Skript '$scriptName' fehlgeschlagen (Exit-Code $exitCode, $seconds s, Benutzerkontext)." |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    }
                }
                else {
                    # Kindprozesse (PowerShell, cmd, cscript) schreiben in der
                    # OEM-Codepage. Codepage und Dekodierung fuer die Dauer des
                    # Aufrufs festlegen, damit Umlaute unabhaengig von der
                    # Console.OutputEncoding des Hosts erhalten bleiben.
                    $previousConsoleEncoding = $null
                    try {
                        $previousConsoleEncoding = [Console]::OutputEncoding
                        [Console]::OutputEncoding = $childOutputEncoding
                    }
                    catch {
                        $previousConsoleEncoding = $null
                    }
                    try {
                        $run = Invoke-ExternalCommandWithTimeout -FilePath $command.FilePath -ArgumentList @($command.Arguments) -TimeoutMinutes $effectiveTimeoutMinutes -GraceSeconds 5 -StepName "Benutzereigenes Skript: $scriptName" -LogPath $LogPath -WorkingDirectory $scriptDirectory -StandardOutputEncoding $childOutputEncoding
                    }
                    finally {
                        if ($null -ne $previousConsoleEncoding) {
                            try { [Console]::OutputEncoding = $previousConsoleEncoding }
                            catch { Write-Verbose "Konsolen-Codepage nicht wiederherstellbar: $($_.Exception.Message)" }
                        }
                    }
                    $scriptStopwatch.Stop()
                    $seconds = [Math]::Round($scriptStopwatch.Elapsed.TotalSeconds, 1)
                    if ($run.TimedOut) {
                        $result.TimedOut++
                        $result.Failed++
                        $failedScripts += $scriptName
                        "Skript '$scriptName' nach $seconds s per Zeitlimit beendet (Timeout)." |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    }
                    elseif ($run.Completed -and [int]$run.ExitCode -eq 0) {
                        $result.Executed++
                        "Skript '$scriptName' beendet (Exit-Code 0, $seconds s, $modeText)." |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    }
                    else {
                        $result.Failed++
                        $failedScripts += $scriptName
                        $exitText = if ($null -eq $run.ExitCode) { 'unbekannt' } else { [string]$run.ExitCode }
                        "Skript '$scriptName' fehlgeschlagen (Exit-Code $exitText, $seconds s, $modeText)." |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    }
                }
            }
            catch [System.OperationCanceledException] {
                throw
            }
            catch {
                $scriptStopwatch.Stop()
                $seconds = [Math]::Round($scriptStopwatch.Elapsed.TotalSeconds, 1)
                $message = $_.Exception.Message
                if ($message -match 'Zeitueberschreitung') {
                    $result.TimedOut++
                    "Skript '$scriptName' nach $seconds s per Zeitlimit beendet (Timeout)." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
                else {
                    "Skript '$scriptName' fehlgeschlagen (Exit-Code unbekannt, $seconds s): $message" |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
                $result.Failed++
                $failedScripts += $scriptName
            }
        }

        $result.ElapsedSeconds = [Math]::Round($stopwatch.Elapsed.TotalSeconds, 1)
        "Benutzereigene Skripts: $($result.Executed) ausgefuehrt, $($result.Failed) fehlgeschlagen, $($result.TimedOut) mit Zeitueberschreitung, $($result.Skipped) uebersprungen, $($result.ElapsedSeconds) s gesamt." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($warnings.Count -gt 0) {
            $warningMessage = "Benutzereigene Skripts: $($result.Skipped) uebersprungen, $($result.Failed) fehlgeschlagen. " + ($warnings -join ' ')
            Write-MaintenanceEvent -Message $warningMessage -EventID (Get-MaintenanceStepEventId -StepId 16 -Kind Warning) -Type Warning
        }

        if ($failedScripts.Count -gt 0) {
            throw (New-MaintenanceFailureException -Message "Benutzereigene Skripts fehlgeschlagen: $($failedScripts -join ', ')" -Part $nameList -FailedPart $failedScripts)
        }

        Complete-MaintenanceStep -StepId 16 -Name 'Benutzereigene Skripts' -Stopwatch $stopwatch -LogPath $LogPath
        return $result
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Benutzereigene Skripts' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message "Benutzereigene Skripts Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 16 -Kind Error) -Type Error
        throw
    }
}
