function Invoke-SfcScan {
    <#
    .SYNOPSIS
        Fuehrt die Systemdateipruefung (SFC) aus.

    .DESCRIPTION
        Ruft 'sfc /scannow' auf und schreibt die Ausgabe in die Tageslogdatei
        'WinMaintenance_YYYY-MM-DD.log' im Benutzerprofil. Wird sowohl fuer
        die erste als auch fuer die zweite Runde nach der
        Komponentenstore-Reparatur genutzt.

    .PARAMETER StepName
        Anzeigename des Schritts fuer EventLog, Logabschnitt und Statusausgabe.

    .PARAMETER ErrorEventId
        EventID fuer die Fehlerprotokollierung (Standard 9100).

    .EXAMPLE
        Invoke-SfcScan -StepName 'SFC (erste Runde)'

    .EXAMPLE
        Invoke-SfcScan -StepName 'SFC (zweite Runde)' -ErrorEventId 9300
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$StepName = 'SFC',

        [int]$ErrorEventId = 9100
    )

    try {
        $stopwatch = Start-MaintenanceStep -Name $StepName

        $proceed = $PSCmdlet.ShouldProcess('Systemdateien', 'sfc /scannow')
        if ($proceed) {
            Write-MaintenanceLogSection -Name $StepName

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
                sfc /scannow *>&1 | Write-MaintenanceLogOutput
            }
            finally {
                [Console]::OutputEncoding = $previousEncoding
            }
        }

        if ($proceed) {
            Complete-MaintenanceStep -Name $StepName -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -Name $StepName -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name $StepName -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "$StepName Fehler: $($_.Exception.Message)" -EventID $ErrorEventId -Type Error
        throw
    }
}
