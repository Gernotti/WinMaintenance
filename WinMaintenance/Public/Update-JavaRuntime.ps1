function Update-JavaRuntime {
    <#
    .SYNOPSIS
        Aktualisiert Oracle JRE 8 (x64 und x86) ueber winget.

    .DESCRIPTION
        Prueft die installierten Oracle-JRE-8-Installationen je Architektur
        (Registry, 32/64 Bit) und aktualisiert sie getrennt ueber
        'winget upgrade --id Oracle.JavaRuntimeEnvironment --architecture
        <x64|x86>'. Aktualisiert wird nur, wenn tatsaechlich eine neuere
        Version vorliegt: Massgeblich sind die Oracle-Baseline
        (https://javadl-esd-secure.oracle.com/update/baseline.version) und die
        Rueckmeldung von winget (Exit-Code -1978335189 = kein Update).

        Temurin/OpenJDK ist bewusst nicht Bestandteil dieser Funktion; es
        wird ueber Chocolatey verwaltet und nicht angefasst.

        Laufen Java-Prozesse der JRE-8-Installationen (z. B. JDownloader),
        wird das Update im Standardlauf mit einer Warnung uebersprungen.
        Mit -StopJavaProcesses werden diese Prozesse vor dem Update beendet
        (entspricht dem TUI-Unterpunkt 'abhaengige Programme beenden', der
        standardmaessig deaktiviert ist).

        Die Installation erfolgt im Maschinenkontext und benoetigt
        Administratorrechte. Laeuft der Aufrufer nicht erhoeht, wird der
        gesamte Ablauf ueber 'Invoke-ElevatedCommand' in einem erhoehten
        Prozess ausgefuehrt (eine UAC-Abfrage fuer beide Architekturen).

        JAVA_HOME wird nur nachgezogen, wenn es auf die aktualisierte
        JRE-8-Installation zeigt; ein anderes JDK bleibt unveraendert. Der
        Abschluss steht als Zeile
        'Java: X aktualisiert, Y uebersprungen (bereits aktuell),
        Z fehlgeschlagen.' im Log. Werden laufende Java-Prozesse nicht
        beendet, lautet die Zeile entsprechend
        'Y uebersprungen (laufende Java-Prozesse)'.

    .PARAMETER StopJavaProcesses
        Beendet laufende Java-Prozesse der JRE-8-Installationen vor dem
        Update. Standardmaessig deaktiviert (Standardlauf ueberspringt mit
        Warnung).

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Tageslogdatei verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute Erhoehung im Kindprozess.

    .EXAMPLE
        Update-JavaRuntime

    .EXAMPLE
        Update-JavaRuntime -StopJavaProcesses

    .EXAMPLE
        Update-JavaRuntime -WhatIf

    .NOTES
        Fehler und uebersprungene Laeufe werden mit den EventIDs des Schritts 9
        (Warnung bei kein Update, fehlendem winget oder laufenden Java-Prozessen) protokolliert.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [switch]$StopJavaProcesses,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation
    )

    $stepName = 'Java-Updates'

    $wingetCommand = Get-WingetCommand
    $installations = @(Get-JavaInstallation)

    if ($installations.Count -eq 0) {
        $message = 'Keine Oracle-JRE-8-Installation gefunden - Schritt uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Java: 0 aktualisiert, 0 uebersprungen, 0 fehlgeschlagen.' |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 9 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if (-not $wingetCommand) {
        $message = 'winget nicht gefunden - Java-Update uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Java: 0 aktualisiert, 0 uebersprungen, 0 fehlgeschlagen.' |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 9 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('Oracle JRE 8', 'auf Updates pruefen und installieren')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and -not (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        # Gesamten Ablauf erhoeht ausfuehren (x64 und x86 in einem
        # Kindprozess, nur eine UAC-Abfrage).
        $tempDirectory = Join-Path $env:TEMP ('WinMaintenance_Java_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'update-java.ps1'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path
        $escapedLogPath = $LogPath.Replace("'", "''")
        $stopArgument = ''
        if ($StopJavaProcesses) {
            $stopArgument = ' -StopJavaProcesses'
        }

        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -Call "Update-JavaRuntime -SkipElevation$stopArgument -LogPath '$escapedLogPath'"
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        try {
            $logOffsetBefore = 0
            if (Test-Path -LiteralPath $LogPath) {
                $logOffsetBefore = [IO.File]::ReadAllText($LogPath).Length
            }

            $preferredPowerShell = Get-PreferredPowerShellExecutable
            if ($null -ne $preferredPowerShell) {
                $powerShellPath = $preferredPowerShell.Path
            }
            else {
                $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            }

            $exitCode = Invoke-ElevatedCommand -FilePath $powerShellPath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $childScript) -LogFile $LogPath -WorkingDirectory $env:USERPROFILE
            if ($exitCode -ne 0) {
                $appendedText = (Read-SteamLogDelta -Path $LogPath -Offset $logOffsetBefore).Text
                throw (New-MaintenanceContextFailureException -FunctionName 'Java-Aktualisierung' -ExitCode $exitCode -Text $appendedText)
            }
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -StepId 9 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

        foreach ($installation in $installations) {
            "Installiert: Java $($installation.Version) ($($installation.Architecture)) in $($installation.JavaHome)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        $baseline = Get-JavaUpdateBaseline
        if ($null -ne $baseline) {
            "Oracle-Baseline: $($baseline.Version)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            'Oracle-Baseline nicht ermittelbar - winget prueft die Verfuegbarkeit.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        $targets = @()
        foreach ($installation in $installations) {
            if ($null -eq $baseline -or $installation.Build -lt $baseline.Build) {
                $targets += $installation
            }
        }

        $skippedCount = $installations.Count - $targets.Count

        if ($targets.Count -eq 0) {
            $reason = 'Alle installierten Oracle-JRE-8-Architekturen sind bereits aktuell.'
            "Java: 0 aktualisiert, $skippedCount uebersprungen (bereits aktuell), 0 fehlgeschlagen." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message "$stepName uebersprungen: $reason" -EventID (Get-MaintenanceStepEventId -StepId 9 -Kind Warning) -Type Warning
            Write-Warning "$stepName uebersprungen: $reason"
            Complete-MaintenanceStep -StepId 9 -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $reason -LogPath $LogPath
            return
        }

        $javaProcesses = @(Get-JavaProcess -Installation $installations)
        if ($javaProcesses.Count -gt 0) {
            $processLabels = @(
                foreach ($javaProcess in $javaProcesses) {
                    $label = "$($javaProcess.Name) ($($javaProcess.Id))"
                    if (-not [string]::IsNullOrWhiteSpace($javaProcess.CommandLine)) {
                        $label += " [$($javaProcess.CommandLine)]"
                    }
                    $label
                }
            )
            $processList = $processLabels -join ', '

            if (-not $StopJavaProcesses) {
                $reason = "Laufende Java-Prozesse: $processList. Update wird im Standardlauf nicht erzwungen."
                "Java: 0 aktualisiert, $($installations.Count) uebersprungen (laufende Java-Prozesse), 0 fehlgeschlagen." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceEvent -Message "$stepName uebersprungen: $reason" -EventID (Get-MaintenanceStepEventId -StepId 9 -Kind Warning) -Type Warning
                Write-Warning "$stepName uebersprungen: $reason"
                Complete-MaintenanceStep -StepId 9 -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $reason -LogPath $LogPath
                return
            }

            foreach ($process in $javaProcesses) {
                "Beende Java-Prozess $($process.Name) ($($process.Id))." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                try {
                    Stop-Process -Id $process.Id -Force -ErrorAction Stop
                }
                catch {
                    "Konnte Java-Prozess $($process.Id) nicht beenden: $($_.Exception.Message)" |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
            }
        }

        $updatedCount = 0
        $failedArchitectures = @()

        foreach ($target in $targets) {
            "--- winget upgrade Oracle.JavaRuntimeEnvironment --architecture $($target.Architecture) ---" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $global:LASTEXITCODE = 0

            try {
                & $wingetCommand upgrade --id 'Oracle.JavaRuntimeEnvironment' --architecture $target.Architecture --silent --disable-interactivity --accept-package-agreements --accept-source-agreements --include-unknown *>&1 |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            catch {
                $failedArchitectures += $target.Architecture
                "Java $($target.Architecture) fehlgeschlagen: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            $wingetExitCode = 0
            if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                $wingetExitCode = $LASTEXITCODE
            }

            if ($wingetExitCode -eq 0 -or $wingetExitCode -eq 3010 -or $wingetExitCode -eq 1641) {
                $updatedCount++
                "Java $($target.Architecture): aktualisiert (Exit-Code $wingetExitCode)." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                if ($wingetExitCode -ne 0) {
                    "Java $($target.Architecture): Neustart erforderlich (MSI-Exit-Code $wingetExitCode)." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
            }
            elseif ($wingetExitCode -eq -1978335189) {
                # 0x8A15002B: kein anwendbares Update (kein Fehler).
                $skippedCount++
                "Java $($target.Architecture): kein Update verfuegbar (Exit-Code $wingetExitCode)." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            else {
                $failedArchitectures += $target.Architecture
                "Java $($target.Architecture) fehlgeschlagen (Exit-Code $wingetExitCode)." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }

        if ($updatedCount -gt 0) {
            # JAVA_HOME nur nachziehen, wenn es auf die alte JRE-8-Installation
            # zeigt. Ein anderes JDK (Temurin) bleibt unangetastet.
            $newInstallations = @(Get-JavaInstallation)
            foreach ($target in $targets) {
                $newInstallation = $newInstallations |
                    Where-Object { $_.Architecture -eq $target.Architecture } |
                    Select-Object -First 1
                if ($null -eq $newInstallation) {
                    continue
                }
                if ([string]::Equals($newInstallation.JavaHome, $target.JavaHome, [StringComparison]::OrdinalIgnoreCase)) {
                    continue
                }

                try {
                    $javaHomeResult = Update-JavaHome -OldJavaHome $target.JavaHome -NewJavaHome $newInstallation.JavaHome
                    if ($javaHomeResult.Changed) {
                        "JAVA_HOME ($($javaHomeResult.Scope)) von '$($javaHomeResult.OldValue)' auf '$($javaHomeResult.NewValue)' gesetzt." |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    }
                    elseif ($null -eq $javaHomeResult.Scope) {
                        "JAVA_HOME zeigt nicht auf $($target.JavaHome); unveraendert." |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    }
                }
                catch {
                    "JAVA_HOME konnte nicht angepasst werden: $($_.Exception.Message)" |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
            }
        }

        $summary = "Java: $updatedCount aktualisiert, $skippedCount uebersprungen (bereits aktuell), $($failedArchitectures.Count) fehlgeschlagen."
        $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($failedArchitectures.Count -gt 0) {
            throw (New-MaintenanceFailureException -Message "Java-Aktualisierung fuer folgende Architekturen fehlgeschlagen: $($failedArchitectures -join ', ')" -Part @('x64', 'x86') -FailedPart $failedArchitectures)
        }

        Complete-MaintenanceStep -StepId 9 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Java-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 9 -Kind Error) -Type Error
        throw
    }
}
