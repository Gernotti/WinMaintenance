function Remove-Bloatware {
    <#
    .SYNOPSIS
        Entfernt unerwuenschte Programme, die bei Updates mitinstalliert wurden.

    .DESCRIPTION
        Prueft die in 'Get-BloatwareDefinition' hinterlegten Eintraege
        (standardmaessig NVIDIA App, NVIDIA HD-Audiotreiber, Game Bar, Xbox,
        Xbox-Service, Microsoft Edge fuer Game Bar, Java Auto Updater
        (jusched), JackettService sowie die abgekuendigten Microsoft-Komponenten Microsoft 365
        Companions, Cortana, Teams (classic), Teams Machine-Wide Installer,
        Windows Subsystem for Android, Amazon Appstore, Skype, Xbox Console
        Companion, WordPad und Windows PowerShell 2.0) und entfernt sie,
        sofern sie installiert sind. Der Eintrag 'Teams (classic)' entfernt
        das Appx-Paket 'MicrosoftTeams' und den 'Teams Machine-Wide
        Installer'; die per Benutzer installierte Squirrel-Version von Teams
        classic bleibt bewusst unangetastet, weil dafuer kein dokumentierter,
        sicherer Deinstallationsweg fuer einen erhoehten Wartungslauf
        existiert. Das neue Teams ('MSTeams') bleibt erhalten.

        Vor jeder Deinstallation wird geprueft, ob der Eintrag ueberhaupt
        vorhanden ist. Ein nicht installierter Eintrag wird uebersprungen; das
        ist kein Fehler und fuehrt weder zu einem fehlerindizierenden
        Exit-Code noch zu einem EventLog-Fehler.

        Je Typ: Win32-Programme werden ueber ihren Uninstall-/QuietUninstall-
        Befehl entfernt (MSI mit '/qn /norestart'), Store-Pakete ueber
        'Remove-AppxPackage' (optional fuer alle Benutzer, inklusive
        best-effort Entfernung der Bereitstellung und eines optionalen
        XPD-Inventarschluessels), Dienste werden gestoppt und deaktiviert,
        Autostart-Eintraege aus den Run-/RunOnce-Schluesseln entfernt,
        Windows-Capabilities ueber 'Remove-WindowsCapability' und
        Windows-Optionalfeatures ueber 'Disable-WindowsOptionalFeature'
        deaktiviert.
        Fuer Autostart koennen zusaetzlich Policy-Werte gesetzt werden
        (z. B. EnableJavaUpdate=0 beim Java Auto Updater). Mit
        -SkipAutostart bleiben Autostart-Eintraege unangetastet.

        Am Ende steht im Log eine Bewertungszeile, z. B.:
        'Bloatware: 1 von 7 unerwuenschten Programmen installiert,
        1 deinstalliert.' Werden Dienste oder Autostart-Eintraege deaktiviert
        oder schlagen Eintraege fehl, ergaenzt die Zeile die entsprechenden
        Zaehler.

        Der Schritt laeuft mit erhoehten Rechten (HKLM-Uninstall-Schluessel,
        Dienste). Ist der Aufrufer nicht erhoeht, wird der Ablauf per UAC in
        einem erhoehten Kindprozess ausgefuehrt. Der Watchdog ist im
        Wartungsskript bewusst deaktiviert, damit laufende Deinstallationen
        nicht gewaltsam abgebrochen werden.

        Weitere Programme werden ausschliesslich in
        'Get-BloatwareDefinition' ergaenzt (ein Eintrag pro Programm).

    .PARAMETER Name
        Optional: nur die genannten Eintraege entfernen, z. B.
        -Name 'NVIDIA App'. Ohne Angabe werden alle definierten Eintraege
        geprueft.

    .PARAMETER ExcludeName
        Optional: diese Eintraege von der Bearbeitung ausnehmen. Entspricht
        den einzeln abgewaehlten Programmen der Detaileinstellungen.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei
        verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute Erhoehung im Kindprozess.

    .PARAMETER SkipAutostart
        Deaktiviert keine Autostart-Eintraege (Typ 'Autostart', z. B. Java
        Auto Updater und JackettService). Einzelne Autostart-Eintraege lassen
        sich ueber -ExcludeName abwaehlen; die TUI-Unterpunkte werden darueber
        gesteuert.

    .EXAMPLE
        Remove-Bloatware

    .EXAMPLE
        Remove-Bloatware -Name 'Game Bar' -Verbose

    .EXAMPLE
        Remove-Bloatware -SkipAutostart

    .EXAMPLE
        Remove-Bloatware -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [string[]]$Name,

        [string[]]$ExcludeName,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation,

        [switch]$SkipAutostart
    )

    $definitions = @(Get-BloatwareDefinition)

    if ($Name) {
        $unknownNames = @($Name | Where-Object { $definitions.Name -notcontains $_ })
        if ($unknownNames.Count -gt 0) {
            $validNames = ($definitions.Name) -join ', '
            throw "Unbekannte Bloatware-Namen: $($unknownNames -join ', '). Gueltig sind: $validNames."
        }

        $definitions = @($definitions | Where-Object { $Name -contains $_.Name })
    }

    if ($ExcludeName) {
        $unknownExcluded = @($ExcludeName | Where-Object { (Get-BloatwareDefinition).Name -notcontains $_ })
        if ($unknownExcluded.Count -gt 0) {
            $validNames = ((Get-BloatwareDefinition).Name) -join ', '
            throw "Unbekannte Bloatware-Namen: $($unknownExcluded -join ', '). Gueltig sind: $validNames."
        }
        $definitions = @($definitions | Where-Object { $ExcludeName -notcontains $_.Name })
    }

    if ($SkipAutostart) {
        $definitions = @($definitions | Where-Object { $_.Type -ne 'Autostart' })
    }

    if ($definitions.Count -eq 0) {
        Write-MaintenanceLogSection -Name 'Bloatware deinstallieren' -LogPath $LogPath | Out-Null
        $skipMessage = 'Keine Bloatware-Eintraege ausgewaehlt - Schritt uebersprungen.'
        $skipMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'Bloatware deinstallieren' -Status 'uebersprungen' -Reason $skipMessage -LogPath $LogPath
        return
    }

    if (-not $PSCmdlet.ShouldProcess('Bloatware', 'definierte unerwuenschte Programme und Autostart-Eintraege entfernen/deaktivieren')) {
        Write-MaintenanceLogSection -Name 'Bloatware deinstallieren' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'Bloatware deinstallieren' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and -not (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        # HKLM-Uninstall-Schluessel und Dienste erfordern Adminrechte.
        $stagingDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_Bloatware_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $stagingDirectory -Force | Out-Null
        $childScript = Join-Path $stagingDirectory 'remove-bloatware.ps1'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path

        $childParameters = @{
            SkipElevation = $true
            LogPath = $LogPath
        }
        if ($Name) {
            $childParameters.Name = @($Name)
        }
        if ($ExcludeName) {
            $childParameters.ExcludeName = @($ExcludeName)
        }
        if ($SkipAutostart) {
            $childParameters.SkipAutostart = $true
        }

        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -CommandName 'Remove-Bloatware' -Parameters $childParameters -LogPath $LogPath
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        try {
            $logOffsetBefore = 0
            if (Test-Path -LiteralPath $LogPath) {
                $logOffsetBefore = [IO.File]::ReadAllText($LogPath).Length
            }

            $powerShellPath = (Get-CurrentPowerShellExecutable).Path

            $exitCode = Invoke-ElevatedCommand -FilePath $powerShellPath `
                -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $childScript) `
                -LogFile $LogPath -WorkingDirectory $env:USERPROFILE

            if ($exitCode -ne 0) {
                $appendedText = (Read-SteamLogDelta -Path $LogPath -Offset $logOffsetBefore).Text
                throw (New-MaintenanceContextFailureException -FunctionName 'Bloatware-Entfernung' -ExitCode $exitCode -Text $appendedText)
            }
        }
        finally {
            Remove-Item -LiteralPath $stagingDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -StepId 5 -Name 'Bloatware deinstallieren'
        Write-MaintenanceLogSection -Name 'Bloatware deinstallieren' -LogPath $LogPath | Out-Null

        if ($SkipAutostart) {
            'Autostart-Eintraege werden nicht deaktiviert (Unteroption aus).' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        $totalCount = $definitions.Count
        $installedCount = 0
        $uninstalledCount = 0
        $disabledServiceCount = 0
        $disabledAutostartCount = 0
        $skippedCount = 0
        $failedNames = @()

        $inventoryCache = [pscustomobject]@{
            Capabilities = $null
            OptionalFeatures = $null
            OptionalFeatureStates = $null
            CbsPackages = $null
        }

        foreach ($definition in $definitions) {
            if (Test-MaintenanceAbortRequested) {
                'Bloatware: restliche Programme wegen Benutzerabbruch uebersprungen.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                break
            }

            # Jeder Eintrag ist ein eigener Unterpunkt: Start- und
            # Abschlussmarker liefern die Reihenfolge fuer 'Unterpunkt i/n'
            # im zweiten Fortschrittsbalken.
            $definitionStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name $definition.Name -LogPath $LogPath | Out-Null

            try {
                $installations = @(Get-BloatwareInstallation -Definition $definition -InventoryCache $inventoryCache)
            }
            catch {
                $definitionStopwatch.Stop()
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'gescheitert' `
                    -ElapsedSeconds $definitionStopwatch.Elapsed.TotalSeconds -Reason $_.Exception.Message -LogPath $LogPath
                $failedNames += $definition.Name
                "$($definition.Name): Pruefung fehlgeschlagen - $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            if ($installations.Count -eq 0) {
                $skippedCount++
                $definitionStopwatch.Stop()
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'uebersprungen' `
                    -ElapsedSeconds $definitionStopwatch.Elapsed.TotalSeconds -LogPath $LogPath
                "$($definition.Name): nicht installiert - uebersprungen." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            $installedCount++
            $definitionFailed = $false
            $definitionFailureReason = $null
            $hadServiceAction = $false
            $hadAutostartAction = $false
            $hadRemovalAction = $false

            foreach ($installation in $installations) {
                "--- $($definition.Name): $($installation.DisplayName) ($($installation.Type)) ---" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

                try {
                    $result = Uninstall-BloatwareInstallation -Installation $installation
                    "$($definition.Name): $($result.Message)" |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

                    # Zaehlung nach bearbeiteter Installationsart, nicht nach
                    # Definitionstyp: JackettService ist als Autostart
                    # definiert, wird aber als Windows-Dienst deaktiviert.
                    if ($installation.Type -eq 'Service') {
                        $hadServiceAction = $true
                    }
                    elseif ($installation.Type -eq 'Autostart') {
                        $hadAutostartAction = $true
                    }
                    else {
                        $hadRemovalAction = $true
                    }

                    # Das Sammelinventar kennt die gerade entfernte
                    # Capability bzw. das Feature nicht mehr.
                    if ($installation.Type -eq 'Capability' -and
                        $null -ne $inventoryCache.Capabilities -and
                        $inventoryCache.Capabilities -is [System.Collections.IDictionary]) {
                        $null = $inventoryCache.Capabilities.Remove([string]$installation.CapabilityName)
                    }
                    elseif ($installation.Type -eq 'OptionalFeature' -and
                        $null -ne $inventoryCache.OptionalFeatures -and
                        $inventoryCache.OptionalFeatures -is [System.Collections.IDictionary]) {
                        $null = $inventoryCache.OptionalFeatures.Remove([string]$installation.FeatureName)
                    }
                }
                catch {
                    $definitionFailed = $true
                    $definitionFailureReason = $_.Exception.Message
                    "$($definition.Name) ($($installation.DisplayName)): fehlgeschlagen - $($_.Exception.Message)" |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
            }

            $definitionStopwatch.Stop()
            if ($definitionFailed) {
                $failedNames += $definition.Name
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'gescheitert' `
                    -ElapsedSeconds $definitionStopwatch.Elapsed.TotalSeconds -Reason $definitionFailureReason -LogPath $LogPath
            }
            else {
                Write-MaintenanceStepOutcome -Name $definition.Name -Status 'erledigt' `
                    -ElapsedSeconds $definitionStopwatch.Elapsed.TotalSeconds -LogPath $LogPath
                if ($hadServiceAction) {
                    $disabledServiceCount++
                }
                if ($hadAutostartAction) {
                    $disabledAutostartCount++
                }
                if ($hadRemovalAction) {
                    $uninstalledCount++
                }
            }
        }

        $summary = "Bloatware: $installedCount von $totalCount unerwuenschten Programmen installiert, $uninstalledCount deinstalliert."
        if ($disabledServiceCount -gt 0) {
            if ($disabledServiceCount -eq 1) {
                $summary += ' 1 Dienst wurde deaktiviert.'
            }
            else {
                $summary += " $disabledServiceCount Dienste wurden deaktiviert."
            }
        }
        if ($disabledAutostartCount -gt 0) {
            if ($disabledAutostartCount -eq 1) {
                $summary += ' 1 Autostart-Eintrag wurde deaktiviert.'
            }
            else {
                $summary += " $disabledAutostartCount Autostart-Eintraege wurden deaktiviert."
            }
        }
        if ($failedNames.Count -gt 0) {
            $summary += " $($failedNames.Count) fehlgeschlagen."
        }

        $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $stepStatus = 'erledigt'
        $stepReason = $null
        if ($installedCount -eq 0) {
            # Nichts zu tun ist der Normalfall, kein Fehler und keine Warnung.
            $message = 'Keines der konfigurierten unerwuenschten Programme war installiert.'
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 5 -Kind Info) -Type Information
            $stepReason = $message
        }

        if ($failedNames.Count -gt 0) {
            throw (New-MaintenanceFailureException -Message "Bloatware-Entfernung fuer folgende Eintraege fehlgeschlagen: $($failedNames -join ', ')" -Part @($definitions.Name) -FailedPart $failedNames)
        }

        Complete-MaintenanceStep -StepId 5 -Name 'Bloatware deinstallieren' -Stopwatch $stopwatch -Status $stepStatus -Reason $stepReason -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Bloatware deinstallieren' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Bloatware-Entfernung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 5 -Kind Error) -Type Error
        throw
    }
}
