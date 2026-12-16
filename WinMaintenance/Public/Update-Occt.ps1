function Update-Occt {
    <#
    .SYNOPSIS
        Aktualisiert die portable OCCT-Installation im Ordner Zubehoer.

    .DESCRIPTION
        Prueft die portable Datei 'OCCT.exe' (standardmaessig unter
        '%ProgramFiles%\Zubehoer\OCCT.exe') gegen die neueste stabile
        Personal-Fassung aus dem winget-Manifest 'OCBase.OCCT.Personal'.
        Die Portable-EXE traegt keine auswertbare Dateiversion; deshalb dient
        der SHA-256 der vorhandenen Datei als Vergleich: stimmt er mit der
        Pruefsumme der neuesten Fassung ueberein, ist OCCT bereits aktuell.

        Ist eine neuere Fassung vorhanden, wird der offizielle portable
        Download geladen, seine SHA-256 und Authenticode-Signatur (OCBASE)
        geprueft und die vorhandene 'OCCT.exe' ersetzt. 'OCCT.config.json'
        bleibt unveraendert erhalten; die vorherige EXE wird fuer den Austausch
        gesichert und bei einem Fehler zurueckgeschrieben. Der eingebaute
        OCCT-Updater ist GUI-basiert und wird nicht verwendet.

        Laeuft OCCT (Prozess 'OCCT' oder 'OCCTGUI'), wird der Schritt
        uebersprungen, damit kein laufender Stresstest gestoert wird. Fehlt
        OCCT, der Release-Abruf oder der Download, gilt der Schritt als
        uebersprungen und meldet eine Warnung (EventID 11305). Abweichende
        Pruefsummen oder Signaturen sind Fehler (EventID 11306).

        Das Ersetzen unter Program Files benoetigt Administratorrechte. Im
        Vollauf ist der Prozess bereits erhoeht; ein direkter, nicht erhoehter
        Aufruf nutzt 'Invoke-ElevatedCommand' (eine UAC-Abfrage). Im
        eingeschraenkten Modus (-RestrictedMode) wird ein noetiges Update ohne
        UAC-Abfrage und ohne Download uebersprungen.

    .PARAMETER Path
        Optionaler Installationsordner oder Pfad zu 'OCCT.exe'.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute Erhoehung im Kindprozess.

    .PARAMETER RestrictedMode
        Intern: eingeschraenkter Benutzermodus ohne UAC. Ein Update unter
        Program Files wird ohne Download uebersprungen.

    .PARAMETER ResultPath
        Intern: Datei, in der der erhoehte Kindprozess sein Ergebnis als JSON
        ablegt. Ohne Angabe wird nur das Ergebnisobjekt zurueckgegeben.

    .OUTPUTS
        PSCustomObject mit Name, Status (aktualisiert, bereits aktuell,
        uebersprungen oder abgebrochen) und Reason. Fehler werden geworfen.

    .EXAMPLE
        Update-Occt

    .EXAMPLE
        Update-Occt -WhatIf

    .NOTES
        Gehoert zu Schritt 13 (CLI-Tools aktualisieren) und wird von
        'Update-CliTool -IncludeCompanionTools' aufgerufen.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$Path,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation,

        [switch]$RestrictedMode,

        [string]$ResultPath
    )

    $resultPath = $ResultPath
    $completeOutcome = {
        param([string]$Status, [string]$Reason)

        $outcome = [pscustomobject]@{
            Name = 'OCCT'
            Status = $Status
            Reason = $Reason
        }
        if (-not [string]::IsNullOrWhiteSpace($resultPath)) {
            [IO.File]::WriteAllText($resultPath, ($outcome | ConvertTo-Json -Depth 3 -Compress), (New-Object Text.UTF8Encoding $false))
        }
        return $outcome
    }

    $stepName = 'OCCT'
    $installation = Get-OcctInstallation -Path $Path
    if ($null -eq $installation) {
        $message = 'OCCT nicht gefunden - Schritt uebersprungen.'
        $skipStopwatch = Start-MaintenanceStep -StepId 13 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $skipStopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
        Write-Warning $message
        return (& $completeOutcome 'uebersprungen' $message)
    }

    $runningProcesses = @(Get-Process -Name 'OCCT', 'OCCTGUI' -ErrorAction SilentlyContinue)
    if ($runningProcesses.Count -gt 0) {
        $message = 'OCCT laeuft bereits - Schritt uebersprungen, um keinen laufenden Test zu beenden.'
        $skipStopwatch = Start-MaintenanceStep -StepId 13 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $skipStopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
        Write-Warning $message
        return (& $completeOutcome 'uebersprungen' $message)
    }

    if (-not $PSCmdlet.ShouldProcess('OCCT', "auf Updates pruefen und '$($installation.ExePath)' ersetzen")) {
        $skipStopwatch = Start-MaintenanceStep -StepId 13 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $skipStopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return (& $completeOutcome 'abgebrochen' 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).')
    }

    $isElevated = Test-IsElevated
    $needsElevation = (-not $isElevated) -and (Test-IsUnderProgramFilesRoot -Path $installation.Path)
    if ($needsElevation -and -not $RestrictedMode -and -not $SkipElevation -and -not $script:MaintenanceForceCurrentContext) {
        $tempDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_Occt_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'update-occt.ps1'
        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path

        $resultFile = Join-Path $tempDirectory 'result.json'
        $childParameters = @{
            SkipElevation = $true
            LogPath = $LogPath
            ResultPath = $resultFile
        }
        if ($Path) {
            $childParameters.Path = $Path
        }
        $childCall = Format-MaintenanceChildCall -CommandName 'Update-Occt' -Parameters $childParameters
        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -Call "`$null = $childCall" -LogPath $LogPath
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
                throw (New-MaintenanceContextFailureException -FunctionName 'OCCT-Update' -ExitCode $exitCode -Text $appendedText)
            }
            if (-not (Test-Path -LiteralPath $resultFile)) {
                throw 'OCCT: Der erhoehte Kindprozess hat kein Ergebnis hinterlassen.'
            }
            $childOutcome = Get-Content -LiteralPath $resultFile -Raw -Encoding UTF8 | ConvertFrom-Json
            $childStatus = if ($null -ne $childOutcome.PSObject.Properties['Status']) { [string]$childOutcome.Status } else { 'uebersprungen' }
            $childReason = if ($null -ne $childOutcome.PSObject.Properties['Reason']) { [string]$childOutcome.Reason } else { $null }
            return (& $completeOutcome $childStatus $childReason)
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $workDirectory = $null
    try {
        $stopwatch = Start-MaintenanceStep -StepId 13 -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

        $oldHash = (Get-FileHash -LiteralPath $installation.ExePath -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
        $installedLabel = if ([string]::IsNullOrWhiteSpace($installation.Version)) { 'unbekannt' } else { [string]$installation.Version }
        "OCCT: $($installation.ExePath) (Version $installedLabel, SHA-256 $oldHash)" |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        try {
            $release = Get-OcctRelease
        }
        catch {
            $message = "OCCT: Release-Abfrage fehlgeschlagen - Schritt uebersprungen: $($_.Exception.Message)"
            $message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
            Write-Warning $message
            return (& $completeOutcome 'uebersprungen' $message)
        }

        "OCCT: verfuegbar $($release.Version) ($($release.DownloadUrl))" |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $expectedHash = ([string]$release.Sha256).Trim().ToLowerInvariant()
        if ($expectedHash -notmatch '^[0-9a-f]{64}$') {
            throw "OCCT: Release $($release.Version) nennt keine gueltige SHA-256."
        }

        if ($oldHash -eq $expectedHash) {
            "OCCT: bereits aktuell ($($release.Version))." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
            return (& $completeOutcome 'bereits aktuell' $null)
        }

        if ($needsElevation -and $RestrictedMode) {
            $message = "OCCT-Update $($release.Version) verfuegbar - Installation unter Program Files erfordert Administratorrechte und wird im eingeschraenkten Modus uebersprungen."
            "OCCT: Update $($release.Version) verfuegbar, Installation unter Program Files erfordert Administratorrechte - im eingeschraenkten Modus ohne Download uebersprungen." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
            Write-Warning $message
            return (& $completeOutcome 'uebersprungen' $message)
        }

        $workDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_OCCT_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $workDirectory -Force | Out-Null
        $downloadPath = Join-Path $workDirectory 'OCCT.exe'

        "OCCT: Update von $installedLabel auf $($release.Version) wird geladen..." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        try {
            Invoke-WebRequest -Uri $release.DownloadUrl -OutFile $downloadPath -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop
        }
        catch {
            $message = "OCCT: Download fehlgeschlagen - Schritt uebersprungen: $($_.Exception.Message)"
            $message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
            Write-Warning $message
            return (& $completeOutcome 'uebersprungen' $message)
        }

        $downloadItem = Get-Item -LiteralPath $downloadPath -ErrorAction Stop
        if ($downloadItem.Length -le 0) {
            throw 'OCCT: Download wurde leer heruntergeladen.'
        }
        $newHash = (Get-FileHash -LiteralPath $downloadPath -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
        if ($newHash -ne $expectedHash) {
            throw "OCCT: SHA-256 des Downloads stimmt nicht (erwartet $expectedHash, erhalten $newHash)."
        }
        "OCCT: Download $($downloadItem.Length) Bytes, SHA-256 $newHash geprueft." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $signature = Get-AuthenticodeSignature -LiteralPath $downloadPath -ErrorAction SilentlyContinue
        $signatureStatus = if ($null -ne $signature) { [string]$signature.Status } else { 'unbekannt' }
        $signerSubject = if ($null -ne $signature -and $null -ne $signature.SignerCertificate) { [string]$signature.SignerCertificate.Subject } else { '' }
        if ($signatureStatus -ne 'Valid' -or $signerSubject -notmatch 'OCBASE') {
            throw "OCCT: Signaturpruefung fehlgeschlagen (Status $signatureStatus, Aussteller '$signerSubject')."
        }
        "OCCT: Signatur gueltig ($signerSubject)." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        # Vor dem Austausch erneut pruefen: OCCT koennte waehrend des
        # Downloads gestartet worden sein.
        $runningProcesses = @(Get-Process -Name 'OCCT', 'OCCTGUI' -ErrorAction SilentlyContinue)
        if ($runningProcesses.Count -gt 0) {
            $message = 'OCCT wurde waehrend des Downloads gestartet - Update uebersprungen.'
            $message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Warning) -Type Warning
            Write-Warning $message
            return (& $completeOutcome 'uebersprungen' $message)
        }

        $suffix = [guid]::NewGuid().ToString('N')
        $stagingPath = "$($installation.ExePath).$suffix.new"
        $backupPath = "$($installation.ExePath).$suffix.bak"
        try {
            [IO.File]::Copy($downloadPath, $stagingPath, $true)
            $stagingHash = (Get-FileHash -LiteralPath $stagingPath -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
            if ($stagingHash -ne $expectedHash) {
                throw 'OCCT: bereitgestellte Datei hat eine abweichende SHA-256.'
            }

            [IO.File]::Copy($installation.ExePath, $backupPath, $true)
            try {
                [IO.File]::Copy($stagingPath, $installation.ExePath, $true)
                $finalHash = (Get-FileHash -LiteralPath $installation.ExePath -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
                if ($finalHash -ne $expectedHash) {
                    throw "OCCT: SHA-256 der ersetzten OCCT.exe stimmt nicht (erwartet $expectedHash, erhalten $finalHash)."
                }
            }
            catch {
                $replaceError = $_
                try {
                    [IO.File]::Copy($backupPath, $installation.ExePath, $true)
                    'OCCT: vorherige OCCT.exe wiederhergestellt.' |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
                catch {
                    "OCCT: Wiederherstellung der vorherigen OCCT.exe fehlgeschlagen: $($_.Exception.Message)" |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
                throw $replaceError
            }
        }
        finally {
            Remove-Item -LiteralPath $stagingPath, $backupPath -Force -ErrorAction SilentlyContinue
        }

        "OCCT aktualisiert: $installedLabel -> $($release.Version) (SHA-256 $expectedHash)." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message "OCCT auf $($release.Version) aktualisiert." -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Info) -Type Information
        Complete-MaintenanceStep -StepId 13 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
        return (& $completeOutcome 'aktualisiert' $null)
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "OCCT Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Error) -Type Error
        throw
    }
    finally {
        if ($null -ne $workDirectory -and (Test-Path -LiteralPath $workDirectory)) {
            Remove-Item -LiteralPath $workDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
