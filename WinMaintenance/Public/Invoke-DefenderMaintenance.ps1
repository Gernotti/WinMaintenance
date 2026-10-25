function Invoke-DefenderMaintenance {
    <#
    .SYNOPSIS
        Aktualisiert die Defender-Signaturen und startet einen Schnellscan.

    .DESCRIPTION
        Ruft 'Update-MpSignature' und anschliessend 'Start-MpScan -ScanType
        QuickScan' auf. Die Ausgaben werden mit Abschnittsueberschriften in die
        Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im Benutzerprofil
        geschrieben.

    .EXAMPLE
        Invoke-DefenderMaintenance
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Defender Update + Schnellscan'

        if ($PSCmdlet.ShouldProcess('Windows Defender', 'Signaturupdate und Schnellscan')) {
            Write-MaintenanceLogSection -Name 'Defender Signaturupdate'
            Update-MpSignature *>&1 | Tee-Object -FilePath $script:MaintenanceLogFile -Append

            Write-MaintenanceLogSection -Name 'Defender Schnellscan'
            Start-MpScan -ScanType QuickScan *>&1 | Tee-Object -FilePath $script:MaintenanceLogFile -Append
        }

        Complete-MaintenanceStep -Name 'Defender Update + Schnellscan' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Defender Fehler: $($_.Exception.Message)" -EventID 9800 -Type Error
        throw
    }
}
