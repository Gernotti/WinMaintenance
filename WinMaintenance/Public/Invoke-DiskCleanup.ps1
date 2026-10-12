function Invoke-DiskCleanup {
    <#
    .SYNOPSIS
        Fuehrt die Datentraegerbereinigung aus.

    .DESCRIPTION
        Aktiviert alle VolumeCaches ueber den Registry-Wert StateFlags0001 und
        startet 'cleanmgr.exe /sagerun:1' (inklusive Systemdateien).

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

            cleanmgr.exe /sagerun:1
        }

        Complete-MaintenanceStep -Name 'Datentraegerbereinigung' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Datentraegerbereinigung Fehler: $($_.Exception.Message)" -EventID 9400 -Type Error
        throw
    }
}
