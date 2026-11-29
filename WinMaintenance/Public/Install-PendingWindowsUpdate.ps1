function Install-PendingWindowsUpdate {
    <#
    .SYNOPSIS
        Installiert verfuegbare Windows-Updates.

    .DESCRIPTION
        Prueft zunaechst, ob das Modul PSWindowsUpdate die Befehle
        'Get-WindowsUpdate' und 'Install-WindowsUpdate' bereitstellt.
        Fehlt das Modul, wird der Schritt mit einer Warnung des Schritts 17
        uebersprungen; eine Nachinstallation ist nach Rueckfrage mit
        'Install-Module PSWindowsUpdate -Scope CurrentUser' moeglich.

        Andernfalls werden die verfuegbaren Updates mit
        'Install-WindowsUpdate -AcceptAll' ohne automatischen Neustart
        installiert. Die Ausgabe wird in die Logdatei
        'WinMaintenance_YYYY-MM-DD_HH-mm.log' im Benutzerprofil geschrieben.

    .EXAMPLE
        Install-PendingWindowsUpdate
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    $requiredCommands = @('Get-WindowsUpdate', 'Install-WindowsUpdate')
    $missingCommands = @()
    foreach ($commandName in $requiredCommands) {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $missingCommands += $commandName
        }
    }

    if ($missingCommands.Count -gt 0) {
        $message = "PSWindowsUpdate fehlt (nicht gefunden: $($missingCommands -join ', ')). Schritt uebersprungen. Installation nach Rueckfrage: Install-Module PSWindowsUpdate -Scope CurrentUser"
        Write-MaintenanceLogSection -Name 'Windows Update' | Out-Null
        Write-MaintenanceStepOutcome -Name 'Windows Update' -Status 'uebersprungen' -Reason $message
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 17 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -StepId 17 -Name 'Windows Update'

        $proceed = $PSCmdlet.ShouldProcess('Windows', 'verfuegbare Updates installieren')
        if ($proceed) {
            Write-MaintenanceLogSection -Name 'Windows Update'
            $updates = Get-WindowsUpdate

            if ($updates) {
                Install-WindowsUpdate -AcceptAll -AutoReboot:$false *>&1 | Write-MaintenanceLogOutput
            }
            else {
                'Keine Updates verfuegbar.' | Write-MaintenanceLogOutput
            }
        }

        if ($proceed) {
            Complete-MaintenanceStep -StepId 17 -Name 'Windows Update' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 17 -Name 'Windows Update' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Windows Update' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "Windows Update Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 17 -Kind Error) -Type Error
        throw
    }
}
