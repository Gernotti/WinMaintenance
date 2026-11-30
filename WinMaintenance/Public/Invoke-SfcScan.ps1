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

    .EXAMPLE
        Invoke-SfcScan -StepName 'SFC'

    .EXAMPLE
        Invoke-SfcScan -StepName 'SFC (zweiter Durchlauf)' -StepId 4
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$StepName = 'SFC',

        [ValidateRange(1, 89)]
        [int]$StepId = 2
    )

    try {
        $stopwatch = Start-MaintenanceStep -Name $StepName -StepId $StepId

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
                Write-NativeCommandOutput -FilePath (Resolve-SystemToolPath -Name 'sfc') -ArgumentList @('/scannow')
            }
            finally {
                [Console]::OutputEncoding = $previousEncoding
            }
        }

        if ($proceed) {
            Complete-MaintenanceStep -Name $StepName -StepId $StepId -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -Name $StepName -StepId $StepId -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name $StepName -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "$StepName Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId $StepId -Kind Error) -Type Error
        throw
    }
}
