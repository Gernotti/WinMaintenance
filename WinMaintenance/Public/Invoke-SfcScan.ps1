function Invoke-SfcScan {
    <#
    .SYNOPSIS
        Fuehrt die Systemdateipruefung (SFC) aus.

    .DESCRIPTION
        Ruft 'sfc /scannow' auf und schreibt die Ausgabe in die Logdatei
        'WinMaintenance_YYYY-MM-DD_HH-mm.log' im Benutzerprofil. Wird sowohl fuer
        die erste als auch fuer die zweite Runde nach der
        Komponentenstore-Reparatur genutzt.

    .PARAMETER StepName
        Anzeigename des Schritts fuer EventLog, Logabschnitt und Statusausgabe.

    .PARAMETER StepId
        Position des Schritts im Wartungslauf (2 fuer den ersten,
        4 fuer den zweiten Durchlauf). Bestimmt die EventIDs.

    .PARAMETER ResultPath
        Optionaler Pfad fuer das ausgewertete Ergebnis (JSON). Der
        Wartungslauf nutzt ihn fuer die Entscheidung ueber den zweiten
        SFC-Durchlauf.

    .EXAMPLE
        Invoke-SfcScan -StepName 'SFC'

    .EXAMPLE
        Invoke-SfcScan -StepName 'SFC (zweiter Durchlauf)' -StepId 4
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$StepName = 'SFC',

        [ValidateRange(1, 89)]
        [int]$StepId = 2,

        # Optionaler Pfad fuer das ausgewertete Ergebnis (JSON). Der
        # Wartungslauf nutzt ihn fuer die Entscheidung ueber den zweiten
        # SFC-Durchlauf.
        [string]$ResultPath
    )

    try {
        $stopwatch = Start-MaintenanceStep -Name $StepName -StepId $StepId
        $scanProgressWatch = $null

        $proceed = $PSCmdlet.ShouldProcess('Systemdateien', 'sfc /scannow')
        if ($proceed) {
            Write-MaintenanceLogSection -Name $StepName
            $scanProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name 'Systemsuche' | Out-Null

            # sfc.exe gibt seine Meldungen in der ANSI-Codepage aus, PowerShell
            # dekodiert native Ausgaben aber mit der OEM-Codepage (z. B. 850).
            # Ohne Umschaltung entstehen Zeichen wie "▄berpr³fungsphase".
            $previousEncoding = [Console]::OutputEncoding
            try {
                try {
                    $ansiCodePage = [Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage
                    [Console]::OutputEncoding = [Text.Encoding]::GetEncoding($ansiCodePage)
                }
                catch {
                    Write-Verbose "Konsolen-Codepage konnte nicht auf $ansiCodePage gesetzt werden: $($_.Exception.Message)"
                }
                $output = @(Write-NativeCommandOutput -FilePath (Resolve-SystemToolPath -Name 'sfc') -ArgumentList @('/scannow') -PassThru)
                $nativeExitCode = 0
                if (Test-Path variable:LASTEXITCODE) { $nativeExitCode = [int]$LASTEXITCODE }
                $scanResult = Get-SfcScanResult -Output $output -ExitCode $nativeExitCode
                $resultLine = "SFC-Ergebnis: $($scanResult.Status) (Repariert: $($scanResult.Repaired), Exit-Code $nativeExitCode). $($scanResult.Message)"
                $resultLine | Write-MaintenanceLogOutput | Out-Null
                if (-not [string]::IsNullOrWhiteSpace($ResultPath)) {
                    try {
                        $scanResult | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $ResultPath -Encoding UTF8 -Force
                    }
                    catch {
                        "SFC-Ergebnis konnte nicht gespeichert werden: $($_.Exception.Message)" | Write-MaintenanceLogOutput | Out-Null
                    }
                }
            }
            finally {
                [Console]::OutputEncoding = $previousEncoding
            }
        }

        if ($proceed) {
            if ($null -ne $scanProgressWatch) {
                Write-MaintenanceStepOutcome -Name 'Systemsuche' -Status 'erledigt' -ElapsedSeconds $scanProgressWatch.Elapsed.TotalSeconds | Out-Null
            }
            Complete-MaintenanceStep -Name $StepName -StepId $StepId -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -Name $StepName -StepId $StepId -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        if ($null -ne $scanProgressWatch) {
            Write-MaintenanceStepOutcome -Name 'Systemsuche' -Status 'gescheitert' -Reason $_.Exception.Message -ElapsedSeconds $scanProgressWatch.Elapsed.TotalSeconds | Out-Null
        }
        Write-MaintenanceStepOutcome -Name $StepName -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "$StepName Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId $StepId -Kind Error) -Type Error
        throw
    }
}
