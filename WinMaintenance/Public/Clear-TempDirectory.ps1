function Clear-TempDirectory {
    <#
    .SYNOPSIS
        Leert die temporaeren Verzeichnisse.

    .DESCRIPTION
        Loescht die Inhalte der in 'Get-TempDirectoryDefinition' hinterlegten
        temporaeren Verzeichnisse: Temp der Dienstekonten, UWP-TempStates, den
        Windows-Update-Download-Cache sowie Absturzabbilder des Benutzers. Die
        Ausgabe wird in die Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log' im
        Benutzerprofil geschrieben.

        Zusaetzlich zu den Dienstekonten-, UWP-, Update-Cache- und
        Absturz-Verzeichnissen werden die klassischen Temp-Verzeichnisse
        (Benutzer-Temp, Windows-Temp, Windows-SystemTemp) geleert, weil
        cleanmgr dort nur alte Dateien entfernt und neuere liegen laesst.
        Windows-Fehlerberichte (WER), Minidump und MEMORY.DMP bleiben
        cleanmgr vorbehalten.

        Im Benutzer-Temp bleiben die Kompatibilitaets-Proxy-Ordner von
        PowerShell 7 (remoteIpMoProxy_*) erhalten: Sie gehoeren zum
        laufenden Prozess, und nach dem Loeschen schlagen spaetere
        Modulimporte fehl (z. B. Get-WinEvent in der Diagnose). Bestaende
        frueherer Sitzungen, die aelter als 20 Stunden sind, werden
        entfernt, damit sie sich nicht anhaeufen. WinMaintenance selbst
        erzeugt sie seit 0.41.3 nicht mehr.

        Gesperrte oder gerade verwendete Dateien und Verzeichnisse werden
        uebersprungen und im Log gezaehlt. Sie fuehren zu keinem Fehler und zu
        keinem fehlerindizierenden Exit-Code; nur unerwartete Fehler lassen
        den Schritt scheitern.

        Das Loeschen erfordert erhoehte Rechte (Dienstekonten,
        Windows-Update-Cache). Ist der Aufrufer nicht erhoeht, wird der
        Ablauf per UAC in einem erhoehten Kindprozess ausgefuehrt.

        Weitere Verzeichnisse werden ausschliesslich in
        'Get-TempDirectoryDefinition' ergaenzt (ein Eintrag pro Pfad,
        Platzhalter wie * sind erlaubt).

    .PARAMETER Name
        Optional: nur die genannten Eintraege leeren, z. B.
        -Name 'LocalService-Temp'. Ohne Angabe werden alle definierten
        Verzeichnisse geleert.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei
        verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute Erhoehung im Kindprozess.

    .PARAMETER SkipStepLog
        Intern: unterdrueckt die eigene Schrittprotokollierung, wenn der
        Aufruf innerhalb eines anderen Schritts erfolgt.

    .EXAMPLE
        Clear-TempDirectory

    .EXAMPLE
        Clear-TempDirectory -Name 'LocalService-Temp' -Verbose
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string[]]$Name,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation,

        [switch]$SkipStepLog
    )

    $definitions = @(Get-TempDirectoryDefinition)

    if ($Name) {
        $unknownNames = @($Name | Where-Object { $definitions.Name -notcontains $_ })
        if ($unknownNames.Count -gt 0) {
            $validNames = ($definitions.Name) -join ', '
            throw "Unbekannte Temp-Namen: $($unknownNames -join ', '). Gueltig sind: $validNames."
        }

        $definitions = @($definitions | Where-Object { $Name -contains $_.Name })
    }

    if (-not $PSCmdlet.ShouldProcess('Temporaere Verzeichnisse', 'Inhalte loeschen')) {
        Write-MaintenanceLogSection -Name 'Temporaere Verzeichnisse leeren' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'Temporaere Verzeichnisse leeren' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and -not (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        # Dienstekonten und der Windows-Update-Cache erfordern Adminrechte.
        $stagingDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_TempCleanup_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $stagingDirectory -Force | Out-Null
        $childScript = Join-Path $stagingDirectory 'clear-temp.ps1'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path

        $childParameters = @{
            SkipElevation = $true
            LogPath = $LogPath
        }
        if ($Name) {
            $childParameters.Name = @($Name)
        }

        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -CommandName 'Clear-TempDirectory' -Parameters $childParameters -LogPath $LogPath
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        $childScriptHandle = $null
        try {
            # Inhaltsbindung fuer das Kindskript: Der erhoehte Wrapper startet
            # es ueber den Pfad. Die Lesesperre verhindert ein Ersetzen
            # zwischen Staging und Ausfuehrung.
            $childScriptHandle = [IO.File]::Open($childScript, 'Open', 'Read', [IO.FileShare]::Read)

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
                throw (New-MaintenanceContextFailureException -FunctionName 'Temp-Bereinigung' -ExitCode $exitCode -Text $appendedText)
            }
        }
        finally {
            if ($null -ne $childScriptHandle) {
                $childScriptHandle.Dispose()
            }
            Remove-Item -LiteralPath $stagingDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    # Ein laufender Windows-Installer kann seine Payload unter %TEMP% oder
    # %SystemRoot%\Temp abgelegt haben. Dann wird die Bereinigung nicht
    # angefasst; der Schritt endet als uebersprungen, nicht als Fehler.
    if (-not (Wait-MsiInstallIdle -TimeoutSeconds 60 -LogPath $LogPath -Context 'Temp-Bereinigung')) {
        $skipReason = 'Windows Installer aktiv (Global\_MSIExecute); Temp-Bereinigung uebersprungen, um laufende Installationen nicht zu stoeren.'
        Write-MaintenanceLogSection -Name 'Temporaere Verzeichnisse leeren' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'Temporaere Verzeichnisse leeren' -Status 'uebersprungen' -Reason $skipReason -LogPath $LogPath
        Write-MaintenanceEvent -Message "Temp-Bereinigung uebersprungen: $skipReason" -EventID (Get-MaintenanceStepEventId -StepId 14 -Kind Skipped) -Type Warning
        return
    }

    try {
        $currentPart = $null
        $stepName = 'Temporaere Verzeichnisse leeren'
        $subStepWatch = [System.Diagnostics.Stopwatch]::StartNew()
        if (-not $SkipStepLog) {
            $stopwatch = Start-MaintenanceStep -StepId 14 -Name $stepName
        }
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

        $totalFiles = 0
        $totalDirectories = 0
        $totalSkipped = 0
        $totalBytes = [long]0
        $missingCount = 0

        foreach ($definition in $definitions) {
            if (Test-MaintenanceAbortRequested) {
                'Temp-Verzeichnisse: restliche Ziele wegen Benutzerabbruch uebersprungen.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                break
            }
            $currentPart = $definition.Name
            $expandedPath = [Environment]::ExpandEnvironmentVariables($definition.Path)
            $targets = @(Get-Item -Path $expandedPath -Force -ErrorAction SilentlyContinue)

            "--- $($definition.Name) ($($definition.Description)): $expandedPath ---" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            if ($targets.Count -eq 0) {
                $missingCount++
                'nicht vorhanden - uebersprungen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            $definitionFiles = 0
            $definitionDirectories = 0
            $definitionSkipped = 0
            $definitionBytes = [long]0

            foreach ($target in $targets) {
                if ([IO.Path]::GetFullPath($target.FullName) -eq [IO.Path]::GetFullPath($LogPath)) {
                    'Logdatei liegt im Zielverzeichnis - wird nicht geloescht.' |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    continue
                }

                # Ist das Ziel selbst eine Verknuepfung (Junction/Symlink), darf
                # der erhoehte Lauf nicht hineinlaufen; sonst leert er das Ziel
                # eines von einem Benutzer gepflanzten Reparse-Points.
                if ([bool]($target.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                    'Ziel ist eine Verknuepfung (Reparse-Point) - Ziel wird nicht geleert.' |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    $definitionSkipped++
                    continue
                }

                # PowerShell 7 legt fuer die Kompatibilitaetsschicht der
                # Windows-PowerShell-Module Proxy-Ordner in %TEMP% an
                # (remoteIpMoProxy_*). Sie gehoeren zum laufenden Prozess;
                # nach dem Loeschen schlagen spaetere Modulimporte fehl
                # (z. B. Get-WinEvent in der Diagnose). Sie bleiben stehen.
                $excludeNames = @()
                if ($definition.Name -eq 'Benutzer-Temp') {
                    $excludeNames = @('remoteIpMoProxy_*')
                    # Das temporaere Arbeitsverzeichnis des Laufs kann im
                    # Fallback unter %TEMP%\temp_WinMaintenance liegen. Es
                    # enthaelt Skripte und Steuerdateien des laufenden
                    # Schritts und muss die Bereinigung ueberstehen.
                    try {
                        $resolvedTarget = [IO.Path]::GetFullPath($target.FullName).TrimEnd('\')
                        $resolvedTempRoot = [IO.Path]::GetFullPath((Get-MaintenanceTempRoot)).TrimEnd('\')
                        $targetPrefix = $resolvedTarget + '\'
                        if ($resolvedTempRoot.StartsWith($targetPrefix, [StringComparison]::OrdinalIgnoreCase)) {
                            $relativeTempRoot = $resolvedTempRoot.Substring($targetPrefix.Length)
                            $firstSegment = @($relativeTempRoot -split '[\\/]')[0]
                            if (-not [string]::IsNullOrWhiteSpace($firstSegment)) {
                                $excludeNames += $firstSegment
                            }
                        }
                    }
                    catch {
                        Write-Verbose "Temporaeres Arbeitsverzeichnis nicht ausnehmbar: $($_.Exception.Message)"
                    }
                }

                $result = Remove-TempDirectoryContent -Path $target.FullName -ExcludeName $excludeNames

                if ($definition.Name -eq 'Benutzer-Temp') {
                    # Junge Proxy-Ordner gehoeren zur laufenden Sitzung und
                    # bleiben stehen. Bestaende frueherer Sitzungen (aelter als
                    # 20 Stunden) werden entfernt, damit sie sich nicht
                    # anhaeufen. WinMaintenance selbst legt seit 0.41.3 keine
                    # solchen Ordner mehr an; andere PowerShell-7-Prozesse
                    # koennen sie weiterhin erzeugen.
                    $staleCutoff = (Get-Date).AddHours(-20)
                    $proxyDirectories = @(Get-ChildItem -LiteralPath $target.FullName -Directory -Filter 'remoteIpMoProxy_*' -Force -ErrorAction SilentlyContinue)

                    foreach ($proxyDirectory in $proxyDirectories) {
                        # Auch der Proxy-Ordner selbst kann eine Verknuepfung
                        # sein. Dann nur den Link entfernen, nicht das Ziel
                        # leeren (Remove-Item -Recurse wuerde folgen).
                        $proxyItem = Get-Item -LiteralPath $proxyDirectory.FullName -Force -ErrorAction SilentlyContinue
                        $proxyIsReparse = $false
                        if ($null -ne $proxyItem) {
                            $proxyIsReparse = [bool]($proxyItem.Attributes -band [IO.FileAttributes]::ReparsePoint)
                        }

                        # Junge, regulaere Proxy-Ordner gehoeren zur laufenden
                        # Sitzung und bleiben stehen. Ein Reparse-Point ist
                        # kein echter Proxy-Ordner und wird immer nur als Link
                        # entfernt, unabhaengig vom Zeitstempel.
                        if (-not $proxyIsReparse -and $proxyDirectory.LastWriteTime -ge $staleCutoff) {
                            continue
                        }

                        try {
                            if ($proxyIsReparse) {
                                [IO.Directory]::Delete($proxyDirectory.FullName, $false)
                                $result.DeletedDirectories += 1
                            }
                            else {
                                $proxyResult = Remove-TempDirectoryContent -Path $proxyDirectory.FullName
                                [IO.Directory]::Delete($proxyDirectory.FullName, $false)
                                $result.DeletedFiles += $proxyResult.DeletedFiles
                                $result.DeletedDirectories += $proxyResult.DeletedDirectories + 1
                                $result.SkippedItems += $proxyResult.SkippedItems
                                $result.FreedBytes += $proxyResult.FreedBytes
                            }
                        }
                        catch {
                            $result.SkippedItems += 1
                        }
                    }
                }

                $definitionFiles += $result.DeletedFiles
                $definitionDirectories += $result.DeletedDirectories
                $definitionSkipped += $result.SkippedItems
                $definitionBytes += $result.FreedBytes
            }

            $definitionMegabytes = [math]::Round($definitionBytes / 1MB, 1)
            "$($definitionFiles) Dateien und $($definitionDirectories) Verzeichnisse geloescht, es verbleiben $($definitionSkipped) Eintraege in Benutzung, $definitionMegabytes MB freigegeben." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            $totalFiles += $definitionFiles
            $totalDirectories += $definitionDirectories
            $totalSkipped += $definitionSkipped
            $totalBytes += $definitionBytes
        }

        $totalMegabytes = [math]::Round($totalBytes / 1MB, 1)
        "Temporaere Verzeichnisse: $totalFiles Dateien und $totalDirectories Verzeichnisse geloescht, es verbleiben $totalSkipped Eintraege in Benutzung, $totalMegabytes MB freigegeben, $missingCount nicht vorhanden." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if (-not $SkipStepLog) {
            Complete-MaintenanceStep -StepId 14 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
        }
        else {
            # Innerhalb von Schritt 14: nur der Unterpunkt-Abschluss fuer den
            # zweiten Balken, kein eigener Hauptschritt.
            Write-MaintenanceStepOutcome -Name $stepName -Status 'erledigt' -ElapsedSeconds $subStepWatch.Elapsed.TotalSeconds -LogPath $LogPath
        }
    }
    catch {
        $failureMessage = $_.Exception.Message
        $failure = $null
        if (-not [string]::IsNullOrWhiteSpace($currentPart)) {
            $failure = New-MaintenanceFailureException -Message $failureMessage -Part @($definitions.Name) -FailedPart @($currentPart)
            $failureMessage = $failure.Message
        }
        Write-MaintenanceStepOutcome -Name 'Temporaere Verzeichnisse leeren' -Status 'gescheitert' -Reason $failureMessage -LogPath $LogPath
        Write-MaintenanceEvent -Message "Temp-Bereinigung Fehler: $failureMessage" -EventID (Get-MaintenanceStepEventId -StepId 14 -Kind Error) -Type Error
        if ($null -ne $failure) {
            throw $failure
        }
        throw
    }
}
