function Optimize-Drive {
    <#
    .SYNOPSIS
        Defragmentiert feste Laufwerke.

    .DESCRIPTION
        Ermittelt die festen Laufwerke ueber Get-Volume und defragmentiert nur
        klassische Festplatten (HDDs). SSDs werden erkannt und uebersprungen.
        Jedes Laufwerk erhaelt eine eigene Logdatei 'defrag_<Laufwerk>.log'.

    .EXAMPLE
        Optimize-Drive
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Defragmentierung'

        if ($PSCmdlet.ShouldProcess('Feste Laufwerke', 'defrag (nur HDDs)')) {
            $drives = Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $null -ne $_.FileSystem }

            foreach ($drive in $drives) {
                # Physikalischen Datentraegertyp robust ermitteln (StrictMode-sicher)
                $deviceId = $null
                if ($null -ne $drive.ObjectId) {
                    $deviceIdProperty = $drive.ObjectId.PSObject.Properties['DeviceId']
                    if ($deviceIdProperty) {
                        $deviceId = $deviceIdProperty.Value
                    }
                }

                $mediaType = (Get-PhysicalDisk | Where-Object { $_.DeviceId -eq $deviceId }).MediaType

                if ($mediaType -eq 'SSD') {
                    Write-Verbose "SSD erkannt ($($drive.DriveLetter):) - uebersprungen."
                    continue
                }

                $target = Join-Path $script:MaintenanceLogPath "defrag_$($drive.DriveLetter).log"
                defrag $drive.DriveLetter -f -v | Tee-Object -FilePath $target
            }
        }

        Complete-MaintenanceStep -Name 'Defragmentierung' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Defragmentierung Fehler: $($_.Exception.Message)" -EventID 9500 -Type Error
        throw
    }
}
