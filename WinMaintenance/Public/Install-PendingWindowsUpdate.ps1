function Install-PendingWindowsUpdate {
    <#
    .SYNOPSIS
        Installiert verfuegbare Windows-Updates.

    .DESCRIPTION
        Ermittelt ueber 'Get-WindowsUpdate' verfuegbare Updates und installiert
        sie mit 'Install-WindowsUpdate -AcceptAll' ohne automatischen Neustart.
        Die Ausgabe wird nach 'windows_update.log' geschrieben. Setzt das Modul
        PSWindowsUpdate voraus.

    .EXAMPLE
        Install-PendingWindowsUpdate
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Windows Update'

        if ($PSCmdlet.ShouldProcess('Windows', 'verfuegbare Updates installieren')) {
            $updates = Get-WindowsUpdate

            if ($updates) {
                Install-WindowsUpdate -AcceptAll -AutoReboot:$false |
                    Tee-Object -FilePath (Join-Path $script:MaintenanceLogPath 'windows_update.log')
            }
        }

        Complete-MaintenanceStep -Name 'Windows Update' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Windows Update Fehler: $($_.Exception.Message)" -EventID 9900 -Type Error
        throw
    }
}
