function Repair-ComponentStore {
    <#
    .SYNOPSIS
        Repariert den Windows-Komponentenstore (WinSxS).

    .DESCRIPTION
        Ruft 'DISM /Online /Cleanup-Image /RestoreHealth' auf und schreibt die
        Ausgabe in die Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im
        Benutzerprofil. Repariert den Komponentenstore, aus dem SFC seine
        Dateien bezieht.

    .EXAMPLE
        Repair-ComponentStore
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -Name 'DISM RestoreHealth'

        $proceed = $PSCmdlet.ShouldProcess('Komponentenstore', 'DISM /Online /Cleanup-Image /RestoreHealth')
        if ($proceed) {
            Write-MaintenanceLogSection -Name 'DISM RestoreHealth'
            DISM /Online /Cleanup-Image /RestoreHealth *>&1 | Write-MaintenanceLogOutput
        }

        if ($proceed) {
            Complete-MaintenanceStep -Name 'DISM RestoreHealth' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -Name 'DISM RestoreHealth' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'DISM RestoreHealth' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "DISM Fehler: $($_.Exception.Message)" -EventID 9200 -Type Error
        throw
    }
}
