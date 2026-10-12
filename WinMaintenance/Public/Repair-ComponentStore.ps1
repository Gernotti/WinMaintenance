function Repair-ComponentStore {
    <#
    .SYNOPSIS
        Repariert den Windows-Komponentenstore (WinSxS).

    .DESCRIPTION
        Ruft 'DISM /Online /Cleanup-Image /RestoreHealth' auf und schreibt die
        Ausgabe nach 'dism.log'. Repariert den Komponentenstore, aus dem SFC
        seine Dateien bezieht.

    .PARAMETER LogFile
        Dateiname des Logs im Wartungs-Logverzeichnis (Standard 'dism.log').

    .EXAMPLE
        Repair-ComponentStore
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogFile = 'dism.log'
    )

    try {
        $stopwatch = Start-MaintenanceStep -Name 'DISM RestoreHealth'

        if ($PSCmdlet.ShouldProcess('Komponentenstore', 'DISM /Online /Cleanup-Image /RestoreHealth')) {
            $target = Join-Path $script:MaintenanceLogPath $LogFile
            DISM /Online /Cleanup-Image /RestoreHealth | Tee-Object -FilePath $target
        }

        Complete-MaintenanceStep -Name 'DISM RestoreHealth' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "DISM Fehler: $($_.Exception.Message)" -EventID 9200 -Type Error
        throw
    }
}
