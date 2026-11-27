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
        -HddTimeoutMinutes, SSDs (Retrim) mit -SsdTimeoutMinutes.
        Ueberschreitet ein Laufwerk sein Zeitlimit, wird nur dieses Laufwerk
        abgebrochen; die uebrigen Laufwerke werden weiter verarbeitet. Der
        Schritt wird anschliessend als abgebrochen protokolliert.

        Der Exit-Code von defrag wird je Laufwerk ausgewertet. Meldet defrag,
        dass auf dem Volume bereits ein Vorgang laeuft (0x89000000), wird das
        Laufwerk nach 30 Sekunden erneut versucht. Bleibt ein Fehler bestehen,
        gilt nur dieses Laufwerk als uebersprungen (Warnung im EventLog, Grund
        in der Tageslogdatei); die uebrigen Laufwerke laufen weiter und der
        Schritt endet als erledigt.

        Hinweis: exFAT ist fuer die Defragmentierung bewusst enthalten, obwohl
        Microsoft es fuer defrag nicht dokumentiert. Fuer den Retrim zaehlt es
        nicht.

        Die Ausgabe wird mit einer Abschnittsueberschrift je Laufwerk in die
        Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im Benutzerprofil
        geschrieben.

    .PARAMETER HddTimeoutMinutes
        Maximale Laufzeit je HDD-Laufwerk in Minuten (Standard 15).
        0 deaktiviert den Watchdog fuer HDD-Laufwerke.

    .PARAMETER SsdTimeoutMinutes
        Maximale Laufzeit je SSD-Laufwerk in Minuten (Standard 4).
        0 deaktiviert den Watchdog fuer SSD-Laufwerke.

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

    try {
        $stopwatch = Start-MaintenanceStep -StepId 5 -Name 'Defragmentierung'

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
                    continue
                }

                $mediaTypes = @(Get-DiskMediaType -DriveLetter $drive.DriveLetter)
                if ($mediaTypes.Count -eq 0) {
                    $reason = "Kein physischer Datentraeger fuer Laufwerk $($drive.DriveLetter): gefunden - uebersprungen."
                    Write-Verbose $reason
                    $reason | Write-MaintenanceLogOutput | Out-Null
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
                        continue
                    }
                    $operation = '/L'
                    $sectionName = "Retrim: $($drive.DriveLetter): (SSD)"
                    $timeoutMinutes = $SsdTimeoutMinutes
                }
                else {
                    $reason = "Medientyp '$($mediaTypes -join ', ')' auf $($drive.DriveLetter): nicht eindeutig - uebersprungen."
                    Write-Verbose $reason
                    $reason | Write-MaintenanceLogOutput | Out-Null
                    continue
                }

                $volumeStopwatch = Start-MaintenanceStep -StepId 5 -Name $sectionName
                Write-MaintenanceLogSection -Name $sectionName

                # Watchdog greift je Laufwerk: HDD mit HddTimeoutMinutes,
                # SSD mit SsdTimeoutMinutes.
                $defragArguments = @("$($drive.DriveLetter):", $operation, '/V')
                $result = Invoke-ExternalCommandWithTimeout -FilePath 'defrag' -ArgumentList $defragArguments -TimeoutMinutes $timeoutMinutes -StepName $sectionName

                if ($result.TimedOut -and $result.Killed) {
                    $driveAborted = $true
                    $abortedDrives += "$($drive.DriveLetter):"
                    Complete-MaintenanceStep -StepId 5 -Name $sectionName -Stopwatch $volumeStopwatch -Status 'abgebrochen' -Reason "Watchdog: Zeitlimit von $timeoutMinutes Minuten ueberschritten."
                }
                else {
                    # 0x89000000: Auf dem Volume laeuft bereits ein anderer
                    # Vorgang. Frueher galt das Laufwerk trotzdem als erledigt,
                    # obwohl weder Defrag noch Retrim stattfanden (Lauf am
                    # 26.11.2026, Laufwerk E:).
                    $exitCodeText = if ($null -ne $result.ExitCode) { '{0:X8}' -f $result.ExitCode } else { $null }

                    if ($exitCodeText -eq '89000000' -and -not (Test-MaintenanceAbortRequested)) {
                        "$sectionName`: Laufwerk ist belegt (defrag Exit-Code 0x89000000); neuer Versuch nach $retryWaitSeconds Sekunden." |
                            Write-MaintenanceLogOutput | Out-Null
                        for ($waited = 0; $waited -lt $retryWaitSeconds; $waited++) {
                            if (Test-MaintenanceAbortRequested) { break }
                            Start-Sleep -Seconds 1
                        }
                        if (-not (Test-MaintenanceAbortRequested)) {
                            $result = Invoke-ExternalCommandWithTimeout -FilePath 'defrag' -ArgumentList $defragArguments -TimeoutMinutes $timeoutMinutes -StepName $sectionName
                            $exitCodeText = if ($null -ne $result.ExitCode) { '{0:X8}' -f $result.ExitCode } else { $null }
                        }
                    }

                    if ($result.TimedOut -and $result.Killed) {
                        $driveAborted = $true
                        $abortedDrives += "$($drive.DriveLetter):"
                        Complete-MaintenanceStep -StepId 5 -Name $sectionName -Stopwatch $volumeStopwatch -Status 'abgebrochen' -Reason "Watchdog: Zeitlimit von $timeoutMinutes Minuten ueberschritten."
                    }
                    elseif ($null -ne $exitCodeText -and $exitCodeText -ne '00000000') {
                        $skippedDrives += "$($drive.DriveLetter):"
                        $volumeReason = "$sectionName`: defrag meldet Exit-Code 0x$exitCodeText; Laufwerk nicht bearbeitet."
                        Complete-MaintenanceStep -StepId 5 -Name $sectionName -Stopwatch $volumeStopwatch -Status 'uebersprungen' -Reason $volumeReason
                    }
                    else {
                        Complete-MaintenanceStep -StepId 5 -Name $sectionName -Stopwatch $volumeStopwatch -SkipLogOutcome
                    }
                }
            }
        }

        if ($proceed) {
            if ($driveAborted) {
                $reason = "Mindestens ein Laufwerk wurde durch den Watchdog abgebrochen ($($abortedDrives -join ', '))."
                Complete-MaintenanceStep -StepId 5 -Name 'Defragmentierung' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason $reason
                $partNames = @($drives | ForEach-Object { "$($_.DriveLetter):" })
                throw (New-MaintenanceFailureException -Message $reason -Part $partNames -FailedPart $abortedDrives)
            }
            if ($skippedDrives.Count -gt 0) {
                $skippedReason = "Defragmentierung: $($skippedDrives -join ', ') nicht bearbeitet (defrag-Fehler); die uebrigen Laufwerke sind erledigt."
                $skippedReason | Write-MaintenanceLogOutput | Out-Null
                Write-MaintenanceEvent -Message $skippedReason -EventID (Get-MaintenanceStepEventId -StepId 5 -Kind Warning) -Type Warning
            }
            Complete-MaintenanceStep -StepId 5 -Name 'Defragmentierung' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 5 -Name 'Defragmentierung' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        # Bei einem Watchdog-Abbruch wurde der Schritt bereits als
        # 'abgebrochen' protokolliert; dann keine zweite 'gescheitert'-Zeile.
        if (-not $driveAborted) {
            Write-MaintenanceStepOutcome -Name 'Defragmentierung' -Status 'gescheitert' -Reason $_.Exception.Message
            Write-MaintenanceEvent -Message "Defragmentierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 5 -Kind Error) -Type Error
        }
        throw
    }
}
