function Update-ChocolateyPackage {
    <#
    .SYNOPSIS
        Aktualisiert alle Chocolatey-Pakete.

    .DESCRIPTION
        Ruft 'choco upgrade all -y' auf und schreibt die Ausgabe nach
        'choco_upgrade.log'. Laeuft der aufrufende Prozess nicht erhoeht,
        wird choco ueber 'Start-Process -Verb RunAs' in einem erhoehten
        Prozess ausgefuehrt (UAC-Bestaetigung erforderlich). Fehlt choco,
        wird der Schritt mit einer Warnung uebersprungen.

    .PARAMETER LogFile
        Dateiname des Logs im Wartungs-Logverzeichnis (Standard 'choco_upgrade.log').

    .EXAMPLE
        Update-ChocolateyPackage
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogFile = 'choco_upgrade.log'
    )

    $chocoCommand = Get-Command -Name 'choco' -ErrorAction SilentlyContinue
    if (-not $chocoCommand) {
        $message = 'Chocolatey (choco) nicht gefunden - Schritt uebersprungen.'
        Write-MaintenanceEvent -Message $message -EventID 9610 -Type Warning
        Write-Warning $message
        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Chocolatey Upgrade'
        $target = Join-Path $script:MaintenanceLogPath $LogFile

        if ($PSCmdlet.ShouldProcess('Chocolatey-Pakete', 'choco upgrade all -y')) {
            if ($script:MaintenanceForceCurrentContext -or (Test-IsElevated)) {
                choco upgrade all -y | Tee-Object -FilePath $target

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

                $exitCode = Invoke-ElevatedCommand -FilePath $chocoCommand.Source -ArgumentList @('upgrade', 'all', '-y') -LogFile $target -WorkingDirectory $env:USERPROFILE
                if ($exitCode -ne 0) {
                    throw "choco upgrade all -y ist mit Exit-Code $exitCode fehlgeschlagen."
                }
            }
        }

        Complete-MaintenanceStep -Name 'Chocolatey Upgrade' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Chocolatey Fehler: $($_.Exception.Message)" -EventID 9600 -Type Error
        throw
    }
}
