function Repair-ComponentStore {
    <#
    .SYNOPSIS
        Repariert den Windows-Komponentenstore (WinSxS).

    .DESCRIPTION
        Ruft 'DISM /Online /Cleanup-Image /RestoreHealth' auf und schreibt die
        Ausgabe in die Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log' im
        Benutzerprofil. Repariert den Komponentenstore, aus dem SFC seine
        Dateien bezieht.

    .EXAMPLE
        Repair-ComponentStore
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -StepId 3 -Name 'DISM RestoreHealth'

        $proceed = $PSCmdlet.ShouldProcess('Komponentenstore', 'DISM /Online /Cleanup-Image /RestoreHealth')
        if ($proceed) {
            Write-MaintenanceLogSection -Name 'DISM RestoreHealth'
            Write-NativeCommandOutput -FilePath (Resolve-SystemToolPath -Name 'DISM') -ArgumentList @('/Online', '/Cleanup-Image', '/RestoreHealth')
        }

        if ($proceed) {
            Complete-MaintenanceStep -StepId 3 -Name 'DISM RestoreHealth' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 3 -Name 'DISM RestoreHealth' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'DISM RestoreHealth' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "DISM Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 3 -Kind Error) -Type Error
        throw
    }
}
