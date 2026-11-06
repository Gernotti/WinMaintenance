function Optimize-Drive {
    <#
    .SYNOPSIS
        Defragmentiert HDDs und fuehrt auf SSDs einen Retrim (TRIM) aus.

    .DESCRIPTION
        Ermittelt die festen Laufwerke ueber Get-Volume und ordnet sie ueber
        Get-Partition/Get-PhysicalDisk dem physischen Datentraeger zu.
        Klassische Festplatten (MediaType 'HDD') werden defragmentiert,
        SSDs erhalten einen Retrim (TRIM). Alle anderen Medientypen werden
        uebersprungen.

        Verarbeitet werden ausschliesslich Dateisysteme, die Windows fuer
        diese Vorgaenge unterstuetzt: NTFS, ReFS, FAT, FAT32 und exFAT.
        Andere Dateisysteme (z. B. ext4, btrfs, XFS, APFS) werden ohne
        Tool-Aufruf uebersprungen.

        Hinweis: exFAT ist bewusst enthalten, obwohl Microsoft es fuer defrag
        nicht dokumentiert.

        Die Ausgabe wird mit einer Abschnittsueberschrift je Laufwerk in die
        Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im Benutzerprofil
        geschrieben.

    .EXAMPLE
        Optimize-Drive
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    # Nur Dateisysteme, die Windows fuer defrag/Retrim eindeutig unterstuetzt.
    $supportedFileSystems = @('NTFS', 'ReFS', 'FAT', 'FAT32', 'exFAT')

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Defragmentierung'

        $proceed = $PSCmdlet.ShouldProcess('Feste Laufwerke', 'defrag (HDD) / Retrim (SSD)')
        if ($proceed) {
            $drives = Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $null -ne $_.DriveLetter -and $null -ne $_.FileSystem }

            foreach ($drive in $drives) {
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

                if ($isHdd) {
                    $operation = '/D'
                    $sectionName = "Defragmentierung: $($drive.DriveLetter): (HDD)"
                }
                elseif ($isSsd) {
                    $operation = '/L'
                    $sectionName = "Retrim: $($drive.DriveLetter): (SSD)"
                }
                else {
                    $reason = "Medientyp '$($mediaTypes -join ', ')' auf $($drive.DriveLetter): nicht eindeutig - uebersprungen."
                    Write-Verbose $reason
                    $reason | Write-MaintenanceLogOutput | Out-Null
                    continue
                }

                $volumeStopwatch = Start-MaintenanceStep -Name $sectionName
                Write-MaintenanceLogSection -Name $sectionName
                defrag "$($drive.DriveLetter):" $operation /V *>&1 | Write-MaintenanceLogOutput
                Complete-MaintenanceStep -Name $sectionName -Stopwatch $volumeStopwatch -SkipLogOutcome
            }
        }

        if ($proceed) {
            Complete-MaintenanceStep -Name 'Defragmentierung' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -Name 'Defragmentierung' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Defragmentierung' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "Defragmentierung Fehler: $($_.Exception.Message)" -EventID 9500 -Type Error
        throw
    }
}
