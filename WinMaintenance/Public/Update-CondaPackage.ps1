function Update-CondaPackage {
    <#
    .SYNOPSIS
        Aktualisiert Conda.

    .DESCRIPTION
        Vorgesehen fuer 'conda update conda -y'. Der Aufruf ist derzeit
        deaktiviert, weil Conda nicht mit erhoehten Rechten ausgefuehrt werden
        darf und die Kontextumschaltung noch nicht umgesetzt ist. Der Schritt
        protokolliert Start und Abschluss, fuehrt aber keine Aenderung aus.

    .EXAMPLE
        Update-CondaPackage
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Conda Update'

        if ($PSCmdlet.ShouldProcess('Conda', 'conda update conda -y')) {
            Write-Verbose 'Conda-Update derzeit deaktiviert (darf nicht erhoeht laufen).'
            # conda update conda -y | Tee-Object -FilePath (Join-Path $script:MaintenanceLogPath 'conda_update.log')
        }

        Complete-MaintenanceStep -Name 'Conda Update' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Conda Fehler: $($_.Exception.Message)" -EventID 9700 -Type Error
        throw
    }
}
