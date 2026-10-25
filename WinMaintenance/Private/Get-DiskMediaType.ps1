function Get-DiskMediaType {
    <#
    .SYNOPSIS
        Ermittelt den Medientyp der Datentraeger eines Volumes.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ordnet das Volume ueber
        Get-Partition und Get-PhysicalDisk den physischen Datentraegern zu
        und liefert deren MediaType-Werte zurueck. Liegt ein Volume ueber
        mehrere Datentraeger, enthaelt das Ergebnis mehrere Werte. Kann
        keine Partition oder kein physischer Datentraeger gefunden werden,
        ist das Ergebnis leer.

    .PARAMETER DriveLetter
        Laufwerksbuchstabe des Volumes.

    .EXAMPLE
        Get-DiskMediaType -DriveLetter 'C'

    .OUTPUTS
        Zeichenketten mit dem MediaType (z. B. 'HDD', 'SSD', 'Unspecified').
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [char]$DriveLetter
    )

    $diskNumbers = @()
    foreach ($partition in @(Get-Partition -DriveLetter $DriveLetter -ErrorAction SilentlyContinue)) {
        if ($diskNumbers -notcontains $partition.DiskNumber) {
            $diskNumbers += $partition.DiskNumber
        }
    }

    $physicalDisks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)

    foreach ($diskNumber in $diskNumbers) {
        $mediaType = 'Unknown'
        foreach ($physicalDisk in $physicalDisks) {
            if ("$($physicalDisk.DeviceId)" -eq "$diskNumber") {
                $mediaType = $physicalDisk.MediaType
                break
            }
        }
        $mediaType
    }
}
