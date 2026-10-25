function Invoke-DiskCleanup {
    <#
    .SYNOPSIS
        Fuehrt die Datentraegerbereinigung aus.

    .DESCRIPTION
        Aktiviert alle VolumeCaches ueber den Registry-Wert StateFlags0001 und
        startet 'cleanmgr.exe /sagerun:1' (inklusive Systemdateien). Die Ausgabe
        wird in die Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im
        Benutzerprofil geschrieben.

    .EXAMPLE
        Invoke-DiskCleanup
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Datentraegerbereinigung'

        if ($PSCmdlet.ShouldProcess('VolumeCaches', 'StateFlags0001 setzen und cleanmgr /sagerun:1 ausfuehren')) {
            $cleanFlags = 0xFFFFFFFF
            $statePath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'

            Get-ChildItem $statePath | ForEach-Object {
                New-ItemProperty -Path $_.PsPath -Name 'StateFlags0001' -Value $cleanFlags -PropertyType DWord -Force | Out-Null
            }

            Write-MaintenanceLogSection -Name 'Datentraegerbereinigung'
            cleanmgr.exe /sagerun:1 *>&1 | Tee-Object -FilePath $script:MaintenanceLogFile -Append
        }

        Complete-MaintenanceStep -Name 'Datentraegerbereinigung' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Datentraegerbereinigung Fehler: $($_.Exception.Message)" -EventID 9400 -Type Error
        throw
    }
}
