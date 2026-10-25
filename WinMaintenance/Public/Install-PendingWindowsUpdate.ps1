function Install-PendingWindowsUpdate {
    <#
    .SYNOPSIS
        Installiert verfuegbare Windows-Updates.

    .DESCRIPTION
        Prueft zunaechst, ob das Modul PSWindowsUpdate die Befehle
        'Get-WindowsUpdate' und 'Install-WindowsUpdate' bereitstellt.
        Fehlt das Modul, wird der Schritt mit einer Warnung (EventID 9920)
        uebersprungen; eine Nachinstallation ist nach Rueckfrage mit
        'Install-Module PSWindowsUpdate -Scope CurrentUser' moeglich.

        Andernfalls werden die verfuegbaren Updates mit
        'Install-WindowsUpdate -AcceptAll' ohne automatischen Neustart
        installiert. Die Ausgabe wird nach 'windows_update.log' geschrieben.

    .PARAMETER LogFile
        Dateiname des Logs im Wartungs-Logverzeichnis (Standard 'windows_update.log').

    .EXAMPLE
        Install-PendingWindowsUpdate
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogFile = 'windows_update.log'
    )

    $requiredCommands = @('Get-WindowsUpdate', 'Install-WindowsUpdate')
    $missingCommands = @()
    foreach ($commandName in $requiredCommands) {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $missingCommands += $commandName
        }
    }

    if ($missingCommands.Count -gt 0) {
        $message = "PSWindowsUpdate fehlt (nicht gefunden: $($missingCommands -join ', ')). Schritt uebersprungen. Installation nach Rueckfrage: Install-Module PSWindowsUpdate -Scope CurrentUser"
        Write-MaintenanceEvent -Message $message -EventID 9920 -Type Warning
        Write-Warning $message
        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Windows Update'
        $target = Join-Path $script:MaintenanceLogPath $LogFile

        if ($PSCmdlet.ShouldProcess('Windows', 'verfuegbare Updates installieren')) {
            $updates = Get-WindowsUpdate

            if ($updates) {
                Install-WindowsUpdate -AcceptAll -AutoReboot:$false | Tee-Object -FilePath $target
            }
            else {
                'Keine Updates verfuegbar.' | Tee-Object -FilePath $target
            }
        }

        Complete-MaintenanceStep -Name 'Windows Update' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Windows Update Fehler: $($_.Exception.Message)" -EventID 9900 -Type Error
        throw
    }
}
