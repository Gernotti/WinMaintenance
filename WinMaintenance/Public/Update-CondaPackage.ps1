function Update-CondaPackage {
    <#
    .SYNOPSIS
        Aktualisiert Conda.

    .DESCRIPTION
        Ruft 'conda update conda -y' auf und schreibt die Ausgabe in die
        Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im Benutzerprofil.
        Conda darf nicht mit erhoehten Rechten laufen: Ist der aufrufende
        Prozess erhoeht, wird der Befehl ueber eine temporaere geplante
        Aufgabe im Benutzerkontext ausgefuehrt.

        Die Conda-Installation wird ueber CONDA_EXE, _CONDA_ROOT, den PATH
        und bekannte Anaconda-/Miniconda-Installationsorte ermittelt. Damit
        funktioniert der Schritt auch in einer erhoehten Shell, in der der
        Conda-Hook aus dem Benutzerprofil nicht geladen wurde. Fehlt conda,
        wird der Schritt mit einer Warnung uebersprungen.

    .PARAMETER CondaRoot
        Optionaler Installationsordner von Conda, z. B.
        'C:\ProgramData\anaconda3'. Sinnvoll bei einem abweichenden
        Installationsort.

    .EXAMPLE
        Update-CondaPackage

    .EXAMPLE
        Update-CondaPackage -CondaRoot 'C:\ProgramData\anaconda3'
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$CondaRoot
    )

    $condaPath = Resolve-CondaExecutable -CondaRoot $CondaRoot
    if (-not $condaPath) {
        $message = 'Conda nicht gefunden - Schritt uebersprungen. Installationsort ggf. mit -CondaRoot angeben.'
        Write-MaintenanceEvent -Message $message -EventID 9710 -Type Warning
        Write-Warning $message
        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Conda Update'

        if ($PSCmdlet.ShouldProcess('Conda', 'conda update conda -y')) {
            Write-MaintenanceLogSection -Name 'Conda Update'

            if ($script:MaintenanceForceCurrentContext -or (Test-IsUnelevated)) {
                & $condaPath update conda -y *>&1 | Tee-Object -FilePath $script:MaintenanceLogFile -Append

                $condaExitCode = 0
                if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                    $condaExitCode = $LASTEXITCODE
                }

                if ($condaExitCode -ne 0) {
                    throw "conda update conda -y ist mit Exit-Code $condaExitCode fehlgeschlagen."
                }
            }
            else {
                $exitCode = Invoke-UnelevatedCommand -FilePath $condaPath -ArgumentList @('update', 'conda', '-y') -LogFile $script:MaintenanceLogFile -WorkingDirectory $env:USERPROFILE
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
