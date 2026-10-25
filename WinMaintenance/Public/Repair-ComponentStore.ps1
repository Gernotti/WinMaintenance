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

        if ($PSCmdlet.ShouldProcess('Komponentenstore', 'DISM /Online /Cleanup-Image /RestoreHealth')) {
            Write-MaintenanceLogSection -Name 'DISM RestoreHealth'
            DISM /Online /Cleanup-Image /RestoreHealth *>&1 | Tee-Object -FilePath $script:MaintenanceLogFile -Append
        }

        Complete-MaintenanceStep -Name 'DISM RestoreHealth' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "DISM Fehler: $($_.Exception.Message)" -EventID 9200 -Type Error
        throw
    }
}
