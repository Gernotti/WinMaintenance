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

    .EXAMPLE
        Invoke-DefenderMaintenance -ExistingScanWaitMinutes 4
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [switch]$SkipSignatureUpdate,

        [switch]$SkipQuickScan,

        # Wartezeit auf eine bereits laufende Schnellpruefung (z. B. den
        # taeglichen geplanten Defender-Scan), bevor der eigene Schnellscan
        # als uebersprungen gilt. 0 deaktiviert das Warten.
        [ValidateRange(0, 5)]
        [int]$ExistingScanWaitMinutes = 4
    )

    $currentPart = $null

    try {
        $stopwatch = Start-MaintenanceStep -StepId 15 -Name 'Defender Update + Schnellscan'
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
                $signatureStopwatch = Start-MaintenanceStep -StepId 15 -Name 'Defender Update: Signaturupdate'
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
                Complete-MaintenanceStep -StepId 15 -Name 'Defender Update: Signaturupdate' -Stopwatch $signatureStopwatch
            }

            if (Test-MaintenanceAbortRequested) {
                'Defender: Schnellscan wegen Benutzerabbruch uebersprungen.' | Write-MaintenanceLogOutput | Out-Null
                Write-MaintenanceStepOutcome -Name 'Defender Update: Schnellscan' -Status 'uebersprungen' -Reason 'Benutzerabbruch: Schnellscan uebersprungen.' | Out-Null
                Complete-MaintenanceStep -StepId 15 -Name 'Defender Update + Schnellscan' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Benutzerabbruch: Schnellscan uebersprungen.'
                return
            }

            if ($SkipQuickScan) {
                'Defender-Schnellscan in den Detaileinstellungen abgewaehlt.' | Write-MaintenanceLogOutput | Out-Null
                Write-MaintenanceStepOutcome -Name 'Defender Update: Schnellscan' -Status 'uebersprungen' -Reason 'Unteroption aus.' | Out-Null
            }
            else {
                $currentPart = 'Schnellscan'
                $scanStopwatch = Start-MaintenanceStep -StepId 15 -Name 'Defender Update: Schnellscan'
                Write-MaintenanceLogSection -Name 'Defender Update: Schnellscan' | Out-Null

                # Laeuft bereits eine Defender-Pruefung (typisch der geplante
                # Schnellscan), wird sie nicht doppelt gestartet: Schnellscan
                # abwarten; Vollscan gilt als Abdeckung des Schnellscans.
                # Get-MpComputerStatus meldet waehrend eines laufenden Scans
                # noch die Zeiten des zuletzt abgeschlossenen Scans; deshalb
                # dient das Defender-Ereignisprotokoll als primaere Quelle.
                $runningScanKind = ''
                $activeScan = Get-DefenderRunningScanFromEventLog
                if ($activeScan.Available) {
                    if ($activeScan.Running) {
                        $runningScanKind = $activeScan.Kind
                        $activeStartText = if ($null -ne $activeScan.StartTime) {
                            ([datetime]$activeScan.StartTime).ToString('yyyy-MM-dd HH:mm:ss')
                        }
                        else {
                            'unbekannt'
                        }
                        "Defender: laufende Ueberpruefung erkannt ($runningScanKind, Start $activeStartText, Scan-ID $($activeScan.ScanId))." |
                            Write-MaintenanceLogOutput | Out-Null
                    }
                }
                else {
                    $initialStatus = $null
                    try {
                        $initialStatus = Get-MpComputerStatus -ErrorAction Stop
                        $runningScanKind = Get-DefenderRunningScanKind -Status $initialStatus
                    }
                    catch {
                        Write-Verbose "Defender-Status vor dem Schnellscan nicht lesbar: $($_.Exception.Message)"
                    }
                }

                if ([string]::IsNullOrEmpty($runningScanKind)) {
                    try {
                        Start-MpScan -ScanType QuickScan *>&1 | Write-MaintenanceLogOutput | Out-Null
                    }
                    catch {
                        $startError = $_.Exception.Message
                        # Falls zwischen Pruefung und Start eine Ueberpruefung
                        # begonnen hat, die laufende erkennen und behandeln statt
                        # den Schritt scheitern zu lassen.
                        $runningAfterError = ''
                        $afterErrorScan = Get-DefenderRunningScanFromEventLog
                        if ($afterErrorScan.Available) {
                            if ($afterErrorScan.Running) {
                                $runningAfterError = $afterErrorScan.Kind
                            }
                        }
                        else {
                            $statusAfterError = $null
                            try {
                                $statusAfterError = Get-MpComputerStatus -ErrorAction Stop
                            }
                            catch {
                                Write-Verbose "Defender-Status nach Startfehler nicht lesbar: $($_.Exception.Message)"
                            }
                            if ($null -ne $statusAfterError) {
                                $runningAfterError = Get-DefenderRunningScanKind -Status $statusAfterError
                            }
                        }
                        if ([string]::IsNullOrEmpty($runningAfterError)) {
                            throw $startError
                        }
                        $runningScanKind = $runningAfterError
                        if ($runningScanKind -eq 'QuickScan') {
                            "Defender-Schnellscan startete nicht ($startError); eine Ueberpruefung laeuft bereits und wird abgewartet." |
                                Write-MaintenanceLogOutput | Out-Null
                        }
                        else {
                            "Defender-Schnellscan startete nicht ($startError); eine vollstaendige Ueberpruefung laeuft bereits." |
                                Write-MaintenanceLogOutput | Out-Null
                        }
                    }
                }

                if ($runningScanKind -eq 'FullScan') {
                    $skipReasonText = 'Eine vollstaendige Defender-Ueberpruefung laeuft bereits; Schnellscan uebersprungen.'
                    $skipReasonText | Write-MaintenanceLogOutput | Out-Null
                    Write-MaintenanceStepOutcome -Name 'Defender Update: Schnellscan' -Status 'uebersprungen' -Reason $skipReasonText | Out-Null
                    Write-MaintenanceEvent -Message $skipReasonText -EventID (Get-MaintenanceStepEventId -StepId 15 -Kind Warning) -Type Warning
                    Complete-MaintenanceStep -StepId 15 -Name 'Defender Update: Schnellscan' -Stopwatch $scanStopwatch -Status 'uebersprungen' -Reason $skipReasonText
                }
                elseif ($runningScanKind -eq 'QuickScan') {
                    $waitResult = Wait-DefenderScanCompletion -TimeoutSeconds ($ExistingScanWaitMinutes * 60) -PollSeconds 5
                    if ($waitResult.Completed) {
                        $waitStatus = $waitResult.Status
                        $waitEnd = ''
                        if ($null -ne $waitStatus -and $null -ne $waitStatus.PSObject.Properties['QuickScanEndTime']) {
                            $waitEnd = $waitStatus.QuickScanEndTime
                        }
                        "Defender-Schnellscan lief bereits; Abschluss abgewartet (Ende: $waitEnd)." |
                            Write-MaintenanceLogOutput | Out-Null
                        try {
                            $scanResult = if ($waitStatus.QuickScanResult) { $waitStatus.QuickScanResult } else { 'abgeschlossen' }
                            "Schnellscan: $scanResult (Ende: $($waitStatus.QuickScanEndTime))" |
                                Write-MaintenanceLogOutput | Out-Null
                        }
                        catch {
                            'Schnellscan abgeschlossen.' | Write-MaintenanceLogOutput | Out-Null
                        }
                        Complete-MaintenanceStep -StepId 15 -Name 'Defender Update: Schnellscan' -Stopwatch $scanStopwatch
                    }
                    else {
                        if ($waitResult.Reason -eq 'Aborted') {
                            $skipReasonText = 'Defender: Schnellscan wegen Benutzerabbruch uebersprungen (vorhandene Ueberpruefung laeuft weiter).'
                        }
                        elseif ($waitResult.Reason -eq 'StatusError') {
                            $skipReasonText = 'Defender-Schnellscan laeuft bereits; Status nicht lesbar, Schnellscan uebersprungen.'
                        }
                        else {
                            $skipReasonText = "Defender-Schnellscan laeuft bereits; Wartefrist von $ExistingScanWaitMinutes Minuten abgelaufen, Schnellscan uebersprungen."
                        }
                        $skipReasonText | Write-MaintenanceLogOutput | Out-Null
                        Write-MaintenanceStepOutcome -Name 'Defender Update: Schnellscan' -Status 'uebersprungen' -Reason $skipReasonText | Out-Null
                        Write-MaintenanceEvent -Message $skipReasonText -EventID (Get-MaintenanceStepEventId -StepId 15 -Kind Warning) -Type Warning
                        Complete-MaintenanceStep -StepId 15 -Name 'Defender Update: Schnellscan' -Stopwatch $scanStopwatch -Status 'uebersprungen' -Reason $skipReasonText
                    }
                }
                else {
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
                    Complete-MaintenanceStep -StepId 15 -Name 'Defender Update: Schnellscan' -Stopwatch $scanStopwatch
                }
            }
        }

        if ($proceed) {
            Complete-MaintenanceStep -StepId 15 -Name 'Defender Update + Schnellscan' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 15 -Name 'Defender Update + Schnellscan' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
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
        Write-MaintenanceEvent -Message "Defender Fehler: $failureMessage" -EventID (Get-MaintenanceStepEventId -StepId 15 -Kind Error) -Type Error
        if ($null -ne $failure) {
            throw $failure
        }
        throw
    }
}
