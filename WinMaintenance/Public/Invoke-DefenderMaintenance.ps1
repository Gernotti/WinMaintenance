function Invoke-DefenderMaintenance {
    <#
    .SYNOPSIS
        Aktualisiert die Defender-Signaturen und startet einen Schnellscan.

    .DESCRIPTION
        Ruft 'Update-MpSignature' und anschliessend 'Start-MpScan -ScanType
        QuickScan' auf. Die Ausgaben werden nach 'defender_update.log' bzw.
        'defender_scan.log' geschrieben.

    .EXAMPLE
        Invoke-DefenderMaintenance
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Defender Update + Schnellscan'

        if ($PSCmdlet.ShouldProcess('Windows Defender', 'Signaturupdate und Schnellscan')) {
            Update-MpSignature | Tee-Object -FilePath (Join-Path $script:MaintenanceLogPath 'defender_update.log')
            Start-MpScan -ScanType QuickScan | Tee-Object -FilePath (Join-Path $script:MaintenanceLogPath 'defender_scan.log')
        }

        Complete-MaintenanceStep -Name 'Defender Update + Schnellscan' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Defender Fehler: $($_.Exception.Message)" -EventID 9800 -Type Error
        throw
    }
}
