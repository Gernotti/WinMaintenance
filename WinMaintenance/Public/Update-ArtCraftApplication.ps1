function Update-ArtCraftApplication {
    <#
    .SYNOPSIS
        Aktualisiert die ArtCraft-Suite und den ArtCraft-Launcher.

    .DESCRIPTION
        Ermittelt die installierten ArtCraft-Anwendungen aus der
        Deinstallationsliste, fragt je Anwendung die neueste Veroeffentlichung
        auf GitHub ab und installiert neuere Windows-x64-MSI-Pakete. Das
        umfasst die ueber den Launcher installierten Programme, ArtCraft selbst
        (Benutzerinstallation unter '%LOCALAPPDATA%\\ArtCraft') und den
        Launcher.

        Die Installation laeuft ohne GUI und ohne UAC-Abfrage je Programm:
        Signierte Pakete werden gesammelt ueber den headless-Modus des
        Launchers ('artcraft-launcher.exe --install-msis <manifest>')
        installiert; unsignierte Pakete (z. B. SolidCraft) und Benutzer-MSI-
        Pakete direkt mit 'msiexec /qn' (bei Benutzerpaketen mit
        MSIINSTALLPERUSER). ArtCraft selbst ist eine Tauri-NSIS-Installation im
        Benutzerprofil und wird mit seinem stillen Setup ('/S /NS')
        aktualisiert. Jedes Paket wird vorher gegen seine SHA-256-Pruefsumme
        geprueft.

        Laeuft der Aufrufer nicht erhoeht, wird der gesamte Ablauf ueber
        'Invoke-ElevatedCommand' in einem erhoehten Prozess ausgefuehrt - eine
        UAC-Abfrage fuer alle Programme. Im Vollwartungslauf ist der Prozess
        bereits erhoeht.

        Laufende Programme werden uebersprungen, damit ihre Dateien nicht
        gesperrt sind. Fehler werden gesammelt; der Schritt schlaegt am Ende
        fehl. Voruebergehende Netzwerkfehler bei der Release-Abfrage oder beim
        Download sind davon ausgenommen: Sie werden als Warnung protokolliert
        (EventID 11005) und lassen den Schritt weiterlaufen, weil sie nicht die
        Anwendung betreffen. Der Download hat ein hartes Zeitlimit von fuenf
        Minuten; ein haengender Download endet dadurch als Warnung und nicht
        erst nach dem 25-Minuten-Watchdog des Schritts.

    .PARAMETER Name
        Optional: nur die genannten Anwendungen (Anzeigename oder Id)
        aktualisieren, z. B. -Name 'CADCraft'.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei
        verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute Erhoehung im Kindprozess.

    .EXAMPLE
        Update-ArtCraftApplication

    .EXAMPLE
        Update-ArtCraftApplication -Name 'SolidCraft' -Verbose
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string[]]$Name,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation
    )

    $stepName = 'ArtCraft-Apps aktualisieren'
    $definitions = @(Get-ArtCraftDefinition)

    if ($Name) {
        $unknownNames = @($Name | Where-Object {
                $definitions.Name -notcontains $_ -and $definitions.Id -notcontains $_
            })
        if ($unknownNames.Count -gt 0) {
            $validNames = ($definitions.Name) -join ', '
            throw "Unbekannte ArtCraft-Anwendungen: $($unknownNames -join ', '). Gueltig sind: $validNames."
        }
    }

    $installations = @(Get-ArtCraftInstallation)
    if ($Name) {
        $installations = @($installations | Where-Object { $Name -contains $_.Name -or $Name -contains $_.Id })
    }

    if ($installations.Count -eq 0) {
        $message = 'Keine ArtCraft-Anwendung installiert - Schritt uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'ArtCraft: 0 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen.' |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('ArtCraft-Anwendungen', 'auf Updates pruefen und installieren')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and -not (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        # Gesamten Ablauf erhoeht ausfuehren (alle MSIs in einem Kindprozess,
        # nur eine UAC-Abfrage).
        $tempDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_ArtCraft_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'update-artcraft.ps1'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path

        $childParameters = @{
            SkipElevation = $true
            LogPath = $LogPath
        }
        if ($Name) {
            $childParameters.Name = @($Name)
        }

        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -CommandName 'Update-ArtCraftApplication' -Parameters $childParameters -LogPath $LogPath
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        try {
            $logOffsetBefore = 0
            if (Test-Path -LiteralPath $LogPath) {
                $logOffsetBefore = [IO.File]::ReadAllText($LogPath).Length
            }

            $powerShellPath = (Get-CurrentPowerShellExecutable).Path

            $exitCode = Invoke-ElevatedCommand -FilePath $powerShellPath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $childScript) -LogFile $LogPath -WorkingDirectory $env:USERPROFILE
            if ($exitCode -ne 0) {
                $appendedText = (Read-SteamLogDelta -Path $LogPath -Offset $logOffsetBefore).Text
                throw (New-MaintenanceContextFailureException -FunctionName 'ArtCraft-Aktualisierung' -ExitCode $exitCode -Text $appendedText)
            }
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    $launcherPath = Join-Path $env:LOCALAPPDATA 'Programs\ArtCraft Launcher\artcraft-launcher.exe'
    if (-not (Test-Path -LiteralPath $launcherPath)) {
        $launcherCommand = Get-Command 'artcraft-launcher.exe' -ErrorAction SilentlyContinue
        if ($null -ne $launcherCommand) {
            $launcherPath = $launcherCommand.Source
        }
        else {
            $launcherPath = $null
        }
    }

    $launcherSignature = $null
    if (-not [string]::IsNullOrWhiteSpace($launcherPath) -and (Test-Path -LiteralPath $launcherPath)) {
        $launcherSignature = Get-AuthenticodeSignature -LiteralPath $launcherPath
    }

    $checkProgressWatch = $null
    $installProgressWatch = $null
    try {
        $stopwatch = Start-MaintenanceStep -StepId 10 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        $checkProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'ArtCraft: Pruefung' -LogPath $LogPath | Out-Null

        $targets = @()
        $currentCount = 0
        $skippedCount = 0
        $networkWarnings = @()
        $failed = @()

        $abortParts = Test-MaintenanceAbortRequested
        foreach ($installation in $installations) {
            if ($abortParts) { break }
            "Installiert: $($installation.Name) $($installation.Version) ($($installation.Scope))" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            $running = @(Get-Process -Name $installation.ProcessName -ErrorAction SilentlyContinue)
            if ($running.Count -gt 0) {
                $skippedCount++
                "$($installation.Name): uebersprungen - das Programm laeuft." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            $installer = 'Msi'
            if ($installation.PSObject.Properties['Installer'] -and -not [string]::IsNullOrWhiteSpace([string]$installation.Installer)) {
                $installer = [string]$installation.Installer
            }

            try {
                if ($installer -eq 'Nsis') {
                    $release = Get-ArtCraftRelease -Repo $installation.Repo -AssetPattern '_x64-setup\.exe$'
                }
                else {
                    $release = Get-ArtCraftRelease -Repo $installation.Repo
                }
            }
            catch {
                if (Test-TransientNetworkError -ErrorRecord $_) {
                    $networkWarnings += $installation.Name
                    $networkMessage = "$($installation.Name): Release-Abfrage wegen Netzwerkfehler uebersprungen: $($_.Exception.Message)"
                    $networkMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Write-MaintenanceEvent -Message $networkMessage -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
                    continue
                }

                $failed += $installation.Name
                "$($installation.Name) fehlgeschlagen: Release-Abfrage: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            if ($null -eq $release) {
                $failed += $installation.Name
                "$($installation.Name) fehlgeschlagen: kein passendes Windows-x64-Paket in der neuesten Veroeffentlichung." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            "Verfuegbar: $($installation.Name) $($release.Version)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            $installedVersion = $null
            $latestVersion = $null
            try { $installedVersion = [version]$installation.Version } catch { $installedVersion = $null }
            try { $latestVersion = [version]$release.Version } catch { $latestVersion = $null }

            if ($null -eq $latestVersion) {
                $failed += $installation.Name
                "$($installation.Name) fehlgeschlagen: Version '$($release.Version)' ist nicht lesbar." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            if ($null -ne $installedVersion -and $installedVersion -ge $latestVersion) {
                $currentCount++
                "$($installation.Name): bereits aktuell." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            if ([string]::IsNullOrWhiteSpace($release.Sha256)) {
                $failed += $installation.Name
                "$($installation.Name) fehlgeschlagen: keine SHA-256-Pruefsumme verfuegbar." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            $targets += [pscustomobject]@{
                Name = $installation.Name
                Id = $installation.Id
                Repo = $installation.Repo
                Version = $release.Version
                InstalledVersion = $installation.Version
                Scope = $installation.Scope
                Installer = $installer
                AssetName = $release.AssetName
                AssetUrl = $release.AssetUrl
                Sha256 = $release.Sha256
                SizeBytes = $release.SizeBytes
            }
        }

        $updatedCount = 0
        Write-MaintenanceStepOutcome -Name 'ArtCraft: Pruefung' -Status 'erledigt' -ElapsedSeconds $checkProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        $installProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'ArtCraft: Installation' -LogPath $LogPath | Out-Null
        if ($targets.Count -gt 0) {
            $workDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_ArtCraft_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $workDirectory -Force | Out-Null
            try {
                $prepared = @()
                foreach ($target in $targets) {
                    $filePath = Join-Path $workDirectory $target.AssetName
                    $sizeMb = [math]::Round($target.SizeBytes / 1MB, 1)
                    "$($target.Name): Update auf $($target.Version) ($sizeMb MB) wird geladen..." |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    try {
                        # Harter Timeout fuer den gesamten Download. Ein
                        # haengender Download wird so als Netzwerkfehler
                        # erkannt, statt den Schritt bis zum Watchdog zu
                        # blockieren.
                        Save-ArtCraftAsset -Uri $target.AssetUrl -OutFile $filePath -ErrorAction Stop
                        $actualHash = (Get-FileHash -LiteralPath $filePath -Algorithm SHA256).Hash.ToLowerInvariant()
                        if ($actualHash -ne $target.Sha256.ToLowerInvariant()) {
                            throw "SHA-256 weicht ab (erwartet $($target.Sha256), erhalten $actualHash)."
                        }
                    }
                    catch {
                        Remove-Item -LiteralPath $filePath -Force -ErrorAction SilentlyContinue
                        if (Test-TransientNetworkError -ErrorRecord $_) {
                            $networkWarnings += $target.Name
                            $networkMessage = "$($target.Name): Download wegen Netzwerkfehler uebersprungen: $($_.Exception.Message)"
                            $networkMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                            Write-MaintenanceEvent -Message $networkMessage -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Warning) -Type Warning
                            continue
                        }

                        $failed += $target.Name
                        "$($target.Name) fehlgeschlagen: Download/Pruefsumme: $($_.Exception.Message)" |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        continue
                    }

                    $useLauncher = $false
                    if ($target.Installer -eq 'Nsis') {
                        # ArtCraft selbst wird als NSIS-Setup im Benutzerprofil
                        # installiert (Tauri-Standard). Das MSI waere ein
                        # zweites, maschinenweites Produkt neben der
                        # vorhandenen Installation.
                        "$($target.Name): NSIS-Setup, stille Installation mit /S /NS." |
                            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    }
                    else {
                        $signature = Get-AuthenticodeSignature -LiteralPath $filePath
                        if ($target.Scope -eq 'PerUser') {
                            # Benutzer-MSI: direkt ueber msiexec mit
                            # MSIINSTALLPERUSER, damit die Installation im
                            # Benutzerprofil bleibt und nicht nach Program Files
                            # wandert.
                            "$($target.Name): Benutzerinstallation, direkte MSI-Installation im Benutzerprofil." |
                                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        }
                        elseif ($signature.Status -eq 'Valid' -and $null -ne $signature.SignerCertificate -and
                            $null -ne $launcherSignature -and $launcherSignature.Status -eq 'Valid' -and
                            $null -ne $launcherSignature.SignerCertificate -and
                            $signature.SignerCertificate.Thumbprint -eq $launcherSignature.SignerCertificate.Thumbprint) {
                            $useLauncher = $true
                            "$($target.Name): Signatur gueltig, Installation ueber den Launcher." |
                                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        }
                        else {
                            "$($target.Name): keine gueltige Launcher-Signatur, direkte MSI-Installation." |
                                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        }
                    }

                    $prepared += [pscustomobject]@{
                        Name = $target.Name
                        Id = $target.Id
                        FilePath = $filePath
                        Sha256 = $target.Sha256
                        Scope = $target.Scope
                        Installer = $target.Installer
                        UseLauncher = $useLauncher
                        Version = $target.Version
                    }
                }

                if ($prepared.Count -gt 0) {
                    $installResults = @(Invoke-ArtCraftInstallation -Package $prepared -LauncherPath $launcherPath -WorkDirectory $workDirectory)

                    # Die Registrierung kann nach einer erfolgreichen
                    # MSI-Installation kurz nachziehen. Nur dafuer bis zu
                    # 12 Sekunden nachfassen; uebersprungene oder
                    # fehlgeschlagene Ergebnisse brauchen keine Nachpruefung.
                    $preparedToVerify = @($prepared | Where-Object {
                            $target = $_
                            @($installResults | Where-Object {
                                    $_.Id -eq $target.Id -and $_.ExitCode -in @(0, 1641, 3010)
                                }).Count -gt 0
                        })
                    $installedAfter = @()
                    if ($preparedToVerify.Count -gt 0) {
                        $installedAfter = @(Get-ArtCraftInstallation -LogPath $LogPath)
                        for ($verifyAttempt = 1; $verifyAttempt -le 5; $verifyAttempt++) {
                            $unconfirmed = @($preparedToVerify | Where-Object {
                                    $target = $_
                                    $current = $installedAfter | Where-Object { $_.Name -eq $target.Name } | Select-Object -First 1
                                    $null -eq $current -or (Compare-ApplicationVersion -Left $current.Version -Right $target.Version) -lt 0
                                })
                            if ($unconfirmed.Count -eq 0 -or $verifyAttempt -eq 5) { break }
                            Start-Sleep -Seconds 3
                            $installedAfter = @(Get-ArtCraftInstallation -LogPath $LogPath)
                        }
                    }

                    foreach ($result in $installResults) {
                        $preparedTarget = $prepared | Where-Object { $_.Id -eq $result.Id } | Select-Object -First 1
                        if ($result.ExitCode -eq 1618) {
                            # Windows Installer: Ein anderer Installationsvorgang
                            # laeuft bereits. Das ist kein Fehler des Pakets; der
                            # naechste Lauf versucht es erneut.
                            $skippedCount++
                            "$($result.Name): uebersprungen - ein anderer Installationsvorgang laeuft (Exit-Code 1618)." |
                                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                            continue
                        }
                        if ($result.ExitCode -notin @(0, 1641, 3010)) {
                            $failed += $result.Name
                            "$($result.Name) fehlgeschlagen (Exit-Code $($result.ExitCode)). $($result.Detail)" |
                                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                            continue
                        }

                        $after = $installedAfter | Where-Object { $_.Name -eq $result.Name } | Select-Object -First 1
                        $verified = $false
                        if ($null -ne $after -and $null -ne $preparedTarget) {
                            try {
                                $verified = ([version]$after.Version) -ge ([version]$preparedTarget.Version)
                            }
                            catch {
                                $verified = $false
                            }
                        }

                        if ($verified) {
                            $updatedCount++
                            $rebootHint = ''
                            if ($result.ExitCode -ne 0) {
                                $rebootHint = ' (Neustart erforderlich)'
                            }
                            "$($result.Name): aktualisiert auf $($after.Version)$rebootHint." |
                                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        }
                        else {
                            $failed += $result.Name
                            "$($result.Name) fehlgeschlagen: installierte Version nicht nachweisbar." |
                                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        }
                    }
                }
            }
            finally {
                Remove-Item -LiteralPath $workDirectory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        if ($targets.Count -gt 0) {
            Write-MaintenanceStepOutcome -Name 'ArtCraft: Installation' -Status 'erledigt' -ElapsedSeconds $installProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }
        else {
            Write-MaintenanceStepOutcome -Name 'ArtCraft: Installation' -Status 'uebersprungen' -Reason 'Keine ArtCraft-Anwendung mit Update.' -ElapsedSeconds $installProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }

        if ($abortParts) {
            'ArtCraft: restliche Anwendungen wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Benutzerabbruch: restliche Anwendungen uebersprungen.' -LogPath $LogPath
            return
        }

        "ArtCraft: $updatedCount aktualisiert, $currentCount bereits aktuell, $skippedCount uebersprungen, $($failed.Count) fehlgeschlagen, $($networkWarnings.Count) Netzwerkfehler." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($failed.Count -gt 0) {
            throw (New-MaintenanceFailureException -Message "ArtCraft-Aktualisierung fuer folgende Anwendungen fehlgeschlagen: $($failed -join ', ')" -Part @($installations.Name) -FailedPart $failed)
        }

        Complete-MaintenanceStep -StepId 10 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        if ($null -ne $installProgressWatch) {
            Write-MaintenanceStepOutcome -Name 'ArtCraft: Installation' -Status 'gescheitert' -Reason $_.Exception.Message -ElapsedSeconds $installProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "ArtCraft-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 10 -Kind Error) -Type Error
        throw
    }
}
