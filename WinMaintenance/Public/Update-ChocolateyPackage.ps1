function Update-ChocolateyPackage {
    <#
    .SYNOPSIS
        Aktualisiert alle Chocolatey-Pakete.

    .DESCRIPTION
        Ruft 'choco upgrade all -y' auf und schreibt die Ausgabe in die
        Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im Benutzerprofil.
        Laeuft der aufrufende Prozess nicht erhoeht, wird choco ueber
        'Start-Process -Verb RunAs' in einem erhoehten Prozess ausgefuehrt
        (UAC-Bestaetigung erforderlich). Fehlt choco, wird der Schritt mit
        einer Warnung uebersprungen.

    .EXAMPLE
        Update-ChocolateyPackage
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    $chocoCommand = Get-Command -Name 'choco' -ErrorAction SilentlyContinue
    if (-not $chocoCommand) {
        $message = 'Chocolatey (choco) nicht gefunden - Schritt uebersprungen.'
        Write-MaintenanceLogSection -Name 'Chocolatey Upgrade' | Out-Null
        Write-MaintenanceStepOutcome -Name 'Chocolatey Upgrade' -Status 'uebersprungen' -Reason $message
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 6 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -StepId 6 -Name 'Chocolatey Upgrade'

        $proceed = $PSCmdlet.ShouldProcess('Chocolatey-Pakete', 'choco upgrade all -y')
        if ($proceed) {
            Write-MaintenanceLogSection -Name 'Chocolatey Upgrade'

            if ($script:MaintenanceForceCurrentContext -or (Test-IsElevated)) {
                Write-NativeCommandOutput -FilePath 'choco' -ArgumentList @('upgrade', 'all', '-y')

                $chocoExitCode = 0
                if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                    $chocoExitCode = $LASTEXITCODE
                }

                if ($chocoExitCode -ne 0) {
                    throw "choco upgrade all -y ist mit Exit-Code $chocoExitCode fehlgeschlagen."
                }
            }
            else {
                if ($chocoCommand.CommandType -ne 'Application') {
                    throw "choco ist keine ausfuehrbare Datei ('$($chocoCommand.CommandType)') und kann nicht erhoeht gestartet werden."
                }

                $exitCode = Invoke-ElevatedCommand -FilePath $chocoCommand.Source -ArgumentList @('upgrade', 'all', '-y') -LogFile $script:MaintenanceLogFile -WorkingDirectory $env:USERPROFILE
                if ($exitCode -ne 0) {
                    throw "choco upgrade all -y ist mit Exit-Code $exitCode fehlgeschlagen."
                }
            }
        }

        if ($proceed) {
            Complete-MaintenanceStep -StepId 6 -Name 'Chocolatey Upgrade' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 6 -Name 'Chocolatey Upgrade' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Chocolatey Upgrade' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "Chocolatey Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 6 -Kind Error) -Type Error
        throw
    }
}
