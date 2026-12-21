function Invoke-DefenderMaintenance {
    <#
    .SYNOPSIS
        Aktualisiert die Defender-Signaturen und startet einen Schnellscan.

    .DESCRIPTION
        Ruft 'Update-MpSignature' und anschliessend 'Start-MpScan -ScanType
        QuickScan' auf. Die Ausgaben und ein kurzes Ergebnis (Signaturversion
        bzw. Scan-Status) werden mit Abschnittsueberschriften in die
        Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log' im Benutzerprofil
        geschrieben.

    .EXAMPLE
        Invoke-DefenderMaintenance
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [switch]$SkipSignatureUpdate,

        [switch]$SkipQuickScan
    )

    $currentPart = $null

    try {
        $stopwatch = Start-MaintenanceStep -StepId 19 -Name 'Defender Update + Schnellscan'
        # Der Hauptschritt braucht eine eigene Startzeile im Tageslog; die
        # Unterschritte schreiben ihre Abschnitte selbst.
        Write-MaintenanceLogSection -Name 'Defender Update + Schnellscan' | Out-Null

        $proceed = $PSCmdlet.ShouldProcess('Windows Defender', 'Signaturupdate und Schnellscan')
        if ($proceed) {
            if ($SkipSignatureUpdate) {
                'Signaturupdate in den Detaileinstellungen abgewaehlt.' | Write-MaintenanceLogOutput | Out-Null
                Write-MaintenanceStepOutcome -Name 'Defender Update: Signaturupdate' -Status 'uebersprungen' -Reason 'Unteroption aus.' | Out-Null
            }
            else {
                $currentPart = 'Signaturupdate'
                $signatureStopwatch = Start-MaintenanceStep -StepId 19 -Name 'Defender Update: Signaturupdate'
                Write-MaintenanceLogSection -Name 'Defender Update: Signaturupdate' | Out-Null
                Update-MpSignature *>&1 | Write-MaintenanceLogOutput | Out-Null

                try {
                    $signatureStatus = Get-MpComputerStatus -ErrorAction Stop
                    "Signaturversion: $($signatureStatus.AntivirusSignatureVersion) (Stand: $($signatureStatus.AntivirusSignatureLastUpdated))" |
                        Write-MaintenanceLogOutput | Out-Null
                }
                catch {
                    'Signaturupdate abgeschlossen.' | Write-MaintenanceLogOutput | Out-Null
                }
                Complete-MaintenanceStep -StepId 19 -Name 'Defender Update: Signaturupdate' -Stopwatch $signatureStopwatch
            }

            if (Test-MaintenanceAbortRequested) {
                'Defender: Schnellscan wegen Benutzerabbruch uebersprungen.' | Write-MaintenanceLogOutput | Out-Null
                Write-MaintenanceStepOutcome -Name 'Defender Update: Schnellscan' -Status 'uebersprungen' -Reason 'Benutzerabbruch: Schnellscan uebersprungen.' | Out-Null
                Complete-MaintenanceStep -StepId 19 -Name 'Defender Update + Schnellscan' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Benutzerabbruch: Schnellscan uebersprungen.'
                return
            }

            if ($SkipQuickScan) {
                'Defender-Schnellscan in den Detaileinstellungen abgewaehlt.' | Write-MaintenanceLogOutput | Out-Null
                Write-MaintenanceStepOutcome -Name 'Defender Update: Schnellscan' -Status 'uebersprungen' -Reason 'Unteroption aus.' | Out-Null
            }
            else {
                $currentPart = 'Schnellscan'
                $scanStopwatch = Start-MaintenanceStep -StepId 19 -Name 'Defender Update: Schnellscan'
                Write-MaintenanceLogSection -Name 'Defender Update: Schnellscan' | Out-Null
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
                Complete-MaintenanceStep -StepId 19 -Name 'Defender Update: Schnellscan' -Stopwatch $scanStopwatch
            }
        }

        if ($proceed) {
            Complete-MaintenanceStep -StepId 19 -Name 'Defender Update + Schnellscan' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 19 -Name 'Defender Update + Schnellscan' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        $failureMessage = $_.Exception.Message
        $failure = $null
        if (-not [string]::IsNullOrWhiteSpace($currentPart)) {
            $failure = New-MaintenanceFailureException -Message $failureMessage -Part @('Signaturupdate', 'Schnellscan') -FailedPart @($currentPart)
            $failureMessage = $failure.Message
        }
        Write-MaintenanceStepOutcome -Name 'Defender Update + Schnellscan' -Status 'gescheitert' -Reason $failureMessage
        Write-MaintenanceEvent -Message "Defender Fehler: $failureMessage" -EventID (Get-MaintenanceStepEventId -StepId 19 -Kind Error) -Type Error
        if ($null -ne $failure) {
            throw $failure
        }
        throw
    }
}
