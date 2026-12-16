function Clear-DevCache {
    <#
    .SYNOPSIS
        Leert die Caches von Entwicklerwerkzeugen.

    .DESCRIPTION
        Fuehrt die in 'Get-DevCacheDefinition' hinterlegten
        Cache-Bereinigungen aus (standardmaessig pip und NuGet). Die Ausgabe
        wird in die Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log' im
        Benutzerprofil geschrieben.

        Die Caches gelten pro Benutzer, daher laeuft der Schritt im
        Benutzerkontext. Ist der Aufrufer erhoeht, wird der gesamte Ablauf in
        einem de-elevierten Kindprozess ausgefuehrt.

        Fehlt ein Werkzeug, wird der zugehoerige Eintrag uebersprungen
        (Warnung des Schritts 15). Ein Eintrag kann eine Voraussetzung nennen
        (z. B. 'RequiresDotNetSdk' fuer 'dotnet nuget locals') und einen
        CachePath, der ohne verfuegbares Werkzeug direkt geleert wird. Faellt
        eine Bereinigung fehl, werden die uebrigen weiterhin versucht; der
        Schritt schlaegt am Ende fehl (Fehler des Schritts 15).

        Weitere Cache-Bereinigungen werden ausschliesslich in
        'Get-DevCacheDefinition' ergaenzt (ein Eintrag pro Befehl).

    .PARAMETER Name
        Optional: nur die genannten Eintraege ausfuehren, z. B. -Name 'pip'.
        Ohne Angabe werden alle definierten Caches bereinigt.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute De-Elevation im Kindprozess.

    .EXAMPLE
        Clear-DevCache

    .EXAMPLE
        Clear-DevCache -Name 'pip' -Verbose
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string[]]$Name,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation
    )

    $definitions = @(Get-DevCacheDefinition)

    if ($Name) {
        $unknownNames = @($Name | Where-Object { $definitions.Name -notcontains $_ })
        if ($unknownNames.Count -gt 0) {
            $validNames = ($definitions.Name) -join ', '
            throw "Unbekannte Cache-Namen: $($unknownNames -join ', '). Gueltig sind: $validNames."
        }

        $definitions = @($definitions | Where-Object { $Name -contains $_.Name })
    }

    if (-not $PSCmdlet.ShouldProcess('Entwickler-Caches', 'definierte Cache-Bereinigungen ausfuehren')) {
        Write-MaintenanceLogSection -Name 'Entwickler-Caches leeren' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'Entwickler-Caches leeren' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        # Gesamten Ablauf im Benutzerkontext ausfuehren (Caches gelten pro Benutzer).
        $tempDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_DevCache_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'clear-devcache.ps1'
        $childLog = Join-Path $tempDirectory 'child.log'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path

        $childParameters = @{
            SkipElevation = $true
            LogPath = $LogPath
        }
        if ($Name) {
            $childParameters.Name = @($Name)
        }

        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -CommandName 'Clear-DevCache' -Parameters $childParameters -LogPath $LogPath
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        try {
            $exitCode = Invoke-UnelevatedScript -ScriptPath $childScript -LogFile $childLog -TimeoutMinutes 30
            if ($exitCode -ne 0) {
                throw (New-MaintenanceContextFailureException -FunctionName 'Cache-Bereinigung' -ExitCode $exitCode -ChildLog $childLog)
            }
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    $previousEncoding = [Console]::OutputEncoding

    try {
        $stopwatch = Start-MaintenanceStep -StepId 15 -Name 'Entwickler-Caches leeren'
        Write-MaintenanceLogSection -Name 'Entwickler-Caches leeren' -LogPath $LogPath | Out-Null

        # dotnet gibt seine Ausgabe als UTF-8 aus; PowerShell dekodiert native
        # Ausgaben sonst mit der OEM-Codepage (Buchstabensalat wie "f├╝r").
        try {
            [Console]::OutputEncoding = [Text.Encoding]::UTF8
        }
        catch {
            Write-Verbose "Konsolen-Codepage konnte nicht auf UTF-8 gesetzt werden: $($_.Exception.Message)"
        }

        $clearedCount = 0
        $skippedCount = 0
        $failedCaches = @()

        foreach ($definition in $definitions) {
            if (Test-MaintenanceAbortRequested) {
                'Entwickler-Caches: restliche Caches wegen Benutzerabbruch uebersprungen.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                break
            }
            $cacheProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name $definition.Name -LogPath $LogPath | Out-Null
            $candidateNames = @($definition.Command)
            if ($definition.PSObject.Properties.Name -contains 'CommandCandidates') {
                $candidateNames += @($definition.CommandCandidates)
            }
            $candidateNames = @($candidateNames |
                    Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
                    Select-Object -Unique)

            $foundCommand = $null
            foreach ($candidateName in $candidateNames) {
                $foundCommand = Get-Command -Name $candidateName -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($null -ne $foundCommand) {
                    break
                }
            }

            if ($null -eq $foundCommand) {
                # Manche Caches lassen sich ohne das Werkzeug direkt leeren
                # (z. B. der pip-Cache). Fehlt das Werkzeug, ist das Verzeichnis
                # der gleiche Cache; es wird deshalb als Fallback verwendet.
                $cachePath = $null
                if ($definition.PSObject.Properties.Name -contains 'CachePath') {
                    $cachePath = [string]$definition.CachePath
                }

                if (-not [string]::IsNullOrWhiteSpace($cachePath)) {
                    $expandedCachePath = [Environment]::ExpandEnvironmentVariables($cachePath)
                    $cacheItem = Get-Item -LiteralPath $expandedCachePath -Force -ErrorAction SilentlyContinue
                    if ($null -eq $cacheItem) {
                        $skippedCount++
                        "$($definition.Name): uebersprungen (Befehl '$($definition.Command)' nicht gefunden, Cache-Verzeichnis nicht vorhanden)" |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        Write-MaintenanceStepOutcome -Name $definition.Name -Status 'uebersprungen' -Reason 'Werkzeug und Cache-Verzeichnis nicht vorhanden.' -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                        continue
                    }

                    if ($cacheItem -isnot [IO.DirectoryInfo]) {
                        $skippedCount++
                        "$($definition.Name): uebersprungen (Cache-Pfad ist kein Verzeichnis)" |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        Write-MaintenanceStepOutcome -Name $definition.Name -Status 'uebersprungen' -Reason 'Cache-Pfad ist kein Verzeichnis.' -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                        continue
                    }

                    if ([bool]($cacheItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                        $skippedCount++
                        "$($definition.Name): uebersprungen (Cache-Verzeichnis ist eine Verknuepfung)" |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        Write-MaintenanceStepOutcome -Name $definition.Name -Status 'uebersprungen' -Reason 'Cache-Verzeichnis ist eine Verknuepfung.' -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                        continue
                    }

                    try {
                        Remove-Item -LiteralPath $expandedCachePath -Recurse -Force -ErrorAction Stop
                        $clearedCount++
                        "$($definition.Name): Befehl '$($definition.Command)' nicht gefunden - Cache-Verzeichnis direkt geleert." |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        Write-MaintenanceStepOutcome -Name $definition.Name -Status 'erledigt' -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    }
                    catch {
                        $failedCaches += $definition.Name
                        "$($definition.Name) fehlgeschlagen: $($_.Exception.Message)" |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        Write-MaintenanceStepOutcome -Name $definition.Name -Status 'gescheitert' -Reason $_.Exception.Message -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    }
                    continue
                }

                $skippedCount++
                "$($definition.Name): uebersprungen (Befehl '$($definition.Command)' nicht gefunden)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'uebersprungen' -Reason 'Befehl nicht gefunden.' -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                continue
            }

            $prerequisiteName = $null
            if ($definition.PSObject.Properties.Name -contains 'RequiresDotNetSdk' -and $definition.RequiresDotNetSdk) {
                $prerequisiteName = 'DotNetSdk'
            }
            if ($null -ne $prerequisiteName -and -not (Test-DevCachePrerequisite -Name $prerequisiteName)) {
                $skippedCount++
                "$($definition.Name): uebersprungen (.NET-SDK nicht gefunden)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'uebersprungen' -Reason '.NET-SDK nicht gefunden.' -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                continue
            }

            $commandSource = $foundCommand.Source
            if (-not $commandSource) {
                $commandSource = $definition.Command
            }

            "--- $($definition.Name) ($($definition.Description)): $commandSource $($definition.Arguments -join ' ') ---" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            $commandArguments = @($definition.Arguments)
            $global:LASTEXITCODE = 0

            $previousErrorAction = $ErrorActionPreference
            try {
                # Fehlerausgaben externer Werkzeuge kommen als ErrorRecord an.
                # Ohne Umwandlung in Text landen PowerShell-Stacktraces im Log
                # (z. B. bei "pip cache purge" mit leerem Cache).
                #
                # Windows PowerShell 5.1 macht aus einer native stderr-Zeile
                # bei $ErrorActionPreference='Stop' eine abbrechende Ausnahme
                # (NativeCommandError), obwohl das Werkzeug mit Exit-Code 0
                # endet (pip: "No matching packages"). Fuer die Dauer des
                # Aufrufs deshalb 'Continue'; die Bewertung erfolgt ueber
                # $LASTEXITCODE.
                $ErrorActionPreference = 'Continue'
                # Den aufgeloesten Befehl ausfuehren, nicht den Wunschnamen:
                # Fehlt z. B. 'python', aber 'py' ist vorhanden, liefe sonst
                # weiterhin der nicht vorhandene Name.
                & $foundCommand @commandArguments *>&1 |
                    ForEach-Object {
                        if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.ToString() } else { $_ }
                    } |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            catch {
                $failedCaches += $definition.Name
                "$($definition.Name) fehlgeschlagen: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'gescheitert' -Reason $_.Exception.Message -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                continue
            }
            finally {
                $ErrorActionPreference = $previousErrorAction
            }

            $cacheExitCode = 0
            if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                $cacheExitCode = $LASTEXITCODE
            }

            if ($cacheExitCode -ne 0) {
                $failedCaches += $definition.Name
                "$($definition.Name) fehlgeschlagen (Exit-Code $cacheExitCode)." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'gescheitert' -Reason "Exit-Code $cacheExitCode." -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
            }
            else {
                $clearedCount++
                "$($definition.Name): Cache geleert." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'erledigt' -ElapsedSeconds $cacheProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
            }
        }

        "Caches: $clearedCount bereinigt, $skippedCount uebersprungen, $($failedCaches.Count) fehlgeschlagen." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $stepStatus = 'erledigt'
        $stepReason = $null
        if ($definitions.Count -gt 0 -and $skippedCount -eq $definitions.Count) {
            $message = 'Keiner der konfigurierten Cache-Befehle wurde gefunden - Schritt uebersprungen.'
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 15 -Kind Warning) -Type Warning
            Write-Warning $message
            $stepStatus = 'uebersprungen'
            $stepReason = $message
        }

        if ($failedCaches.Count -gt 0) {
            throw (New-MaintenanceFailureException -Message "Cache-Bereinigung fuer folgende Eintraege fehlgeschlagen: $($failedCaches -join ', ')" -Part @($definitions.Name) -FailedPart $failedCaches)
        }

        Complete-MaintenanceStep -StepId 15 -Name 'Entwickler-Caches leeren' -Stopwatch $stopwatch -Status $stepStatus -Reason $stepReason -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Entwickler-Caches leeren' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Cache-Bereinigung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 15 -Kind Error) -Type Error
        throw
    }
    finally {
        [Console]::OutputEncoding = $previousEncoding
    }
}
