function Invoke-SfcScan {
    <#
    .SYNOPSIS
        Fuehrt die Systemdateipruefung (SFC) aus.

    .DESCRIPTION
        Ruft 'sfc /scannow' auf und schreibt die Ausgabe in eine Logdatei unter
        dem Wartungs-Logverzeichnis. Wird sowohl fuer die erste als auch fuer
        die zweite Runde nach der Komponentenstore-Reparatur genutzt.

    .PARAMETER StepName
        Anzeigename des Schritts fuer EventLog und Statusausgabe.

    .PARAMETER LogFile
        Dateiname des Logs im Wartungs-Logverzeichnis (Standard 'sfc_first.log').

    .PARAMETER ErrorEventId
        EventID fuer die Fehlerprotokollierung (Standard 9100).

    .EXAMPLE
        Invoke-SfcScan -StepName 'SFC (erste Runde)' -LogFile 'sfc_first.log'

    .EXAMPLE
        Invoke-SfcScan -StepName 'SFC (zweite Runde)' -LogFile 'sfc_second.log' -ErrorEventId 9300
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$StepName = 'SFC',

        [string]$LogFile = 'sfc_first.log',

        [int]$ErrorEventId = 9100
    )

    try {
        $stopwatch = Start-MaintenanceStep -Name $StepName

        if ($PSCmdlet.ShouldProcess('Systemdateien', 'sfc /scannow')) {
            $target = Join-Path $script:MaintenanceLogPath $LogFile
            sfc /scannow | Tee-Object -FilePath $target
        }

        Complete-MaintenanceStep -Name $StepName -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "$StepName Fehler: $($_.Exception.Message)" -EventID $ErrorEventId -Type Error
        throw
    }
}
