function Update-ChocolateyPackage {
    <#
    .SYNOPSIS
        Aktualisiert alle Chocolatey-Pakete.

    .DESCRIPTION
        Ruft 'choco upgrade all -y' auf und schreibt die Ausgabe nach
        'choco_upgrade.log'. Das Gesamtskript laeuft bereits erhoeht; eine
        separate Erhoehung ist daher nicht noetig.

    .PARAMETER LogFile
        Dateiname des Logs im Wartungs-Logverzeichnis (Standard 'choco_upgrade.log').

    .EXAMPLE
        Update-ChocolateyPackage
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogFile = 'choco_upgrade.log'
    )

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Chocolatey Upgrade'

        if ($PSCmdlet.ShouldProcess('Chocolatey-Pakete', 'choco upgrade all -y')) {
            $target = Join-Path $script:MaintenanceLogPath $LogFile
            choco upgrade all -y | Tee-Object -FilePath $target
        }

        Complete-MaintenanceStep -Name 'Chocolatey Upgrade' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Chocolatey Fehler: $($_.Exception.Message)" -EventID 9600 -Type Error
        throw
    }
}
