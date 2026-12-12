function Update-VirtualBox {
    <#
    .SYNOPSIS
        Aktualisiert Oracle VirtualBox und das zugehoerige Extension Pack.

    .DESCRIPTION
        Prueft die installierte VirtualBox-Version (Registrierung), vergleicht
        sie mit der aktuellen Version von der Oracle-Distribution
        (LATEST.TXT) und aktualisiert die Basisinstallation bei Bedarf ueber
        'winget upgrade --id Oracle.VirtualBox'.

        Anschliessend wird das Extension Pack auf dieselbe Version gebracht:
        Download von der Oracle-Distribution, Pruefung der SHA256-Pruefsumme
        gegen die dortige SHA256SUMS und Installation ueber
        'VBoxManage extpack install --replace'. Die Lizenz wird automatisch
        akzeptiert, indem der von VBoxManage ausgegebene SHA256-Digest
        uebergeben wird.

        Laeuft eine virtuelle Maschine, wird der Schritt mit einer Warnung
        uebersprungen: Ein Update der Basisinstallation waehrend des Betriebs
        ist nicht moeglich.

        Kann VBoxManage nicht arbeiten (z. B. wenn der Dienst VBoxSDS
        deaktiviert ist), wird der Dienst fuer die Dauer des Schritts nutzbar
        gemacht: Ist VBoxSDS deaktiviert, stellt der Schritt ihn auf
        'Manuell', startet ihn und stellt ihn am Ende wieder auf
        'Deaktiviert' zurueck. Ein bereits laufender Dienst bleibt
        unangetastet. Bleibt VBoxManage trotzdem wirkungslos, wird nur die
        Basisinstallation aktualisiert und das Extension Pack mit einer
        Warnung uebersprungen.

        Die Installation erfolgt im Maschinenkontext und benoetigt
        Administratorrechte. Laeuft der Aufrufer nicht erhoeht, wird der
        gesamte Ablauf ueber 'Invoke-ElevatedCommand' in einem erhoehten
        Prozess ausgefuehrt (eine UAC-Abfrage).

        Das Log enthaelt eine Abschlusszeile, zum Beispiel
        'VirtualBox 7.2.22 -> 7.2.24 (winget), Extension Pack 7.2.24
        installiert.' oder
        'VirtualBox bereits aktuell (7.2.22), Extension Pack 7.2.22 ist
        aktuell.'

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei
        verwendet.

    .PARAMETER SkipExtensionPack
        Aktualisiert nur die Basisinstallation und laesst das Extension Pack
        unveraendert.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute Erhoehung im Kindprozess.

    .EXAMPLE
        Update-VirtualBox

    .EXAMPLE
        Update-VirtualBox -SkipExtensionPack

    .EXAMPLE
        Update-VirtualBox -WhatIf

    .NOTES
        Fehler werden mit der Fehler-EventID des Schritts 12 protokolliert; uebersprungene Anteile
        (kein VirtualBox, kein winget, laufende VM, Extension Pack nicht
        ermittelbar) als Warnung.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipExtensionPack,

        [switch]$SkipElevation
    )

    $stepName = 'VirtualBox-Update'

    $installation = Get-VirtualBoxInstallation
    if ($null -eq $installation) {
        $message = 'VirtualBox ist nicht installiert - Schritt uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'VirtualBox: nicht installiert.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    $wingetCommand = Get-WingetCommand
    if (-not $wingetCommand) {
        $message = 'winget nicht gefunden - VirtualBox-Update uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'VirtualBox: 0 aktualisiert (winget fehlt).' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('Oracle VirtualBox', 'aktualisieren (inklusive Extension Pack)')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and -not (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        # Gesamten Ablauf erhoeht ausfuehren (eine UAC-Abfrage fuer winget und
        # die Extension-Pack-Installation).
        $tempDirectory = Join-Path $env:TEMP ('WinMaintenance_VirtualBox_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'update-virtualbox.ps1'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path

        $childParameters = @{
            SkipElevation = $true
            LogPath = $LogPath
        }
        if ($SkipExtensionPack) {
            $childParameters.SkipExtensionPack = $true
        }

        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -CommandName 'Update-VirtualBox' -Parameters $childParameters -LogPath $LogPath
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
                throw (New-MaintenanceContextFailureException -FunctionName 'VirtualBox-Aktualisierung' -ExitCode $exitCode -Text $appendedText)
            }
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    $serviceState = $null
    $baseProgressWatch = $null
    $extProgressWatch = $null
    try {
        $currentPart = 'Basisinstallation'
        $stopwatch = Start-MaintenanceStep -StepId 13 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        $baseProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'VirtualBox: Basisinstallation' -LogPath $LogPath | Out-Null

        # VBoxManage (Pruefung laufender Maschinen, Extension Pack) braucht den
        # Dienst VBoxSDS. Ist er deaktiviert, wird er fuer die Dauer des
        # Schritts nutzbar gemacht und am Ende wieder zurueckgestellt.
        $serviceState = Start-VirtualBoxService -LogPath $LogPath

        # Nach dem Start des Dienstes braucht VBoxManage vereinzelt einen
        # zweiten Anlauf; bei einem eigens gestarteten Dienst etwas geduldiger.
        $queryRetryCount = 2
        $queryRetryDelaySeconds = 1
        if ($null -ne $serviceState -and $serviceState.Started) {
            $queryRetryCount = 3
            $queryRetryDelaySeconds = 2
        }

        $installedVersion = $installation.Version
        "Installiert: VirtualBox $installedVersion in $($installation.InstallDir)" |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $latestVersion = Get-VirtualBoxLatestVersion
        if ($null -ne $latestVersion) {
            "Verfuegbar: VirtualBox $latestVersion (Oracle-Distribution)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            'Aktuelle Version nicht ermittelbar - winget entscheidet ueber das Update.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        $runningMachines = Get-VirtualBoxRunningMachine -VBoxManagePath $installation.VBoxManagePath -LogPath $LogPath -RetryCount $queryRetryCount -RetryDelaySeconds $queryRetryDelaySeconds
        if ($null -eq $runningMachines) {
            'Laufende Maschinen nicht ermittelbar (VBoxManage antwortet nicht) - Update wird versucht.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        elseif (@($runningMachines).Count -gt 0) {
            $reason = "Laufende virtuelle Maschinen: $($runningMachines -join ', '). Update wird nicht erzwungen."
            $reason | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name 'VirtualBox: Basisinstallation' -Status 'uebersprungen' -Reason $reason -ElapsedSeconds $baseProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message "$stepName uebersprungen: $reason" -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
            Write-Warning "$stepName uebersprungen: $reason"
            Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $reason -LogPath $LogPath
            return
        }

        $updated = $false
        $rebootRequired = $false

        if ($null -ne $latestVersion -and $installedVersion -eq $latestVersion) {
            "VirtualBox ist bereits aktuell ($installedVersion) - winget wird nicht aufgerufen." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            '--- winget upgrade --id Oracle.VirtualBox ---' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $global:LASTEXITCODE = 0

            try {
                Write-NativeCommandOutput -FilePath $wingetCommand -LogPath $LogPath -ArgumentList @(
                    'upgrade', '--id', 'Oracle.VirtualBox', '--silent', '--disable-interactivity',
                    '--accept-package-agreements', '--accept-source-agreements'
                )
            }
            catch {
                throw "winget-Aufruf fehlgeschlagen: $($_.Exception.Message)"
            }

            $wingetExitCode = 0
            if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                $wingetExitCode = $LASTEXITCODE
            }

            if ($wingetExitCode -eq 0) {
                $updated = $true
            }
            elseif ($wingetExitCode -eq 3010 -or $wingetExitCode -eq 1641) {
                $updated = $true
                $rebootRequired = $true
            }
            elseif ($wingetExitCode -eq -1978335189) {
                # 0x8A15002B: kein anwendbares Update (kein Fehler).
                'winget meldet kein anwendbares Update.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            else {
                throw "winget upgrade meldet Exit-Code $wingetExitCode."
            }
        }

        Write-MaintenanceStepOutcome -Name 'VirtualBox: Basisinstallation' -Status 'erledigt' -ElapsedSeconds $baseProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null

        $afterInstallation = Get-VirtualBoxInstallation
        $targetVersion = $null
        if ($null -ne $afterInstallation -and -not [string]::IsNullOrWhiteSpace($afterInstallation.Version)) {
            $targetVersion = $afterInstallation.Version
        }
        elseif ($null -ne $latestVersion) {
            $targetVersion = $latestVersion
        }
        elseif (-not [string]::IsNullOrWhiteSpace($installedVersion)) {
            $targetVersion = $installedVersion
        }

        if ($rebootRequired) {
            'VirtualBox-Installation meldet: Neustart erforderlich.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if (-not $SkipExtensionPack -and (Test-MaintenanceAbortRequested)) {
            'VirtualBox: Extension Pack wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name 'VirtualBox: Extension Pack' -Status 'abgebrochen' -Reason 'Benutzerabbruch.' -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Benutzerabbruch: Extension Pack uebersprungen.' -LogPath $LogPath
            return
        }

        # Extension Pack auf die Zielversion bringen.
        $currentPart = 'Extension Pack'
        $extProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'VirtualBox: Extension Pack' -LogPath $LogPath | Out-Null
        $extensionPackText = 'Extension Pack: uebersprungen'
        if ($SkipExtensionPack) {
            $extensionPackText = 'Extension Pack: per Schalter uebersprungen'
        }
        elseif ([string]::IsNullOrWhiteSpace($targetVersion)) {
            $extensionPackText = 'Extension Pack: Zielversion unbekannt - uebersprungen'
            Write-MaintenanceEvent -Message "${stepName}: Extension Pack ohne Zielversion uebersprungen." -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
        }
        else {
            $vboxManagePath = $null
            if ($null -ne $afterInstallation) {
                $vboxManagePath = $afterInstallation.VBoxManagePath
            }
            if ([string]::IsNullOrWhiteSpace([string]$vboxManagePath)) {
                $vboxManagePath = $installation.VBoxManagePath
            }

            $extensionPack = Get-VirtualBoxExtensionPack -VBoxManagePath $vboxManagePath -LogPath $LogPath -RetryCount $queryRetryCount -RetryDelaySeconds $queryRetryDelaySeconds
            if ($null -eq $extensionPack) {
                $extensionPackText = 'Extension Pack: Status nicht ermittelbar - uebersprungen'
                Write-MaintenanceEvent -Message "${stepName}: Extension-Pack-Status nicht ermittelbar (VBoxManage antwortet nicht)." -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
            }
            elseif ($extensionPack.Installed -and $extensionPack.Version -eq $targetVersion) {
                $extensionPackText = "Extension Pack $targetVersion ist aktuell."
            }
            elseif ([string]::IsNullOrWhiteSpace([string]$vboxManagePath)) {
                $extensionPackText = 'Extension Pack: VBoxManage nicht gefunden - uebersprungen'
                Write-MaintenanceEvent -Message "${stepName}: VBoxManage nicht gefunden, Extension Pack uebersprungen." -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
            }
            else {
                $installResult = Install-VirtualBoxExtensionPack -VBoxManagePath $vboxManagePath -Version $targetVersion -LogPath $LogPath
                if ($installResult.Status -eq 'installiert') {
                    $extensionPackText = "Extension Pack $targetVersion installiert."
                }
                elseif ($installResult.Status -eq 'uebersprungen') {
                    $extensionPackText = "Extension Pack uebersprungen: $($installResult.Reason)"
                    Write-MaintenanceEvent -Message "${stepName}: Extension Pack uebersprungen - $($installResult.Reason)" -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
                }
                else {
                    $extensionPackText = "Extension Pack fehlgeschlagen: $($installResult.Reason)"
                    Write-MaintenanceEvent -Message "${stepName}: Extension Pack fehlgeschlagen - $($installResult.Reason)" -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
                }
            }
        }

        if ($updated) {
            $baseText = "VirtualBox $installedVersion -> $targetVersion (winget)"
        }
        elseif ($null -ne $latestVersion -and $installedVersion -eq $latestVersion) {
            $baseText = "VirtualBox bereits aktuell ($installedVersion)"
        }
        else {
            $baseText = "VirtualBox unveraendert ($installedVersion)"
        }

        $extProgressStatus = 'erledigt'
        if ($extensionPackText -like '*fehlgeschlagen*') {
            $extProgressStatus = 'gescheitert'
        }
        elseif ($extensionPackText -like '*uebersprungen*') {
            $extProgressStatus = 'uebersprungen'
        }
        if ($extProgressStatus -eq 'erledigt') {
            Write-MaintenanceStepOutcome -Name 'VirtualBox: Extension Pack' -Status $extProgressStatus -ElapsedSeconds $extProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }
        else {
            Write-MaintenanceStepOutcome -Name 'VirtualBox: Extension Pack' -Status $extProgressStatus -Reason $extensionPackText -ElapsedSeconds $extProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }

        $summary = "$baseText, $extensionPackText"
        $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        $failureMessage = $_.Exception.Message
        $failure = $null
        if (-not [string]::IsNullOrWhiteSpace($currentPart)) {
            $failure = New-MaintenanceFailureException -Message $failureMessage -Part @('Basisinstallation', 'Extension Pack') -FailedPart @($currentPart)
            $failureMessage = $failure.Message
        }
        if ($null -ne $extProgressWatch) {
            Write-MaintenanceStepOutcome -Name 'VirtualBox: Extension Pack' -Status 'gescheitert' -Reason $failureMessage -ElapsedSeconds $extProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }
        elseif ($null -ne $baseProgressWatch) {
            Write-MaintenanceStepOutcome -Name 'VirtualBox: Basisinstallation' -Status 'gescheitert' -Reason $failureMessage -ElapsedSeconds $baseProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $failureMessage -LogPath $LogPath
        Write-MaintenanceEvent -Message "VirtualBox-Aktualisierung Fehler: $failureMessage" -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Error) -Type Error
        if ($null -ne $failure) {
            throw $failure
        }
        throw
    }
    finally {
        # Dienst nur zurueckstellen, wenn der Schritt ihn angefasst hat.
        if ($null -ne $serviceState) {
            Stop-VirtualBoxService -State $serviceState -LogPath $LogPath
        }
    }
}
