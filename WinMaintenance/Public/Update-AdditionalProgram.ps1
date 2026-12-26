function Update-AdditionalProgram {
    <#
    .SYNOPSIS
        Aktualisiert ausgewaehlte Zusatzprogramme ueber ihre stabilen
        Hersteller- und Paketwege.

    .DESCRIPTION
        Fasst die Zusatzprogramme aus dem Programm-Inventar zusammen:
        - die winget-Liste aus 'Get-WingetUpdateDefinition' (Auswahl
          Entscheidung WAHR, sofern ein stabiler winget-Weg vorliegt),
        - LibreOffice samt Help Packs der installierten Sprachen ueber die
          offiziellen MSI-Installer (nur innerhalb der vorhandenen
          Release-Linie).

        Der Schritt laeuft im erhoehten Hauptprozess. Ist der Prozess nicht
        erhoeht, wird er mit Warnung uebersprungen; es wird bewusst keine
        UAC-Abfrage ausgeloest.

        Je Programm gilt:
        - Laeuft ein bekannter Prozess des Programms, wird das Update mit
          Warnung uebersprungen (keine laufenden Programme werden beendet).
        - Ist das Programm nicht installiert, wird es ohne Update und ohne
          Warnung uebersprungen.
        - 'winget upgrade --id <ID> --exact --source winget --silent
          --disable-interactivity --accept-package-agreements
          --accept-source-agreements' aktualisiert das Programm.
        - Exit-Code 0 sowie 3010/1641 (Neustart erforderlich/eingeleitet)
          gelten als Erfolg; -1978335189 bedeutet 'kein neueres Paket'.
        - Andere Exit-Codes und unerwartete Fehler werden je Programm als
          Warnung protokolliert; der Schritt laeuft weiter und schliesst am
          Ende als 'erledigt' ab.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .PARAMETER ExcludeId
        Stabile Programm-Ids aus Get-AdditionalProgramCatalog, die nicht
        aktualisiert werden. 'libreoffice' schliesst die MSI-Updates aus,
        'winget:<ID>' das jeweilige winget-Paket.

    .EXAMPLE
        Update-AdditionalProgram

    .EXAMPLE
        Update-AdditionalProgram -ExcludeId 'libreoffice', 'winget:7zip.7zip'

    .EXAMPLE
        Update-AdditionalProgram -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogPath = $script:MaintenanceLogFile,

        [string[]]$ExcludeId = @()
    )

    $stepId = 3
    $stepName = 'Zusatzprogramme aktualisieren'
    $wingetNoUpdateExitCode = -1978335189
    $wingetNoInstalledExitCode = -1978335212
    $excludedIds = @{}
    foreach ($excludeEntry in @($ExcludeId)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$excludeEntry)) {
            $excludedIds[([string]$excludeEntry).ToLowerInvariant()] = $true
        }
    }
    $selectedDefinitions = @(Get-WingetUpdateDefinition | Where-Object {
            -not $excludedIds.ContainsKey(("winget:$([string]$_.WingetId)").ToLowerInvariant())
        })
    $wingetSelected = ($selectedDefinitions.Count -gt 0)
    $libreOfficeSelected = -not $excludedIds.ContainsKey('libreoffice')

    if (-not $PSCmdlet.ShouldProcess('Zusatzprogramme', 'ueber die jeweiligen Paket- und Herstellerwege aktualisieren')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $wingetSelected -and -not $libreOfficeSelected) {
        $message = 'Zusatzprogramme uebersprungen: Alle Programme sind in den Detaileinstellungen abgewaehlt.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        $message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Skipped) -Type Warning
        Write-Warning $message
        return
    }

    if (-not ($script:MaintenanceForceCurrentContext -or (Test-IsElevated))) {
        $message = 'Zusatzprogramme uebersprungen: Der Lauf ist nicht erhoeht. Es wird bewusst keine UAC-Abfrage gestellt.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        $message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Skipped) -Type Warning
        Write-Warning $message
        return
    }

    $definitions = @($selectedDefinitions)
    $wingetCommand = ''
    $wingetMissing = $false
    if ($wingetSelected) {
        $wingetCommand = Get-WingetCommand
        $wingetMissing = -not [bool]$wingetCommand
        if ($wingetMissing) { $definitions = @() }
    }

    function Write-WingetWarning {
        param([string]$Message)
        $Message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message $Message -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Warning) -Type Warning
        Write-Warning $Message
    }

    $stopwatch = $null
    try {
        $stopwatch = Start-MaintenanceStep -StepId $stepId -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

        $checkedCount = 0
        $updatedCount = 0
        $currentCount = 0
        $skippedCount = 0
        $failedCount = 0

        foreach ($definition in $definitions) {
            $checkedCount++
            $name = [string]$definition.Name
            $packageId = [string]$definition.WingetId
            "--- $name ($packageId) ---" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            try {
                $runningNames = @()
                if ($null -ne $definition.PSObject.Properties['ProcessNames'] -and $null -ne $definition.ProcessNames) {
                    $runningNames = @(Get-Process -Name @($definition.ProcessNames) -ErrorAction SilentlyContinue |
                            ForEach-Object { [string]$_.ProcessName } |
                            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                            Select-Object -Unique)
                }
                if ($runningNames.Count -gt 0) {
                    $skipMessage = "$name`: laeuft ($($runningNames -join ', ')) - Update uebersprungen, Programm nicht beendet."
                    Write-WingetWarning $skipMessage
                    $skippedCount++
                    continue
                }

                $before = Get-WingetInstalledVersion -WingetCommand $wingetCommand -PackageId $packageId
                if (-not $before.Installed) {
                    if ($before.ExitCode -eq $wingetNoInstalledExitCode) {
                        "$name`: nicht installiert - uebersprungen." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        $skippedCount++
                    }
                    else {
                        $statusMessage = if ([string]::IsNullOrWhiteSpace($before.Error)) {
                            "$name`: Installationsstatus nicht ermittelbar (Exit-Code $($before.ExitCode)) - uebersprungen."
                        }
                        else {
                            "$name`: Installationsstatus nicht ermittelbar ($($before.Error)) - uebersprungen."
                        }
                        Write-WingetWarning $statusMessage
                        $failedCount++
                    }
                    continue
                }

                $wingetArguments = @(
                    'upgrade', '--id', $packageId, '--exact', '--source', 'winget',
                    '--silent', '--disable-interactivity',
                    '--accept-package-agreements', '--accept-source-agreements'
                )
                Write-NativeCommandOutput -FilePath $wingetCommand -LogPath $LogPath -OutputEncoding ([Text.Encoding]::UTF8) -ArgumentList $wingetArguments | Out-Null
                $exitCode = 0
                if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                    $exitCode = [int]$LASTEXITCODE
                }

                if ($exitCode -eq $wingetNoUpdateExitCode) {
                    "$name`: bereits aktuell (winget meldet kein neueres Paket, Exit-Code $exitCode)." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    $currentCount++
                    continue
                }

                if ($exitCode -eq 0 -or $exitCode -eq 3010 -or $exitCode -eq 1641) {
                    $updatedCount++
                    $rebootHint = if ($exitCode -eq 3010 -or $exitCode -eq 1641) {
                        " Neustart erforderlich (Exit-Code $exitCode)."
                    }
                    else {
                        ''
                    }
                    $beforeText = if (-not [string]::IsNullOrWhiteSpace($before.Version)) {
                        " (vorher $($before.Version))"
                    }
                    else {
                        ''
                    }
                    "$name`: aktualisiert$beforeText.$rebootHint" |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

                    $after = Get-WingetInstalledVersion -WingetCommand $wingetCommand -PackageId $packageId
                    if ($after.Installed -and -not [string]::IsNullOrWhiteSpace($before.Version) -and -not [string]::IsNullOrWhiteSpace($after.Version) -and $after.Version -eq $before.Version) {
                        Write-WingetWarning "$name`: keine Versionsaenderung nachgewiesen ($($before.Version)) - bitte pruefen."
                    }
                    continue
                }

                Write-WingetWarning "$name`: winget upgrade $packageId mit Exit-Code $exitCode fehlgeschlagen - bitte manuell pruefen."
                $failedCount++
            }
            catch {
                Write-WingetWarning "$name`: Aktualisierung fehlgeschlagen - $($_.Exception.Message)"
                $failedCount++
            }
        }

        $reasonParts = @()
        if (-not $wingetSelected) {
            'Zusatzprogramme (winget): in den Detaileinstellungen abgewaehlt.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $reasonParts += 'winget: abgewaehlt'
        }
        elseif ($wingetMissing) {
            Write-WingetWarning 'winget nicht gefunden - winget-Programme uebersprungen.'
            $reasonParts += 'winget nicht gefunden'
        }
        else {
            $reason = "$checkedCount Programme geprueft, $updatedCount aktualisiert, $currentCount aktuell, $skippedCount uebersprungen, $failedCount fehlgeschlagen."
            "Zusatzprogramme (winget): $reason" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $reasonParts += "winget: $reason"
        }
        if (-not $libreOfficeSelected) {
            'LibreOffice: in den Detaileinstellungen abgewaehlt.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $reasonParts += 'LibreOffice: abgewaehlt'
        }
        else {
            try {
                $libreOfficeResult = Update-LibreOffice -LogPath $LogPath
                if ($null -ne $libreOfficeResult) {
                    $reasonParts += "LibreOffice: $($libreOfficeResult.Status) ($($libreOfficeResult.Reason))"
                }
            }
            catch {
                Write-WingetWarning "LibreOffice-Aktualisierung fehlgeschlagen - $($_.Exception.Message)"
                $reasonParts += 'LibreOffice: fehlgeschlagen'
            }
        }
        $reason = $reasonParts -join ' | '
        Complete-MaintenanceStep -StepId $stepId -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath -Status 'erledigt' -Reason $reason
    }
    catch {
        Write-MaintenanceEvent -Message "Zusatzprogramme Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Error) -Type Error
        if ($null -ne $stopwatch) {
            Complete-MaintenanceStep -StepId $stepId -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath -Status 'gescheitert' -Reason $_.Exception.Message
        }
        throw
    }
}
