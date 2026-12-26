function Optimize-Drive {
    <#
    .SYNOPSIS
        Defragmentiert HDDs und fuehrt auf SSDs einen Retrim (TRIM) aus.

    .DESCRIPTION
        Ermittelt die festen Laufwerke ueber Get-Volume und ordnet sie ueber
        Get-Partition/Get-PhysicalDisk dem physischen Datentraeger zu.
        Klassische Festplatten (MediaType 'HDD') werden defragmentiert, SSDs
        erhalten einen Retrim (TRIM). Alle anderen Medientypen werden
        uebersprungen.

        Defragmentiert werden ausschliesslich Dateisysteme, die Windows fuer
        diesen Vorgang unterstuetzt: NTFS, ReFS, FAT, FAT32 und exFAT. Ein
        Retrim ist nur auf NTFS und ReFS moeglich; FAT, FAT32 und exFAT werden
        auf SSDs ohne Tool-Aufruf uebersprungen, weil defrag dort mit
        'Dateisystemtyp nicht unterstuetzt' (0x8900002F) abbricht. Andere
        Dateisysteme (z. B. ext4, btrfs, XFS, APFS) werden ebenfalls ohne
        Tool-Aufruf uebersprungen.

        Jedes Laufwerk hat einen eigenen Watchdog: HDDs (Defrag) mit
        -HddTimeoutMinutes, SSDs (Retrim) mit -SsdTimeoutMinutes. Das
        SSD-Budget waechst mit der Volumegroesse (mindestens eine Minute je
        angefangenem Terabyte). Ueberschreitet ein Laufwerk sein Zeitlimit,
        wird nur dieses Laufwerk abgebrochen; die uebrigen Laufwerke werden
        weiter verarbeitet. Vor dem naechsten Laufwerk wird nach einem harten
        Abbruch 30 Sekunden gewartet, damit sich der Laufwerkoptimierungsdienst
        faengt. Der Schritt wird anschliessend als abgebrochen protokolliert.

        Der Exit-Code von defrag wird je Laufwerk ausgewertet. Meldet defrag,
        dass auf dem Volume bereits ein Vorgang laeuft (0x89000000) oder dass
        die Verbindung zum Laufwerkoptimierungsdienst unterbrochen ist
        (0x89000010), wird das Laufwerk nach 30 Sekunden erneut versucht.
        Bleibt ein Fehler bestehen, gilt nur dieses Laufwerk als uebersprungen
        (Warnung im EventLog, Grund in der Logdatei); die uebrigen
        Laufwerke laufen weiter und der Schritt endet als erledigt.

        Hinweis: exFAT ist fuer die Defragmentierung bewusst enthalten, obwohl
        Microsoft es fuer defrag nicht dokumentiert. Fuer den Retrim zaehlt es
        nicht.

        Die Ausgabe wird mit einer Abschnittsueberschrift je Laufwerk in die
        Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log' im Benutzerprofil
        geschrieben.

    .PARAMETER HddTimeoutMinutes
        Maximale Laufzeit je HDD-Laufwerk in Minuten (Standard 15).
        0 deaktiviert den Watchdog fuer HDD-Laufwerke.

    .PARAMETER SsdTimeoutMinutes
        Maximale Laufzeit je SSD-Laufwerk in Minuten (Standard 4). Das Budget
        waechst mit der Volumegroesse: je angefangenem Terabyte gilt mindestens
        eine Minute, der groessere Wert zaehlt. 0 deaktiviert den Watchdog fuer
        SSD-Laufwerke.

    .EXAMPLE
        Optimize-Drive
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [double]$HddTimeoutMinutes = 15,

        [double]$SsdTimeoutMinutes = 4
    )

    # Defrag unterstuetzt NTFS, ReFS, FAT, FAT32 und exFAT. Ein Retrim (TRIM)
    # laeuft dagegen nur auf NTFS und ReFS; exFAT/FAT liefern dort
    # 0x8900002F (Dateisystemtyp nicht unterstuetzt).
    $defragFileSystems = @('NTFS', 'ReFS', 'FAT', 'FAT32', 'exFAT')
    $retrimFileSystems = @('NTFS', 'ReFS')
    $supportedFileSystems = @($defragFileSystems + $retrimFileSystems | Select-Object -Unique)
    $driveAborted = $false
    $abortedDrives = @()
    $skippedDrives = @()
    $retryWaitSeconds = 30
    # 0x89000000: Volume ist belegt. 0x89000010: Verbindung zum
    # Laufwerkoptimierungsdienst unterbrochen (Lauf 28.11.2026 nach einem
    # Watchdog-Kill). Beide werden nach der Wartezeit einmal wiederholt.
    $retryableExitCodes = @('89000000', '89000010')

    try {
        $stopwatch = Start-MaintenanceStep -StepId 17 -Name 'Defragmentierung'
        Write-MaintenanceLogSection -Name 'Defragmentierung' | Out-Null

        $proceed = $PSCmdlet.ShouldProcess('Feste Laufwerke', 'defrag (HDD) / Retrim (SSD)')
        if ($proceed) {
            $drives = Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $null -ne $_.DriveLetter -and $null -ne $_.FileSystem }

            foreach ($drive in $drives) {
                if (Test-MaintenanceAbortRequested) {
                    'Defragmentierung: restliche Laufwerke wegen Benutzerabbruch uebersprungen.' |
                        Write-MaintenanceLogOutput | Out-Null
                    break
                }
                if ($supportedFileSystems -notcontains $drive.FileSystem) {
                    $reason = "Laufwerk $($drive.DriveLetter): mit Dateisystem '$($drive.FileSystem)' wird nicht unterstuetzt - uebersprungen."
                    Write-Verbose $reason
                    $reason | Write-MaintenanceLogOutput | Out-Null
                    Write-MaintenanceLogSection -Name "Laufwerk $($drive.DriveLetter):" | Out-Null
                    Write-MaintenanceStepOutcome -Name "Laufwerk $($drive.DriveLetter):" -Status 'uebersprungen' -Reason $reason | Out-Null
                    continue
                }

                $mediaTypes = @(Get-DiskMediaType -DriveLetter $drive.DriveLetter)
                if ($mediaTypes.Count -eq 0) {
                    $reason = "Kein physischer Datentraeger fuer Laufwerk $($drive.DriveLetter): gefunden - uebersprungen."
                    Write-Verbose $reason
                    $reason | Write-MaintenanceLogOutput | Out-Null
                    Write-MaintenanceLogSection -Name "Laufwerk $($drive.DriveLetter):" | Out-Null
                    Write-MaintenanceStepOutcome -Name "Laufwerk $($drive.DriveLetter):" -Status 'uebersprungen' -Reason $reason | Out-Null
                    continue
                }

                $isHdd = $true
                $isSsd = $true
                foreach ($mediaType in $mediaTypes) {
                    if ($mediaType -ne 'HDD') { $isHdd = $false }
                    if ($mediaType -ne 'SSD') { $isSsd = $false }
                }

                $operation = $null
                $sectionName = $null
                $timeoutMinutes = 0

                if ($isHdd) {
                    $operation = '/D'
                    $sectionName = "Defragmentierung: $($drive.DriveLetter): (HDD)"
                    $timeoutMinutes = $HddTimeoutMinutes
                }
                elseif ($isSsd) {
                    if ($retrimFileSystems -notcontains $drive.FileSystem) {
                        $reason = "Retrim fuer Laufwerk $($drive.DriveLetter): mit Dateisystem '$($drive.FileSystem)' nicht moeglich (nur NTFS/ReFS) - uebersprungen."
                        Write-Verbose $reason
                        $reason | Write-MaintenanceLogOutput | Out-Null
                        Write-MaintenanceLogSection -Name "Laufwerk $($drive.DriveLetter):" | Out-Null
                        Write-MaintenanceStepOutcome -Name "Laufwerk $($drive.DriveLetter):" -Status 'uebersprungen' -Reason $reason | Out-Null
                        continue
                    }
                    $operation = '/L'
                    $sectionName = "Retrim: $($drive.DriveLetter): (SSD)"
                    $timeoutMinutes = $SsdTimeoutMinutes

                    # Grosse Volumes brauchen fuer den Retrim laenger; das
                    # Budget waechst mit der Groesse (eine Minute je
                    # angefangenem TB, mindestens der uebergebene Wert).
                    $sizeProperty = $drive.PSObject.Properties['Size']
                    if ($timeoutMinutes -gt 0 -and $null -ne $sizeProperty -and $null -ne $sizeProperty.Value) {
                        try {
                            $sizeTerabytes = [double]$sizeProperty.Value / 1TB
                            $sizeMinutes = [Math]::Ceiling($sizeTerabytes)
                            if ($sizeMinutes -gt $timeoutMinutes) {
                                $timeoutMinutes = $sizeMinutes
                                $budgetText = "Zeitbudget fuer Laufwerk $($drive.DriveLetter): auf $sizeMinutes Minuten erhoeht."
                                $budgetText | Write-MaintenanceLogOutput | Out-Null
                            }
                        }
                        catch {
                            Write-Verbose "Zeitbudget fuer $($drive.DriveLetter): nicht berechenbar: $($_.Exception.Message)"
                        }
                    }
                }
                else {
                    $reason = "Medientyp '$($mediaTypes -join ', ')' auf $($drive.DriveLetter): nicht eindeutig - uebersprungen."
                    Write-Verbose $reason
                    $reason | Write-MaintenanceLogOutput | Out-Null
                    Write-MaintenanceLogSection -Name "Laufwerk $($drive.DriveLetter):" | Out-Null
                    Write-MaintenanceStepOutcome -Name "Laufwerk $($drive.DriveLetter):" -Status 'uebersprungen' -Reason $reason | Out-Null
                    continue
                }

                $progressName = "Laufwerk $($drive.DriveLetter):"
                $progressWatch = [System.Diagnostics.Stopwatch]::StartNew()
                $progressStatus = 'erledigt'
                $progressReason = ''
                Write-MaintenanceLogSection -Name $progressName | Out-Null
                $volumeStopwatch = Start-MaintenanceStep -StepId 17 -Name $sectionName
                Write-MaintenanceLogSection -Name $sectionName

                # Watchdog greift je Laufwerk: HDD mit HddTimeoutMinutes,
                # SSD mit SsdTimeoutMinutes.
                $defragArguments = @("$($drive.DriveLetter):", $operation, '/V')
                $result = Invoke-ExternalCommandWithTimeout -FilePath (Resolve-SystemToolPath -Name 'defrag') -ArgumentList $defragArguments -TimeoutMinutes $timeoutMinutes -StepName $sectionName

                if ($result.TimedOut -and $result.Killed) {
                    $driveAborted = $true
                    $abortedDrives += "$($drive.DriveLetter):"
                    $progressStatus = 'abgebrochen'
                    $progressReason = "Watchdog: Zeitlimit von $timeoutMinutes Minuten ueberschritten."
                    Complete-MaintenanceStep -StepId 17 -Name $sectionName -Stopwatch $volumeStopwatch -Status 'abgebrochen' -Reason "Watchdog: Zeitlimit von $timeoutMinutes Minuten ueberschritten."

                    # Ein hart beendeter defrag-Prozess reisst die Verbindung zum
                    # Laufwerkoptimierungsdienst mit; das naechste Laufwerk
                    # scheitert dann sofort mit 0x89000010 (Lauf 28.11.2026,
                    # C: nach dem Abbruch von E:). Vor dem naechsten Laufwerk
                    # deshalb warten, damit sich der Dienst faengt.
                    "Nach dem Abbruch von $($drive.DriveLetter): wird $retryWaitSeconds Sekunden gewartet, bevor das naechste Laufwerk folgt." |
                        Write-MaintenanceLogOutput | Out-Null
                    for ($waited = 0; $waited -lt $retryWaitSeconds; $waited++) {
                        if (Test-MaintenanceAbortRequested) { break }
                        Start-Sleep -Seconds 1
                    }
                }
                else {
                    # 0x89000000: Auf dem Volume laeuft bereits ein anderer
                    # Vorgang. 0x89000010: Der Laufwerkoptimierungsdienst ist
                    # nicht erreichbar. Frueher galt das Laufwerk trotzdem als
                    # erledigt, obwohl weder Defrag noch Retrim stattfanden
                    # (Lauf 26.11.2026, Laufwerk E:; 28.11.2026, Laufwerk C:).
                    $exitCodeText = if ($null -ne $result.ExitCode) { '{0:X8}' -f $result.ExitCode } else { $null }

                    if ($retryableExitCodes -contains $exitCodeText -and -not (Test-MaintenanceAbortRequested)) {
                        $retryReason = if ($exitCodeText -eq '89000010') { 'Laufwerkoptimierungsdienst nicht erreichbar' } else { 'Laufwerk ist belegt' }
                        "$sectionName`: $retryReason (defrag Exit-Code 0x$exitCodeText); neuer Versuch nach $retryWaitSeconds Sekunden." |
                            Write-MaintenanceLogOutput | Out-Null
                        for ($waited = 0; $waited -lt $retryWaitSeconds; $waited++) {
                            if (Test-MaintenanceAbortRequested) { break }
                            Start-Sleep -Seconds 1
                        }
                        if (-not (Test-MaintenanceAbortRequested)) {
                            $result = Invoke-ExternalCommandWithTimeout -FilePath (Resolve-SystemToolPath -Name 'defrag') -ArgumentList $defragArguments -TimeoutMinutes $timeoutMinutes -StepName $sectionName
                            $exitCodeText = if ($null -ne $result.ExitCode) { '{0:X8}' -f $result.ExitCode } else { $null }
                        }
                    }

                    if ($result.TimedOut -and $result.Killed) {
                        $driveAborted = $true
                        $abortedDrives += "$($drive.DriveLetter):"
                        $progressStatus = 'abgebrochen'
                        $progressReason = "Watchdog: Zeitlimit von $timeoutMinutes Minuten ueberschritten."
                        Complete-MaintenanceStep -StepId 17 -Name $sectionName -Stopwatch $volumeStopwatch -Status 'abgebrochen' -Reason "Watchdog: Zeitlimit von $timeoutMinutes Minuten ueberschritten."
                        "Nach dem Abbruch von $($drive.DriveLetter): wird $retryWaitSeconds Sekunden gewartet, bevor das naechste Laufwerk folgt." |
                            Write-MaintenanceLogOutput | Out-Null
                        for ($waited = 0; $waited -lt $retryWaitSeconds; $waited++) {
                            if (Test-MaintenanceAbortRequested) { break }
                            Start-Sleep -Seconds 1
                        }
                    }
                    elseif ($null -ne $exitCodeText -and $exitCodeText -ne '00000000') {
                        $skippedDrives += "$($drive.DriveLetter):"
                        $volumeReason = "$sectionName`: defrag meldet Exit-Code 0x$exitCodeText; Laufwerk nicht bearbeitet."
                        $progressStatus = 'uebersprungen'
                        $progressReason = $volumeReason
                        Complete-MaintenanceStep -StepId 17 -Name $sectionName -Stopwatch $volumeStopwatch -Status 'uebersprungen' -Reason $volumeReason
                    }
                    else {
                        Complete-MaintenanceStep -StepId 17 -Name $sectionName -Stopwatch $volumeStopwatch
                    }
                }

                # Unterpunkt-Abschluss fuer den Fortschrittsbalken. Der Name
                # 'Laufwerk X:' steht vor dem Schritt fest; die Detailzeile
                # oben nennt weiterhin HDD/SSD und die Operation.
                if ([string]::IsNullOrWhiteSpace($progressReason)) {
                    Write-MaintenanceStepOutcome -Name $progressName -Status $progressStatus -ElapsedSeconds $progressWatch.Elapsed.TotalSeconds | Out-Null
                }
                else {
                    Write-MaintenanceStepOutcome -Name $progressName -Status $progressStatus -Reason $progressReason -ElapsedSeconds $progressWatch.Elapsed.TotalSeconds | Out-Null
                }
            }
        }

        if ($proceed) {
            if ($driveAborted) {
                $reason = "Mindestens ein Laufwerk wurde durch den Watchdog abgebrochen ($($abortedDrives -join ', '))."
                Complete-MaintenanceStep -StepId 17 -Name 'Defragmentierung' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason $reason
                $partNames = @($drives | ForEach-Object { "$($_.DriveLetter):" })
                throw (New-MaintenanceFailureException -Message $reason -Part $partNames -FailedPart $abortedDrives)
            }
            if ($skippedDrives.Count -gt 0) {
                $skippedReason = "Defragmentierung: $($skippedDrives -join ', ') nicht bearbeitet (defrag-Fehler); die uebrigen Laufwerke sind erledigt."
                $skippedReason | Write-MaintenanceLogOutput | Out-Null
                Write-MaintenanceEvent -Message $skippedReason -EventID (Get-MaintenanceStepEventId -StepId 17 -Kind Warning) -Type Warning
            }
            Complete-MaintenanceStep -StepId 17 -Name 'Defragmentierung' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 17 -Name 'Defragmentierung' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        # Bei einem Watchdog-Abbruch wurde der Schritt bereits als
        # 'abgebrochen' protokolliert; dann keine zweite 'gescheitert'-Zeile.
        if (-not $driveAborted) {
            Write-MaintenanceStepOutcome -Name 'Defragmentierung' -Status 'gescheitert' -Reason $_.Exception.Message
            Write-MaintenanceEvent -Message "Defragmentierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 17 -Kind Error) -Type Error
        }
        throw
    }
}
