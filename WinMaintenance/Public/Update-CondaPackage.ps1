function Update-CondaPackage {
    <#
    .SYNOPSIS
        Aktualisiert Conda.

    .DESCRIPTION
        Ruft 'conda update conda -y' auf und schreibt die Ausgabe nach
        'conda_update.log'. Conda darf nicht mit erhoehten Rechten laufen:
        Ist der aufrufende Prozess erhoeht, wird der Befehl ueber eine
        temporaere geplante Aufgabe im Benutzerkontext ausgefuehrt. Fehlt
        conda, wird der Schritt mit einer Warnung uebersprungen.

    .EXAMPLE
        Update-CondaPackage
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    $condaCommand = Get-Command -Name 'conda' -ErrorAction SilentlyContinue
    if (-not $condaCommand) {
        $message = 'Conda nicht gefunden - Schritt uebersprungen.'
        Write-MaintenanceEvent -Message $message -EventID 9710 -Type Warning
        Write-Warning $message
        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Conda Update'
        $target = Join-Path $script:MaintenanceLogPath 'conda_update.log'

        if ($PSCmdlet.ShouldProcess('Conda', 'conda update conda -y')) {
            if ($script:MaintenanceForceCurrentContext -or (Test-IsUnelevated)) {
                conda update conda -y | Tee-Object -FilePath $target

                $condaExitCode = 0
                if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                    $condaExitCode = $LASTEXITCODE
                }

                if ($condaExitCode -ne 0) {
                    throw "conda update conda -y ist mit Exit-Code $condaExitCode fehlgeschlagen."
                }
            }
            else {
                if ($condaCommand.CommandType -ne 'Application') {
                    throw "conda ist keine ausfuehrbare Datei ('$($condaCommand.CommandType)') und kann nicht im Benutzerkontext gestartet werden."
                }

                $exitCode = Invoke-UnelevatedCommand -FilePath $condaCommand.Source -ArgumentList @('update', 'conda', '-y') -LogFile $target -WorkingDirectory $env:USERPROFILE
                if ($exitCode -ne 0) {
                    throw "conda update conda -y ist mit Exit-Code $exitCode fehlgeschlagen."
                }
            }
        }

        Complete-MaintenanceStep -Name 'Conda Update' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Conda Fehler: $($_.Exception.Message)" -EventID 9700 -Type Error
        throw
    }
}
