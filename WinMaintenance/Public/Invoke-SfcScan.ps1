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

        if ($PSCmdlet.ShouldProcess('Systemdateien', 'sfc /scannow')) {
            Write-MaintenanceLogSection -Name $StepName
            sfc /scannow *>&1 | Tee-Object -FilePath $script:MaintenanceLogFile -Append
        }

        Complete-MaintenanceStep -Name $StepName -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "$StepName Fehler: $($_.Exception.Message)" -EventID $ErrorEventId -Type Error
        throw
    }
}
