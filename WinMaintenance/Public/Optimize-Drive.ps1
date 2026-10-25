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

        if ($PSCmdlet.ShouldProcess('Feste Laufwerke', 'defrag (HDD) / Retrim (SSD)')) {
            $drives = Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $null -ne $_.DriveLetter -and $null -ne $_.FileSystem }

            foreach ($drive in $drives) {
                if ($supportedFileSystems -notcontains $drive.FileSystem) {
                    Write-Verbose "Dateisystem '$($drive.FileSystem)' auf $($drive.DriveLetter): wird nicht unterstuetzt - uebersprungen."
                    continue
                }

                $mediaTypes = @(Get-DiskMediaType -DriveLetter $drive.DriveLetter)
                if ($mediaTypes.Count -eq 0) {
                    Write-Verbose "Kein physischer Datentraeger fuer Laufwerk $($drive.DriveLetter): gefunden - uebersprungen."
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
                    Write-Verbose "Medientyp '$($mediaTypes -join ', ')' auf $($drive.DriveLetter): nicht eindeutig - uebersprungen."
                    continue
                }

                Write-MaintenanceLogSection -Name $sectionName
                defrag "$($drive.DriveLetter):" $operation /V *>&1 | Tee-Object -FilePath $script:MaintenanceLogFile -Append
            }
        }

        Complete-MaintenanceStep -Name 'Defragmentierung' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Defragmentierung Fehler: $($_.Exception.Message)" -EventID 9500 -Type Error
        throw
    }
}
