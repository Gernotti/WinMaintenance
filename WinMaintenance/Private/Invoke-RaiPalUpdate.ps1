function Invoke-RaiPalUpdate {
    <#
    .SYNOPSIS
        Aktualisiert Rai Pal und stoesst den Spielescan an.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Vergleicht die installierte Version
        mit der neuesten GitHub-Veroeffentlichung. Bei Bedarf wird der
        Windows-Updater ('updater-windows.zip') geladen und das enthaltene
        NSIS-Setup still installiert. Danach startet Rai Pal, damit der
        automatische Spielescan die zuvor aktualisierten Staende sieht; die
        Anwendung wird nach der ruhigen Phase wieder beendet.

        Liegt die Installation unter 'Program Files' und laeuft der Aufrufer
        nicht erhoeht, wird nur das Setup ueber eine UAC-Abfrage gestartet.
        Ist keine Netzwerkverbindung verfuegbar, gilt der Anbieter als
        uebersprungen, nicht als fehlgeschlagen.

    .PARAMETER TimeoutMinutes
        Hoechste Wartezeit fuer Update und Scan in Minuten.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .EXAMPLE
        Invoke-RaiPalUpdate -TimeoutMinutes 5
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [int]$TimeoutMinutes = 5,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepName = 'Rai Pal'
    $installation = Get-RaiPalInstallation

    if ($null -eq $installation) {
        $message = 'Rai Pal nicht installiert - Anbieter uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Rai Pal: nicht installiert, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID 9685 -Type Warning
        Write-Warning $message
        return
    }

    $running = @(Get-Process -Name 'Rai-Pal', 'RaiPal' -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
        $message = 'Rai Pal laeuft bereits - Anbieter uebersprungen, um die Sitzung nicht zu beenden.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Rai Pal: laeuft bereits, 0 Aktionen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID 9685 -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('Rai Pal', 'aktualisieren und Spielescan anstossen')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    $stopwatch = Start-MaintenanceStep -Name $stepName
    Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

    $started = Get-Date
    $workDirectory = Join-Path $env:TEMP ('WinMaintenance_RaiPal_' + [guid]::NewGuid().ToString('N'))

    try {
        "Rai Pal: $($installation.ExePath)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Installierte Version: $($installation.Version)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        try {
            $release = Get-RaiPalRelease
        }
        catch {
            $message = "Rai-Pal-Release-Abfrage fehlgeschlagen (offline?) - Anbieter uebersprungen: $($_.Exception.Message)"
            'Rai Pal: Release-Abfrage fehlgeschlagen, Anbieter uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
            Write-MaintenanceEvent -Message $message -EventID 9685 -Type Warning
            Write-Warning $message
            return
        }

        "Verfuegbar: $($release.Version)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $installedVersion = $null
        try { $installedVersion = [version]$installation.Version } catch { $installedVersion = $null }
        $latestVersion = $null
        try { $latestVersion = [version]$release.Version } catch { $latestVersion = $null }

        if ($null -eq $latestVersion) {
            throw "Version '$($release.Version)' der Rai-Pal-Veroeffentlichung ist nicht lesbar."
        }

        $updated = $false
        if ($null -eq $installedVersion -or $installedVersion -lt $latestVersion) {
            New-Item -ItemType Directory -Path $workDirectory -Force | Out-Null
            $zipPath = Join-Path $workDirectory 'updater-windows.zip'
            $sizeMb = [math]::Round($release.SizeBytes / 1MB, 1)
            "Rai Pal: Update auf $($release.Version) ($sizeMb MB) wird geladen..." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Invoke-WebRequest -Uri $release.DownloadUrl -OutFile $zipPath -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop

            $extractPath = Join-Path $workDirectory 'setup'
            Expand-Archive -LiteralPath $zipPath -DestinationPath $extractPath -Force -ErrorAction Stop
            $setup = Get-ChildItem -LiteralPath $extractPath -Filter 'RaiPal-Setup.exe' -Recurse -File |
                Select-Object -First 1
            if ($null -eq $setup) {
                throw 'Im Rai-Pal-Updatepaket fehlt RaiPal-Setup.exe.'
            }

            $signature = Get-AuthenticodeSignature -LiteralPath $setup.FullName -ErrorAction SilentlyContinue
            $signatureStatus = if ($null -ne $signature) { [string]$signature.Status } else { 'unbekannt' }
            "Rai Pal: Setup-Signatur: $signatureStatus" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            $arguments = "/S /NS /D=$($installation.InstallPath)"
            $isProtected = Test-IsUnderProgramFilesRoot -Path $installation.InstallPath
            try {
                if ($isProtected -and -not (Test-IsElevated)) {
                    'Rai Pal: Installation unter Program Files, Setup wird erhoeht gestartet (eine UAC-Abfrage).' |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    $process = Start-Process -FilePath $setup.FullName -ArgumentList $arguments -Verb RunAs `
                        -Wait -PassThru -WindowStyle Hidden
                }
                else {
                    $process = Start-Process -FilePath $setup.FullName -ArgumentList $arguments `
                        -Wait -PassThru -WindowStyle Hidden
                }
            }
            catch {
                if ($_.Exception.Message -match 'canceled|cancelled|abgebrochen') {
                    $message = 'Rai-Pal-Setup wurde nicht bestaetigt (UAC) - Anbieter uebersprungen.'
                    'Rai Pal: UAC-Abfrage abgebrochen, Anbieter uebersprungen.' |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Complete-MaintenanceStep -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
                    Write-MaintenanceEvent -Message $message -EventID 9685 -Type Warning
                    Write-Warning $message
                    return
                }
                throw
            }

            if ($process.ExitCode -notin @(0, 1641, 3010)) {
                throw "Rai-Pal-Setup meldete Exit-Code $($process.ExitCode)."
            }

            $afterVersion = (Get-Item -LiteralPath $installation.ExePath).VersionInfo.ProductVersion
            if (-not [string]::IsNullOrWhiteSpace($afterVersion)) {
                "Rai Pal: installierte Version jetzt $afterVersion." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            $updated = $true
        }
        else {
            'Rai Pal: bereits aktuell.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        # Scan anstossen: Rai Pal scannt beim Start automatisch.
        Start-Process -FilePath $installation.ExePath -WindowStyle Hidden | Out-Null
        $scanTimeout = [Math]::Max(1, [Math]::Min(4, $TimeoutMinutes - 2))
        $wait = Wait-GameLauncherIdle -ProcessName @('Rai-Pal', 'RaiPal') -TimeoutMinutes $scanTimeout `
            -MinimumSeconds 30 -IdleSeconds 15 -LogPath $installation.LogPath

        $runtime = [TimeSpan]::FromSeconds($wait.ElapsedSeconds).ToString('mm\:ss')
        if ($wait.TimedOut) {
            "Rai Pal: Scan nach $runtime noch nicht abgeschlossen; Anwendung wird beendet." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            "Rai Pal: Scan nach $runtime angestossen und abgewartet." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if ($updated) {
            "Rai Pal: aktualisiert auf $($release.Version)." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            "Rai Pal: bereits aktuell ($($installation.Version))." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        Complete-MaintenanceStep -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Rai-Pal-Aktualisierung Fehler: $($_.Exception.Message)" -EventID 9684 -Type Error
        throw
    }
    finally {
        $stopped = Stop-GameLauncherProcess -ProcessName @('Rai-Pal', 'RaiPal') -StartedAfter $started
        if (($stopped.Closed + $stopped.Forced) -gt 0) {
            'Rai Pal beendet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        if (Test-Path -LiteralPath $workDirectory) {
            Remove-Item -LiteralPath $workDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
