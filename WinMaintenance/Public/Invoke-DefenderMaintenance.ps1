function Invoke-DefenderMaintenance {
    <#
    .SYNOPSIS
        Aktualisiert die Defender-Signaturen und startet einen Schnellscan.

    .DESCRIPTION
        Ruft 'Update-MpSignature' und anschliessend 'Start-MpScan -ScanType
        QuickScan' auf. Die Ausgaben und ein kurzes Ergebnis (Signaturversion
        bzw. Scan-Status) werden mit Abschnittsueberschriften in die
        Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im Benutzerprofil
        geschrieben.

    .EXAMPLE
        Invoke-DefenderMaintenance
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Defender Update + Schnellscan'

        $proceed = $PSCmdlet.ShouldProcess('Windows Defender', 'Signaturupdate und Schnellscan')
        if ($proceed) {
            $signatureStopwatch = Start-MaintenanceStep -Name 'Defender Signaturupdate'
            Write-MaintenanceLogSection -Name 'Defender Signaturupdate' | Out-Null
            Update-MpSignature *>&1 | Write-MaintenanceLogOutput | Out-Null

            try {
                $signatureStatus = Get-MpComputerStatus -ErrorAction Stop
                "Signaturversion: $($signatureStatus.AntivirusSignatureVersion) (Stand: $($signatureStatus.AntivirusSignatureLastUpdated))" |
                    Write-MaintenanceLogOutput | Out-Null
            }
            catch {
                'Signaturupdate abgeschlossen.' | Write-MaintenanceLogOutput | Out-Null
            }
            Complete-MaintenanceStep -Name 'Defender Signaturupdate' -Stopwatch $signatureStopwatch -SkipLogOutcome

            $scanStopwatch = Start-MaintenanceStep -Name 'Defender Schnellscan'
            Write-MaintenanceLogSection -Name 'Defender Schnellscan' | Out-Null
            Start-MpScan -ScanType QuickScan *>&1 | Write-MaintenanceLogOutput | Out-Null

            try {
                $scanStatus = Get-MpComputerStatus -ErrorAction Stop
                if ($scanStatus.QuickScanResult) {
                    $scanResult = $scanStatus.QuickScanResult
                }
                else {
                    $scanResult = 'abgeschlossen'
                }
                "Schnellscan: $scanResult (Ende: $($scanStatus.QuickScanEndTime))" |
                    Write-MaintenanceLogOutput | Out-Null
            }
            catch {
                'Schnellscan abgeschlossen.' | Write-MaintenanceLogOutput | Out-Null
            }
            Complete-MaintenanceStep -Name 'Defender Schnellscan' -Stopwatch $scanStopwatch -SkipLogOutcome
        }

        if ($proceed) {
            Complete-MaintenanceStep -Name 'Defender Update + Schnellscan' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -Name 'Defender Update + Schnellscan' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Defender Update + Schnellscan' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "Defender Fehler: $($_.Exception.Message)" -EventID 9800 -Type Error
        throw
    }
}
