function Update-CliTool {
    <#
    .SYNOPSIS
        Aktualisiert Kommandozeilentools ueber deren eigenen Update-Befehl.

    .DESCRIPTION
        Fuehrt die in 'Get-CliToolDefinition' hinterlegten Aktualisierungen aus
        (standardmaessig 'opencode update', 'opencode plugin update',
        'openspec update', 'llmfit update', 'pi update' und
        'pi update --extensions'). Die Ausgabe wird in die Logdatei
        'WinMaintenance_YYYY-MM-DD_HH-mm.log' im Benutzerprofil geschrieben.
        Ein nicht installiertes oder nicht feststellbares Werkzeug wird
        uebersprungen und nie blind installiert oder aktualisiert.

        Die Werkzeuge sind pro Benutzer installiert, daher laeuft der Schritt im
        Benutzerkontext. Ist der Aufrufer erhoeht, wird der gesamte Ablauf in
        einem de-elevierten Kindprozess ausgefuehrt.

        Fehlt ein Werkzeug, wird der zugehoerige Eintrag uebersprungen
        (Warnung des Schritts 14). Faellt eine Aktualisierung fehl, werden die uebrigen
        weiterhin versucht; der Schritt schlaegt am Ende fehl (Fehler des Schritts 14).

        Ein erfolgreicher Aufruf gilt zunaechst als 'aktualisiert'. Meldet das
        Werkzeug in seiner Ausgabe selbst, dass nichts zu tun war, steht
        stattdessen 'bereits aktuell' im Log. Die Muster dafuer stehen je
        Eintrag in 'UpToDatePattern'; ohne Muster oder ohne Treffer bleibt es
        bei 'aktualisiert'.

        Traegt ein Eintrag ein 'VersionCheck'-Objekt, wird vor dem Update die
        installierte mit der verfuegbaren Version verglichen. Ist die
        installierte Version nicht ermittelbar (fehlendes Programm oder
        fehlgeschlagene lokale Abfrage), wird der Eintrag uebersprungen; es
        wird weder installiert noch aktualisiert. Ist keine neuere Fassung
        vorhanden, entfaellt der Binaer-Update-Befehl und das Log nennt die
        gepruefte Version (z. B. 'openspec: bereits aktuell (2.5.0).').
        Eintraege mit 'AlwaysUpdate' fuehren ihren Primaerbefehl dennoch aus
        (OpenSpec: 'openspec update' fuer die Skills); ihr Befehl
        'NewerVersionArguments' laeuft nur bei nachweislich neuerer Version.

        Weitere Werkzeuge werden ausschliesslich in 'Get-CliToolDefinition'
        ergaenzt (ein Eintrag pro Befehl).

        Ohne -Name wird zusaetzlich Pester innerhalb der Hauptversion 6 aktualisiert,
        je Engine (Windows PowerShell 5.1 und PowerShell 7) im Benutzerkontext.
        Das Log nennt dabei die gepinnte Version, z. B.
        'Pester (PowerShell 7): bereits aktuell auf V6.3.0 (Projekt-Pin)'.

        Ebenfalls ohne -Name wird PSScriptAnalyzer je Engine (Windows
        PowerShell 5.1 und PowerShell 7) aktualisiert, sofern er dort bereits
        installiert ist. Fehlt er in einer Engine, wird nichts installiert und
        der Status 'nicht installiert' mit Installationshinweis protokolliert.
        Ist eine neuere stabile Fassung in der PowerShell Gallery vorhanden,
        wird sie im Benutzerkontext installiert und in einem eigenen Prozess
        geprueft; das Log nennt z. B.
        'PSScriptAnalyzer (PowerShell 7): 1.25.0 -> 1.26.0 aktualisiert'.

        Mit -IncludeCompanionTools laufen zusaetzlich JDownloader, BleachBit
        (winapp2.ini) und OCCT als Unterpunkte desselben Schritts. JDownloader
        und BleachBit laufen im Benutzerkontext; OCCT wird unter Program Files
        ersetzt. Ist der Aufrufer erhoeht, uebernimmt er fuer diesen Fall
        Start-/Abschlussmarker und fuehrt OCCT selbst erhoeht aus, waehrend
        der Kindprozess die uebrigen Werkzeuge im Benutzerkontext erledigt.
        Ein direkter, nicht erhoehter Aufruf erreicht OCCT ueber
        'Invoke-ElevatedCommand' (eine UAC-Abfrage) bzw. ueberspringt es mit
        -RestrictedMode ohne UAC.

    .PARAMETER Name
        Optional: nur die genannten Eintraege ausfuehren, z. B. -Name 'opencode'.
        Ohne Angabe werden alle definierten Werkzeuge aktualisiert.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute De-Elevation im Kindprozess.

    .PARAMETER RestrictedMode
        Intern: eingeschraenkter Benutzermodus ohne UAC; wird an OCCT
        weitergegeben, damit ein Update unter Program Files ohne Download
        uebersprungen wird.

    .PARAMETER IncludeCompanionTools
        Fuehrt JDownloader, BleachBit und OCCT als Teil desselben Schritts aus.
        Das Wartungsskript setzt den Schalter, damit Schritt 10 erst nach
        allen Werkzeugen abgeschlossen wird.

    .PARAMETER SkipStepLifecycle
        Intern: der erhoehte Elternprozess hat Start- und Abschlussmarker des
        Schritts uebernommen und ruft OCCT nach dem Kindprozess selbst auf.

    .PARAMETER CountsPath
        Intern: Datei, in der der de-elevierte Kindprozess seine Zaehler fuer
        die spaetere Gesamtsumme im Elternprozess ablegt.

    .EXAMPLE
        Update-CliTool

    .EXAMPLE
        Update-CliTool -Name 'opencode' -Verbose
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string[]]$Name,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation,

        [switch]$RestrictedMode,

        # Fuehrt JDownloader, BleachBit und OCCT als Teil desselben Schritts
        # aus. Das Wartungsskript setzt den Schalter, damit Schritt 10 erst
        # nach allen Werkzeugen abgeschlossen wird.
        [switch]$IncludeCompanionTools,

        [switch]$SkipStepLifecycle,

        [string]$CountsPath,

        [switch]$SkipOpencode,

        [switch]$SkipOpencodePlugins,

        [switch]$SkipOpenspec,

        [switch]$SkipLlmfit,

        [switch]$SkipPi,

        [switch]$SkipPiExtensions,

        [switch]$SkipPester,

        [switch]$SkipPSScriptAnalyzer,

        [switch]$SkipJDownloader,

        [switch]$SkipBleachBit,

        [switch]$SkipOcct,

        [switch]$SkipReaAgents
    )

    $definitions = @(Get-CliToolDefinition)

    if ($Name) {
        $unknownNames = @($Name | Where-Object { $definitions.Name -notcontains $_ })
        if ($unknownNames.Count -gt 0) {
            $validNames = ($definitions.Name) -join ', '
            throw "Unbekannte CLI-Tool-Namen: $($unknownNames -join ', '). Gueltig sind: $validNames."
        }

        $definitions = @($definitions | Where-Object { $Name -contains $_.Name })
    }

    $skippedDefinitionNames = @()
    if ($SkipOpencode) { $skippedDefinitionNames += 'opencode' }
    if ($SkipOpencodePlugins) { $skippedDefinitionNames += 'opencode-plugins' }
    if ($SkipOpenspec) { $skippedDefinitionNames += 'openspec' }
    if ($SkipLlmfit) { $skippedDefinitionNames += 'llmfit' }
    if ($SkipPi) { $skippedDefinitionNames += 'pi' }
    if ($SkipPiExtensions) { $skippedDefinitionNames += 'pi-extensions' }
    if ($skippedDefinitionNames.Count -gt 0) {
        $definitions = @($definitions | Where-Object { $skippedDefinitionNames -notcontains $_.Name })
    }

    if (-not $PSCmdlet.ShouldProcess('CLI-Tools', 'definierte Aktualisierungen ausfuehren')) {
        Write-MaintenanceLogSection -Name 'CLI-Tools aktualisieren' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'CLI-Tools aktualisieren' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        # Gesamten Ablauf im Benutzerkontext ausfuehren (Werkzeuge gelten pro Benutzer).
        $tempDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_CliTool_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'update-clitool.ps1'
        $childLog = Join-Path $tempDirectory 'child.log'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path

        # Bei den Zusatzwerkzeugen uebernimmt der erhoehte Prozess die
        # Start-/Abschlussmarker und ruft OCCT nach dem de-elevierten
        # Kindprozess selbst auf; der Kindprozess erledigt nur die
        # Benutzerwerkzeuge (inkl. JDownloader und BleachBit) und legt seine
        # Zaehler fuer die gemeinsame Gesamtsumme in CountsPath ab.
        $ownsStepLifecycle = [bool]$IncludeCompanionTools
        $countsPath = $null
        $childParameters = @{
            SkipElevation = $true
            LogPath = $LogPath
        }
        if ($Name) {
            $childParameters.Name = @($Name)
        }
        if ($IncludeCompanionTools) {
            $childParameters.IncludeCompanionTools = $true
        }
        if ($RestrictedMode) {
            $childParameters.RestrictedMode = $true
        }
        if ($SkipOpencode) { $childParameters.SkipOpencode = $true }
        if ($SkipOpencodePlugins) { $childParameters.SkipOpencodePlugins = $true }
        if ($SkipOpenspec) { $childParameters.SkipOpenspec = $true }
        if ($SkipLlmfit) { $childParameters.SkipLlmfit = $true }
        if ($SkipPi) { $childParameters.SkipPi = $true }
        if ($SkipPiExtensions) { $childParameters.SkipPiExtensions = $true }
        if ($SkipPester) { $childParameters.SkipPester = $true }
        if ($SkipPSScriptAnalyzer) { $childParameters.SkipPSScriptAnalyzer = $true }
        if ($SkipJDownloader) { $childParameters.SkipJDownloader = $true }
        if ($SkipBleachBit) { $childParameters.SkipBleachBit = $true }
        if ($SkipOcct) { $childParameters.SkipOcct = $true }
        if ($SkipReaAgents) { $childParameters.SkipReaAgents = $true }
        if ($ownsStepLifecycle) {
            $childParameters.SkipStepLifecycle = $true
            $countsPath = Join-Path $tempDirectory 'cli-tool-counts.json'
            $childParameters.CountsPath = $countsPath
        }

        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -CommandName 'Update-CliTool' -Parameters $childParameters -LogPath $LogPath
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        $elevatedStopwatch = $null
        if ($ownsStepLifecycle) {
            $elevatedStopwatch = Start-MaintenanceStep -StepId 10 -Name 'CLI-Tools aktualisieren'
            Write-MaintenanceLogSection -Name 'CLI-Tools aktualisieren' -LogPath $LogPath | Out-Null
        }

        try {
            $exitCode = Invoke-UnelevatedScript -ScriptPath $childScript -LogFile $childLog -TimeoutMinutes 60
            $childCounts = $null
            if ($ownsStepLifecycle -and (Test-Path -LiteralPath $countsPath)) {
                try {
                    $childCounts = Get-Content -LiteralPath $countsPath -Raw -Encoding UTF8 | ConvertFrom-Json
                }
                catch {
                    $childCounts = $null
                }
            }
            if ($exitCode -ne 0) {
                if ($ownsStepLifecycle -and $null -ne $childCounts) {
                    $childFailed = @()
                    if ($null -ne $childCounts.PSObject.Properties['failed']) {
                        $childFailed = @($childCounts.failed)
                    }
                    "CLI-Tools: $([int]$childCounts.updated) aktualisiert, $([int]$childCounts.current) bereits aktuell, $([int]$childCounts.skipped) uebersprungen, $($childFailed.Count) fehlgeschlagen." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
                throw (New-MaintenanceContextFailureException -FunctionName 'CLI-Tool-Aktualisierung' -ExitCode $exitCode -ChildLog $childLog)
            }
            if ($ownsStepLifecycle) {
                $updatedCount = 0
                $currentCount = 0
                $skippedCount = 0
                $totalCount = 0
                $failedTools = @()
                if ($null -ne $childCounts) {
                    if ($null -ne $childCounts.PSObject.Properties['updated']) { $updatedCount = [int]$childCounts.updated }
                    if ($null -ne $childCounts.PSObject.Properties['current']) { $currentCount = [int]$childCounts.current }
                    if ($null -ne $childCounts.PSObject.Properties['skipped']) { $skippedCount = [int]$childCounts.skipped }
                    if ($null -ne $childCounts.PSObject.Properties['counted']) { $totalCount = [int]$childCounts.counted }
                    if ($null -ne $childCounts.PSObject.Properties['failed']) {
                        $failedTools = @($childCounts.failed | ForEach-Object { [string]$_ })
                    }
                }

                $occtResult = $null
                $occtError = $null
                if (-not $SkipOcct) {
                    try {
                        $occtResult = Update-Occt -RestrictedMode:$RestrictedMode -LogPath $LogPath
                    }
                    catch {
                        $failedTools += 'OCCT'
                        $occtError = $_
                    }
                    if ($null -ne $occtResult) {
                        switch ([string]$occtResult.Status) {
                            'aktualisiert' { $updatedCount++ }
                            'bereits aktuell' { $currentCount++ }
                            default { $skippedCount++ }
                        }
                    }
                    else {
                        $skippedCount++
                    }
                    $totalCount++
                }

                "CLI-Tools: $updatedCount aktualisiert, $currentCount bereits aktuell, $skippedCount uebersprungen, $($failedTools.Count) fehlgeschlagen." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

                if ($null -ne $occtError) {
                    Write-MaintenanceStepOutcome -Name 'CLI-Tools aktualisieren' -Status 'gescheitert' -Reason $occtError.Exception.Message -LogPath $LogPath
                    Write-MaintenanceEvent -Message "CLI-Tool-Aktualisierung Fehler: $($occtError.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Error) -Type Error
                    throw $occtError
                }

                $stepStatus = 'erledigt'
                $stepReason = $null
                if ($totalCount -gt 0 -and $skippedCount -eq $totalCount) {
                    $message = 'Keines der konfigurierten CLI-Tools wurde gefunden - Schritt uebersprungen.'
                    Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
                    Write-Warning $message
                    $stepStatus = 'uebersprungen'
                    $stepReason = $message
                }
                Complete-MaintenanceStep -StepId 10 -Name 'CLI-Tools aktualisieren' -Stopwatch $elevatedStopwatch -Status $stepStatus -Reason $stepReason -LogPath $LogPath
            }
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    $previousEncoding = [Console]::OutputEncoding
    $previousTerm = $env:TERM

    try {
        $stopwatch = $null
        if (-not $SkipStepLifecycle) {
            $stopwatch = Start-MaintenanceStep -StepId 10 -Name 'CLI-Tools aktualisieren'
            Write-MaintenanceLogSection -Name 'CLI-Tools aktualisieren' -LogPath $LogPath | Out-Null
        }

        # Die Werkzeuge geben ihre Ausgabe als UTF-8 aus; PowerShell dekodiert
        # native Ausgaben sonst mit der OEM-Codepage (Buchstabensalat wie
        # "ÔÇó"). Zusaetzlich TERM setzen, damit Unicode-Werkzeuge (opencode)
        # Rahmenzeichen statt ASCII-Ersatz verwenden ("┌" statt "T").
        try {
            [Console]::OutputEncoding = [Text.Encoding]::UTF8
        }
        catch {
            Write-Verbose "Konsolen-Codepage konnte nicht auf UTF-8 gesetzt werden: $($_.Exception.Message)"
        }
        # opencode erkennt Unicode-Unterstuetzung u. a. an TERM=xterm-256color;
        # der vorherige Wert wird im finally wiederhergestellt.
        $env:TERM = 'xterm-256color'

        $updatedCount = 0
        $currentCount = 0
        $skippedCount = 0
        $failedTools = @()

        $abortParts = Test-MaintenanceAbortRequested
        foreach ($definition in $definitions) {
            if ($abortParts) { break }
            $toolProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name $definition.Name -LogPath $LogPath | Out-Null
            $foundCommand = Get-Command -Name $definition.Command -ErrorAction SilentlyContinue
            if (-not $foundCommand) {
                $skippedCount++
                "$($definition.Name): uebersprungen (Befehl '$($definition.Command)' nicht gefunden)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'uebersprungen' -Reason 'Befehl nicht gefunden.' -ElapsedSeconds $toolProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                continue
            }

            $commandSource = $foundCommand.Source
            if (-not $commandSource) {
                $commandSource = $definition.Command
            }

            "--- $($definition.Name) ($($definition.Description)): $commandSource $($definition.Arguments -join ' ') ---" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            $alwaysUpdate = $false
            if ($definition.PSObject.Properties.Name -contains 'AlwaysUpdate') {
                $alwaysUpdate = [bool]$definition.AlwaysUpdate
            }
            $workingDirectory = $null
            if ($definition.PSObject.Properties.Name -contains 'WorkingDirectory' -and -not [string]::IsNullOrWhiteSpace([string]$definition.WorkingDirectory)) {
                $workingDirectory = [Environment]::ExpandEnvironmentVariables([string]$definition.WorkingDirectory)
            }
            $noopPatterns = @()
            if ($definition.PSObject.Properties.Name -contains 'NoopOutputPattern') {
                $noopPatterns = @($definition.NoopOutputPattern)
            }
            $noopReason = 'Erwartete Meldung ohne Aenderungsbedarf.'
            if ($definition.PSObject.Properties.Name -contains 'NoopOutputReason' -and -not [string]::IsNullOrWhiteSpace([string]$definition.NoopOutputReason)) {
                $noopReason = [string]$definition.NoopOutputReason
            }
            $newerVersionArguments = $null
            if ($definition.PSObject.Properties.Name -contains 'NewerVersionArguments') {
                $candidateArguments = @($definition.NewerVersionArguments)
                if ($candidateArguments.Count -gt 0) {
                    $newerVersionArguments = $candidateArguments
                }
            }

            # Optionaler Versionsvergleich: eine fehlende oder nicht
            # ermittelbare Installation wird uebersprungen und nie durch einen
            # Update- oder Installationsbefehl ersetzt.
            $versionCheck = $null
            if ($definition.PSObject.Properties.Name -contains 'VersionCheck') {
                $versionCheck = $definition.VersionCheck
            }

            $versionUpdateNeeded = $false
            if ($null -ne $versionCheck) {
                $installedVersion = Get-CliToolVersion -VersionCheck $versionCheck -Kind 'Installed'
                if ([string]::IsNullOrWhiteSpace([string]$installedVersion)) {
                    $skippedCount++
                    "$($definition.Name): uebersprungen (Installation nicht feststellbar oder nicht installiert)." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Write-MaintenanceStepOutcome -Name $definition.Name -Status 'uebersprungen' -Reason 'Installation nicht feststellbar oder nicht installiert.' -ElapsedSeconds $toolProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    continue
                }

                $latestVersion = Get-CliToolVersion -VersionCheck $versionCheck -Kind 'Latest'
                if (-not [string]::IsNullOrWhiteSpace([string]$latestVersion)) {
                    try {
                        $versionUpdateNeeded = ([version]$latestVersion) -gt ([version]$installedVersion)
                    }
                    catch {
                        # Vorabversionen wie '2.3.0-beta.1' kann [version]
                        # nicht lesen; unterschiedliche Angaben gelten dann
                        # als Aktualisierung.
                        $versionUpdateNeeded = ($installedVersion -ne $latestVersion)
                    }

                    if ($versionUpdateNeeded) {
                        "$($definition.Name): $installedVersion -> $latestVersion, Aktualisierung wird ausgefuehrt." |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    }
                    elseif (-not $alwaysUpdate) {
                        $currentCount++
                        "$($definition.Name): bereits aktuell ($installedVersion)." |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        Write-MaintenanceStepOutcome -Name $definition.Name -Status 'erledigt' -ElapsedSeconds $toolProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                        continue
                    }
                }
                elseif (-not $alwaysUpdate) {
                    $skippedCount++
                    "$($definition.Name): uebersprungen (verfuegbare Version nicht ermittelbar; installiert: $installedVersion)." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Write-MaintenanceStepOutcome -Name $definition.Name -Status 'uebersprungen' -Reason 'Verfuegbare Version nicht ermittelbar.' -ElapsedSeconds $toolProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    continue
                }
                else {
                    "$($definition.Name): verfuegbare Version nicht ermittelbar (installiert: $installedVersion); $($definition.Arguments -join ' ') wird ausgefuehrt, Binaerupdate uebersprungen." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
            }

            $commandArguments = @($definition.Arguments)
            $global:LASTEXITCODE = 0
            $toolOutput = @()
            $pushedLocation = $false

            try {
                if ($workingDirectory -and (Test-Path -LiteralPath $workingDirectory)) {
                    Push-Location -LiteralPath $workingDirectory
                    $pushedLocation = $true
                }
                # Ausgabe einsammeln, damit sie sowohl ins Log geht als auch
                # fuer die Unterscheidung "aktualisiert"/"bereits aktuell"
                # ausgewertet werden kann. Native stderr-Zeilen werden als
                # Text behandelt; bewertet wird der Exit-Code.
                $toolOutput = @(Get-NativeCommandOutput -FilePath $definition.Command -ArgumentList $commandArguments)
            }
            catch {
                $failedTools += $definition.Name
                "$($definition.Name) fehlgeschlagen: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'gescheitert' -Reason $_.Exception.Message -ElapsedSeconds $toolProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                continue
            }
            finally {
                if ($pushedLocation) { Pop-Location }
            }

            $toolOutput | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            $toolExitCode = 0
            if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                $toolExitCode = $LASTEXITCODE
            }

            $toolText = ($toolOutput | ForEach-Object { [string]$_ }) -join "`n"
            $primarySkipped = $false
            $primaryUpdated = $false
            if ($toolExitCode -ne 0) {
                $isNoop = $false
                foreach ($pattern in $noopPatterns) {
                    if (-not [string]::IsNullOrWhiteSpace($pattern) -and $toolText -match $pattern) {
                        $isNoop = $true
                        break
                    }
                }
                if ($isNoop) {
                    $primarySkipped = $true
                    "$($definition.Name): uebersprungen ($noopReason)." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
                else {
                    $failedTools += $definition.Name
                    "$($definition.Name) fehlgeschlagen (Exit-Code $toolExitCode)." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Write-MaintenanceStepOutcome -Name $definition.Name -Status 'gescheitert' -Reason "Exit-Code $toolExitCode." -ElapsedSeconds $toolProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    continue
                }
            }
            else {
                $patterns = @()
                if ($definition.PSObject.Properties.Name -contains 'UpToDatePattern') {
                    $patterns = @($definition.UpToDatePattern)
                }

                $isUpToDate = $false
                foreach ($pattern in $patterns) {
                    if (-not [string]::IsNullOrWhiteSpace($pattern) -and $toolText -match $pattern) {
                        $isUpToDate = $true
                        break
                    }
                }

                if (-not $isUpToDate) {
                    $primaryUpdated = $true
                }
            }

            $binaryUpdated = $false
            if ($null -ne $newerVersionArguments -and $versionUpdateNeeded) {
                "--- $($definition.Name) (Binaerupdate): $commandSource $($newerVersionArguments -join ' ') ---" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $global:LASTEXITCODE = 0
                $binaryOutput = @()
                $binaryPushedLocation = $false
                try {
                    if ($workingDirectory -and (Test-Path -LiteralPath $workingDirectory)) {
                        Push-Location -LiteralPath $workingDirectory
                        $binaryPushedLocation = $true
                    }
                    $binaryOutput = @(Get-NativeCommandOutput -FilePath $definition.Command -ArgumentList $newerVersionArguments)
                }
                catch {
                    $failedTools += $definition.Name
                    "$($definition.Name) Binaerupdate fehlgeschlagen: $($_.Exception.Message)" |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Write-MaintenanceStepOutcome -Name $definition.Name -Status 'gescheitert' -Reason $_.Exception.Message -ElapsedSeconds $toolProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    continue
                }
                finally {
                    if ($binaryPushedLocation) { Pop-Location }
                }

                $binaryOutput | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $binaryExitCode = 0
                if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                    $binaryExitCode = $LASTEXITCODE
                }
                if ($binaryExitCode -ne 0) {
                    $failedTools += $definition.Name
                    "$($definition.Name) Binaerupdate fehlgeschlagen (Exit-Code $binaryExitCode)." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Write-MaintenanceStepOutcome -Name $definition.Name -Status 'gescheitert' -Reason "Binaerupdate Exit-Code $binaryExitCode." -ElapsedSeconds $toolProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    continue
                }
                $binaryUpdated = $true
            }

            if ($primarySkipped -and -not $binaryUpdated) {
                $skippedCount++
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'uebersprungen' -Reason $noopReason -ElapsedSeconds $toolProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                continue
            }

            if ($binaryUpdated -or $primaryUpdated) {
                $updatedCount++
                "$($definition.Name): aktualisiert." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            else {
                $currentCount++
                "$($definition.Name): bereits aktuell." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }

            Write-MaintenanceStepOutcome -Name $definition.Name -Status 'erledigt' -ElapsedSeconds $toolProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }

        if ($abortParts) {
            'CLI-Tools: restliche Werkzeuge wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name 'CLI-Tools aktualisieren' -Status 'abgebrochen' -Reason 'Benutzerabbruch: restliche Werkzeuge uebersprungen.' -LogPath $LogPath
            return
        }

        if (-not $Name -and -not $SkipPester) {
            $pesterProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name 'Pester' -LogPath $LogPath | Out-Null
            $pesterResults = @(Update-PesterModule) + @(Invoke-PesterModuleUpdateInOtherEngine)
            foreach ($pesterResult in $pesterResults) {
                if ($null -eq $pesterResult) { continue }
                $statusText = [string]$pesterResult.Status
                $pinText = ''
                if ($pesterResult.PSObject.Properties['Required']) {
                    # Auch nach einem JSON-Rundlauf (andere Engine) eine reine
                    # Versionsnummer ausgeben, nicht '@{Major=6; ...}'.
                    $pinVersion = Format-MaintenanceVersionText -Value $pesterResult.Required
                    if (-not [string]::IsNullOrWhiteSpace($pinVersion)) {
                        $pinText = 'V' + $pinVersion
                    }
                }
                if ($pinText) {
                    if ($statusText -eq 'bereits aktuell') {
                        $statusText = "bereits aktuell auf $pinText (Projekt-Pin)"
                    }
                    elseif ($statusText -eq 'aktualisiert') {
                        $statusText = "auf $pinText aktualisiert (Projekt-Pin)"
                    }
                    else {
                        $statusText = "$statusText ($pinText, Projekt-Pin)"
                    }
                }
                $detail = if ($pesterResult.Reason) { " - $($pesterResult.Reason)" } else { '' }
                "Pester ($($pesterResult.Engine)): $statusText$detail" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                if ($pesterResult.Status -in 'nicht installiert', 'zurueckgerollt', 'fehlgeschlagen') {
                    $message = "Pester-Aktualisierung ($($pesterResult.Engine)): $($pesterResult.Reason)"
                    Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
                    Write-Warning $message
                }
            }
            Write-MaintenanceStepOutcome -Name 'Pester' -Status 'erledigt' -ElapsedSeconds $pesterProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }

        if (-not $Name -and -not $SkipPSScriptAnalyzer) {
            $analyzerProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name 'PSScriptAnalyzer' -LogPath $LogPath | Out-Null
            $analyzerResults = @(Update-PSScriptAnalyzerModule) + @(Invoke-PSScriptAnalyzerUpdateInOtherEngine)
            foreach ($analyzerResult in $analyzerResults) {
                if ($null -eq $analyzerResult) { continue }
                $statusText = [string]$analyzerResult.Status
                $installedText = ''
                $availableText = ''
                if ($analyzerResult.PSObject.Properties['Installed']) {
                    $installedText = Format-MaintenanceVersionText -Value $analyzerResult.Installed
                }
                if ($analyzerResult.PSObject.Properties['Available']) {
                    $availableText = Format-MaintenanceVersionText -Value $analyzerResult.Available
                }
                switch ($statusText) {
                    'bereits aktuell' {
                        if ($availableText) { $statusText = "bereits aktuell ($availableText)" }
                    }
                    'aktualisiert' {
                        if ($installedText -and $availableText) {
                            $statusText = "$installedText -> $availableText aktualisiert"
                        }
                    }
                }
                $detail = if ($analyzerResult.Reason) { " - $($analyzerResult.Reason)" } else { '' }
                "PSScriptAnalyzer ($($analyzerResult.Engine)): $statusText$detail" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                if ($analyzerResult.Status -in 'zurueckgerollt', 'fehlgeschlagen') {
                    $message = "PSScriptAnalyzer-Aktualisierung ($($analyzerResult.Engine)): $($analyzerResult.Reason)"
                    Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
                    Write-Warning $message
                }
            }
            Write-MaintenanceStepOutcome -Name 'PSScriptAnalyzer' -Status 'erledigt' -ElapsedSeconds $analyzerProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }

        if ($IncludeCompanionTools -and -not $Name -and -not $SkipReaAgents) {
            $reaProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name 'rea-agents' -LogPath $LogPath | Out-Null
            $reaResult = $null
            try {
                $reaResult = Update-ReaAgents -LogPath $LogPath
            }
            catch {
                $failedTools += 'rea-agents'
                $reaResult = [pscustomobject]@{ Status = 'fehlgeschlagen'; Version = ''; Reason = $_.Exception.Message }
                "rea-agents fehlgeschlagen: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            if ($null -ne $reaResult) {
                $reaStatus = [string]$reaResult.Status
                switch ($reaStatus) {
                    'aktualisiert' {
                        $updatedCount++
                        "rea-agents: $($reaResult.Reason)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        Write-MaintenanceStepOutcome -Name 'rea-agents' -Status 'erledigt' -ElapsedSeconds $reaProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    }
                    'bereits aktuell' {
                        $currentCount++
                        "rea-agents: bereits aktuell ($($reaResult.Version))." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        Write-MaintenanceStepOutcome -Name 'rea-agents' -Status 'erledigt' -ElapsedSeconds $reaProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    }
                    'uebersprungen' {
                        $skippedCount++
                        "rea-agents: uebersprungen - $($reaResult.Reason)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        Write-MaintenanceStepOutcome -Name 'rea-agents' -Status 'uebersprungen' -Reason ([string]$reaResult.Reason) -ElapsedSeconds $reaProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    }
                    'abgebrochen' {
                        $skippedCount++
                        Write-MaintenanceStepOutcome -Name 'rea-agents' -Status 'abgebrochen' -Reason 'ShouldProcess/WhatIf' -ElapsedSeconds $reaProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    }
                    default {
                        if ($failedTools -notcontains 'rea-agents') { $failedTools += 'rea-agents' }
                        "rea-agents fehlgeschlagen: $($reaResult.Reason)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        Write-MaintenanceStepOutcome -Name 'rea-agents' -Status 'gescheitert' -Reason ([string]$reaResult.Reason) -ElapsedSeconds $reaProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                    }
                }
            }
        }

        # JDownloader, BleachBit und OCCT gehoeren zum selben Schritt. Sie
        # laufen vor dem Abschlussmarker, damit der Fortschritt und die
        # Zeitmessung den Schritt erst nach allen Werkzeugen beenden. OCCT
        # zaehlt wie die regulaeren CLI-Werkzeuge in der Gesamtsumme mit.
        $occtError = $null
        if ($IncludeCompanionTools) {
            if (-not $SkipJDownloader) { Update-JDownloader -LogPath $LogPath }
            if (-not $SkipBleachBit) { Update-BleachBitWinapp2 -LogPath $LogPath }
            if (-not $SkipStepLifecycle -and -not $SkipOcct) {
                $occtResult = $null
                try {
                    $occtResult = Update-Occt -RestrictedMode:$RestrictedMode -LogPath $LogPath
                }
                catch {
                    $failedTools += 'OCCT'
                    $occtError = $_
                }
                if ($null -ne $occtResult) {
                    switch ([string]$occtResult.Status) {
                        'aktualisiert' { $updatedCount++ }
                        'bereits aktuell' { $currentCount++ }
                        default { $skippedCount++ }
                    }
                }
                else {
                    $skippedCount++
                }
            }
        }

        $summaryLine = "CLI-Tools: $updatedCount aktualisiert, $currentCount bereits aktuell, $skippedCount uebersprungen, $($failedTools.Count) fehlgeschlagen."
        if (-not [string]::IsNullOrWhiteSpace($CountsPath)) {
            $countsPayload = [ordered]@{
                updated = $updatedCount
                current = $currentCount
                skipped = $skippedCount
                failed = @($failedTools)
                counted = $definitions.Count + $(if ($IncludeCompanionTools -and -not $Name -and -not $SkipReaAgents) { 1 } else { 0 })
            } | ConvertTo-Json -Depth 3
            [IO.File]::WriteAllText($CountsPath, $countsPayload, (New-Object Text.UTF8Encoding $false))
        }
        else {
            $summaryLine | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        $countedToolCount = $definitions.Count
        if ($IncludeCompanionTools -and -not $Name -and -not $SkipReaAgents) { $countedToolCount++ }
        if ($IncludeCompanionTools) {
            if (-not $SkipOcct) { $countedToolCount++ }
        }
        $stepStatus = 'erledigt'
        $stepReason = $null
        if ($countedToolCount -gt 0 -and $skippedCount -eq $countedToolCount) {
            $message = 'Keines der konfigurierten CLI-Tools wurde gefunden - Schritt uebersprungen.'
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
            Write-Warning $message
            $stepStatus = 'uebersprungen'
            $stepReason = $message
        }

        if ($null -ne $occtError) {
            throw $occtError
        }

        if ($failedTools.Count -gt 0) {
            $failureParts = @(@($definitions | ForEach-Object { [string]$_.Name }) + @('rea-agents'))
            throw (New-MaintenanceFailureException -Message "CLI-Tool-Aktualisierung fuer folgende Eintraege fehlgeschlagen: $($failedTools -join ', ')" -Part $failureParts -FailedPart $failedTools)
        }

        if (-not $SkipStepLifecycle) {
            Complete-MaintenanceStep -StepId 10 -Name 'CLI-Tools aktualisieren' -Stopwatch $stopwatch -Status $stepStatus -Reason $stepReason -LogPath $LogPath
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'CLI-Tools aktualisieren' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "CLI-Tool-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Error) -Type Error
        throw
    }
    finally {
        [Console]::OutputEncoding = $previousEncoding
        if ($null -eq $previousTerm) {
            Remove-Item -Path Env:\TERM -ErrorAction SilentlyContinue
        }
        else {
            $env:TERM = $previousTerm
        }
    }
}
