function Invoke-DiskCleanup {
    <#
    .SYNOPSIS
        Fuehrt die Datentraegerbereinigung aus.

    .DESCRIPTION
        Aktiviert die VolumeCaches ueber den Registry-Wert StateFlags0001 und
        startet 'cleanmgr.exe /sagerun:1' (inklusive Systemdateien). Die Ausgabe
        wird in die Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im
        Benutzerprofil geschrieben.

        Der Handler 'DownloadsFolder' wird nie aktiviert: cleanmgr wuerde sonst
        den Inhalt des Downloads-Ordners loeschen. Ein von frueheren Laeufen
        gesetztes Flag wird auf 0 zurueckgesetzt. Weitere Ausnahmen lassen
        sich in 'excludedHandlers' ergaenzen.

    .EXAMPLE
        Invoke-DiskCleanup
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Datentraegerbereinigung'

        $proceed = $PSCmdlet.ShouldProcess('VolumeCaches', 'StateFlags0001 setzen (ausser DownloadsFolder) und cleanmgr /sagerun:1 ausfuehren')
        if ($proceed) {
            $cleanFlags = 0xFFFFFFFF
            $disabledFlags = 0
            $statePath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
            # Niemals leeren: cleanmgr wuerde den Downloads-Ordner sonst
            # vollstaendig ausraeumen. Weitere Ausnahmen hier ergaenzen.
            $excludedHandlers = @('DownloadsFolder')

            Get-ChildItem $statePath |
                Where-Object { $excludedHandlers -notcontains $_.PSChildName } |
                ForEach-Object {
                    New-ItemProperty -Path $_.PsPath -Name 'StateFlags0001' -Value $cleanFlags -PropertyType DWord -Force | Out-Null
                }

            # Ein von frueheren Laeufen gesetztes Flag der Ausnahmen zuruecksetzen,
            # damit auch ein manuelles cleanmgr /sagerun:1 den Ordner nicht leert.
            foreach ($excludedHandler in $excludedHandlers) {
                $excludedPath = Join-Path $statePath $excludedHandler
                if (Test-Path -LiteralPath $excludedPath) {
                    New-ItemProperty -Path $excludedPath -Name 'StateFlags0001' -Value $disabledFlags -PropertyType DWord -Force | Out-Null
                }
            }

            Write-MaintenanceLogSection -Name 'Datentraegerbereinigung'
            cleanmgr.exe /sagerun:1 *>&1 | Write-MaintenanceLogOutput
        }

        if ($proceed) {
            Complete-MaintenanceStep -Name 'Datentraegerbereinigung' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -Name 'Datentraegerbereinigung' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Datentraegerbereinigung' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "Datentraegerbereinigung Fehler: $($_.Exception.Message)" -EventID 9400 -Type Error
        throw
    }
}
