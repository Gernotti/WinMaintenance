function Update-StoreExternalApplication {
    <#
    .SYNOPSIS
        Aktualisiert Store-fremde Anwendungen aus einem Plan ueber winget.

    .DESCRIPTION
        Liest die Anwendungsnamen aus dem Plan, den Get-StoreExternalApplicationPlan
        im Benutzerkontext erzeugt hat. Fuer bekannte Anwendungen wird das
        winget-Paket aus der Quelle winget (nicht msstore) aktualisiert.

        Der Lauf erfolgt nur im bereits erhoehten Hauptprozess. Ist der Prozess
        nicht erhoeht, wird mit Warnung des Schritts 20 uebersprungen; es wird bewusst
        keine UAC-Abfrage ausgeloest.

        Der bestehende Installationsort bleibt erhalten:
        - Aktualisiert wird nur, wenn der Uninstall-Eintrag genau einen
          Installationsort unterhalb von Program Files bzw. Program Files (x86)
          hat. Alles andere wird uebersprungen (Warnung des Schritts 20).
        - Nach dem Update wird der Installationsort erneut geprueft. Hat er sich
          geaendert, wird das mit Warnung des Schritts 20 gemeldet.

        Fehler veraendern den Exit-Code des Store-Schritts nicht; sie werden
        als Warnung des Schritts 20 protokolliert.

    .PARAMETER PlanPath
        Plan-Datei aus Get-StoreExternalApplicationPlan.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Tageslogdatei verwendet.

    .EXAMPLE
        Update-StoreExternalApplication -PlanPath "$env:TEMP\plan.txt"

    .EXAMPLE
        Update-StoreExternalApplication -PlanPath "$env:TEMP\plan.txt" -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$PlanPath,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepName = 'Store-fremde Anwendungen'
    $knownPackages = @{
        'KeePassXC' = 'KeePassXCTeam.KeePassXC'
    }
    $wingetNoUpdateExitCode = -1978335189

    if (-not $PSCmdlet.ShouldProcess('Store-fremde Anwendungen', 'ueber winget aktualisieren (Installationsort bleibt erhalten)')) {
        return
    }

    function Write-ExternalWarning {
        param([string]$Message)
        $Message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message $Message -EventID (Get-MaintenanceStepEventId -StepId 20 -Kind Warning) -Type Warning
        Write-Warning $Message
    }

    try {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

        if (-not ($script:MaintenanceForceCurrentContext -or (Test-IsElevated))) {
            Write-ExternalWarning 'Store-fremde Anwendungen uebersprungen: Der Lauf ist nicht erhoeht. Es wird bewusst keine UAC-Abfrage gestellt.'
            Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason 'Lauf ist nicht erhoeht.' -LogPath $LogPath
            return
        }

        if (-not (Test-Path -LiteralPath $PlanPath)) {
            Write-ExternalWarning 'Store-fremde Anwendungen uebersprungen: kein Plan vorhanden (Store-Suche fehlgeschlagen oder nicht ausgefuehrt).'
            Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason 'Kein Plan vorhanden.' -LogPath $LogPath
            return
        }

        $externalNames = @([IO.File]::ReadAllLines($PlanPath) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($externalNames.Count -eq 0) {
            'Keine Store-fremden Anwendungen mit Update gemeldet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name $stepName -Status 'erledigt' -Reason 'Keine Store-fremden Anwendungen mit Update gemeldet.' -LogPath $LogPath
            return
        }

        $wingetCommand = Get-WingetCommand
        if (-not $wingetCommand) {
            Write-ExternalWarning 'winget nicht gefunden - Store-fremde Anwendungen muessen manuell aktualisiert werden.'
            Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason 'winget nicht gefunden.' -LogPath $LogPath
            return
        }

        $updatedCount = 0
        $checkedCount = 0
        foreach ($name in $externalNames) {
            $checkedCount++
            try {
                if (-not $knownPackages.ContainsKey($name)) {
                    Write-ExternalWarning "Keine winget-Zuordnung fuer '$name' - bitte manuell aktualisieren."
                    continue
                }

                $entries = @(Get-InstalledApplicationEntry -DisplayName $name -LogPath $LogPath)
                if ($entries.Count -ne 1) {
                    Write-ExternalWarning "'$name': Registrierung nicht eindeutig ($($entries.Count) Eintraege) - uebersprungen."
                    continue
                }
                $before = $entries[0]

                if (-not (Test-IsUnderProgramFilesRoot -Path $before.InstallLocation)) {
                    Write-ExternalWarning "'$name' liegt unter '$($before.InstallLocation)' und nicht unter Program Files - uebersprungen, damit der Installationsort erhalten bleibt."
                    continue
                }

                $packageId = $knownPackages[$name]
                $wingetArguments = @(
                    'upgrade', '--id', $packageId, '--exact', '--source', 'winget',
                    '--silent', '--disable-interactivity',
                    '--accept-package-agreements', '--accept-source-agreements'
                )
                "--- winget upgrade $packageId (Installationsort: $($before.InstallLocation)) ---" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

                # Native Fehlerausgabe darf unter Windows PowerShell 5.1 nicht als Abbruch wirken.
                $previousErrorActionPreference = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                try {
                    & $wingetCommand @wingetArguments *>&1 | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    $exitCode = $LASTEXITCODE
                }
                finally {
                    $ErrorActionPreference = $previousErrorActionPreference
                }

                if ($exitCode -eq $wingetNoUpdateExitCode) {
                    "'$name': winget meldet kein neueres Paket (Exit-Code $exitCode)." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    continue
                }
                if ($exitCode -ne 0) {
                    Write-ExternalWarning "winget upgrade $packageId mit Exit-Code $exitCode fehlgeschlagen - '$name' manuell aktualisieren."
                    continue
                }

                $after = @(Get-InstalledApplicationEntry -DisplayName $name -LogPath $LogPath)
                if ($after.Count -ne 1) {
                    Write-ExternalWarning "'$name': nach dem Update ist die Registrierung nicht eindeutig - bitte pruefen."
                    continue
                }
                if ($after[0].InstallLocation -ne $before.InstallLocation) {
                    Write-ExternalWarning "'$name': Installationsort hat sich von '$($before.InstallLocation)' auf '$($after[0].InstallLocation)' geaendert - bitte pruefen."
                    continue
                }
                if ($after[0].DisplayVersion -eq $before.DisplayVersion) {
                    Write-ExternalWarning "'$name': keine Versionsaenderung nachgewiesen ($($before.DisplayVersion)) - bitte pruefen."
                    continue
                }

                "'$name': $($before.DisplayVersion) -> $($after[0].DisplayVersion) aktualisiert; Installationsort unveraendert ($($after[0].InstallLocation))." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $updatedCount++
            }
            catch {
                Write-ExternalWarning "'$name': Aktualisierung fehlgeschlagen - $($_.Exception.Message)"
            }
        }

        Write-MaintenanceStepOutcome -Name $stepName -Status 'erledigt' `
            -Reason "$checkedCount Anwendung(en) geprueft, $updatedCount aktualisiert." -LogPath $LogPath
    }
    catch {
        Write-ExternalWarning "Store-fremde Anwendungen nicht pruefbar: $($_.Exception.Message)"
    }
}
